import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/api_client.dart';
import '../../core/network/server_connection.dart';
import '../../core/storage/connection_store.dart';
import '../../core/storage/phone_settings.dart';
import '../../data/local/engine/llm.dart';
import '../../data/studio_repository_router.dart';
import '../../domain/repositories/studio_repository.dart';

export '../../core/storage/phone_settings.dart' show AppMode;

enum ConnectStatus { idle, connecting, error }

class SessionState extends Equatable {
  final AppMode mode;
  final ServerConnection? connection; // PC mode
  final ServerInfo? info;
  final ConnectStatus status;
  final String? error;

  const SessionState({this.mode = AppMode.none, this.connection, this.info, this.status = ConnectStatus.idle, this.error});

  bool get isPhone => mode == AppMode.phone;
  bool get isReady => mode == AppMode.phone || (mode == AppMode.pc && connection != null);

  SessionState copyWith({AppMode? mode, ServerConnection? connection, ServerInfo? info, ConnectStatus? status, String? error}) =>
      SessionState(
        mode: mode ?? this.mode,
        connection: connection ?? this.connection,
        info: info ?? this.info,
        status: status ?? ConnectStatus.idle,
        error: error,
      );

  @override
  List<Object?> get props => [mode, connection, info?.host, info?.model, status, error];
}

/// Which studio the app uses: the PC server (paired with a QR code) or the studio inside the phone.
class SessionCubit extends Cubit<SessionState> {
  final ConnectionStore _store;
  final PhoneSettings _settings;
  final ApiClient _api;
  final StudioRepositoryRouter _router;
  final StudioRepository _remote;
  final StudioRepository _local;

  SessionCubit({
    required ConnectionStore store,
    required PhoneSettings settings,
    required ApiClient api,
    required StudioRepositoryRouter router,
    required StudioRepository remote,
    required StudioRepository local,
  })  : _store = store,
        _settings = settings,
        _api = api,
        _router = router,
        _remote = remote,
        _local = local,
        super(const SessionState()) {
    final saved = _store.load();
    var mode = _settings.mode;
    if (mode == AppMode.none && saved != null) mode = AppMode.pc; // paired before modes existed
    if (mode == AppMode.phone) {
      _router.active = _local;
      emit(const SessionState(mode: AppMode.phone));
      refreshInfo();
    } else if (mode == AppMode.pc && saved != null) {
      _api.connection = saved;
      _router.active = _remote;
      emit(SessionState(mode: AppMode.pc, connection: saved));
      refreshInfo();
    }
  }

  Future<void> refreshInfo() async {
    try {
      final info = await _router.health();
      emit(state.copyWith(info: info));
    } catch (_) {
      /* offline: pages show their own error with a retry */
    }
  }

  /// PC mode: try a connection; save it only if the server answers with the right token.
  Future<bool> connect(ServerConnection candidate) async {
    emit(state.copyWith(status: ConnectStatus.connecting));
    final previous = _api.connection;
    _api.connection = candidate;
    try {
      final info = await _remote.health();
      await _store.save(candidate);
      await _settings.setMode(AppMode.pc);
      _router.active = _remote;
      emit(SessionState(mode: AppMode.pc, connection: candidate, info: info));
      return true;
    } on ApiException catch (e) {
      _api.connection = previous;
      emit(state.copyWith(
        status: ConnectStatus.error,
        error: e.isAuth ? 'The studio refused the token. Scan the QR code again (or copy the token shown in the studio window).' : e.message,
      ));
      return false;
    } catch (e) {
      _api.connection = previous;
      emit(state.copyWith(status: ConnectStatus.error, error: e.toString()));
      return false;
    }
  }

  /// Phone mode: check the Gemini key with Google, keep it in the secure store, switch to the on-phone studio.
  Future<bool> usePhone(String apiKey) async {
    final key = apiKey.trim();
    if (key.length < 20) {
      emit(state.copyWith(status: ConnectStatus.error, error: 'Paste the whole Gemini API key (it starts with "AIza" or "AQ.").'));
      return false;
    }
    emit(state.copyWith(status: ConnectStatus.connecting));
    try {
      await GeminiClient(apiKey: key).verifyKey();
      await _settings.writeGeminiKey(key);
      await _settings.setMode(AppMode.phone);
      _router.active = _local;
      emit(SessionState(mode: AppMode.phone, info: await _local.health()));
      return true;
    } catch (e) {
      emit(state.copyWith(status: ConnectStatus.error, error: e.toString()));
      return false;
    }
  }

  /// Switch back to a PC that was paired before (no QR needed).
  Future<bool> usePc() async {
    final saved = _store.load();
    if (saved == null) return false;
    return connect(saved);
  }

  bool get hasSavedPc => _store.load() != null;

  Future<void> disconnect() async {
    await _store.clear();
    await _settings.setMode(AppMode.none);
    _api.connection = null;
    emit(const SessionState());
  }
}
