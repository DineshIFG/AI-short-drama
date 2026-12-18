import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/api_client.dart';
import '../../core/network/server_connection.dart';
import '../../core/storage/connection_store.dart';
import '../../domain/repositories/studio_repository.dart';

enum ConnectStatus { idle, connecting, error }

class SessionState extends Equatable {
  final ServerConnection? connection; // null = not paired, show the connect screen
  final ServerInfo? info;
  final ConnectStatus status;
  final String? error;

  const SessionState({this.connection, this.info, this.status = ConnectStatus.idle, this.error});

  bool get isPaired => connection != null;

  @override
  List<Object?> get props => [connection, info?.host, status, error];
}

/// Which studio server the app talks to. Pairing is checked against the server before it is saved.
class SessionCubit extends Cubit<SessionState> {
  final ConnectionStore _store;
  final ApiClient _api;
  final StudioRepository _repo;

  SessionCubit(this._store, this._api, this._repo) : super(const SessionState()) {
    final saved = _store.load();
    if (saved != null) {
      _api.connection = saved;
      emit(SessionState(connection: saved));
      refreshInfo();
    }
  }

  Future<void> refreshInfo() async {
    try {
      final info = await _repo.health();
      emit(SessionState(connection: state.connection, info: info));
    } catch (_) {
      /* offline: pages show their own error with a retry */
    }
  }

  /// Try a connection; save it only if the server answers with the right token.
  Future<bool> connect(ServerConnection candidate) async {
    emit(SessionState(connection: state.connection, info: state.info, status: ConnectStatus.connecting));
    final previous = _api.connection;
    _api.connection = candidate;
    try {
      final info = await _repo.health();
      await _store.save(candidate);
      emit(SessionState(connection: candidate, info: info));
      return true;
    } on ApiException catch (e) {
      _api.connection = previous;
      final msg = e.isAuth
          ? 'The studio refused the token. Scan the QR code again (or copy the token shown in the studio window).'
          : e.message;
      emit(SessionState(connection: state.connection, info: state.info, status: ConnectStatus.error, error: msg));
      return false;
    } catch (e) {
      _api.connection = previous;
      emit(SessionState(connection: state.connection, info: state.info, status: ConnectStatus.error, error: e.toString()));
      return false;
    }
  }

  Future<void> disconnect() async {
    await _store.clear();
    _api.connection = null;
    emit(const SessionState());
  }
}
