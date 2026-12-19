import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/billing/pro_store.dart';
import 'core/network/api_client.dart';
import 'core/storage/connection_store.dart';
import 'core/storage/credit_store.dart';
import 'core/storage/phone_settings.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/media_actions.dart';
import 'data/local/local_studio_repository.dart';
import 'data/studio_repository_impl.dart';
import 'data/studio_repository_router.dart';
import 'domain/repositories/studio_repository.dart';
import 'presentation/series/series_list_page.dart';
import 'presentation/session/connect_page.dart';
import 'presentation/session/session_cubit.dart';

/// Composition root. Screens talk to one StudioRepository; the router sends calls to the PC or to the on-phone studio.
class AiShortDramaApp extends StatefulWidget {
  final ConnectionStore store;
  final CreditStore credits;
  final PhoneSettings settings;
  final ProStore pro;
  final ApiClient api;
  final LocalStudioRepository local;

  const AiShortDramaApp({
    super.key,
    required this.store,
    required this.credits,
    required this.settings,
    required this.pro,
    required this.api,
    required this.local,
  });

  @override
  State<AiShortDramaApp> createState() => _AiShortDramaAppState();
}

class _AiShortDramaAppState extends State<AiShortDramaApp> {
  late final StudioRepositoryImpl _remote = StudioRepositoryImpl(widget.api);
  late final StudioRepositoryRouter _router = StudioRepositoryRouter(_remote);

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ApiClient>.value(value: widget.api),
        RepositoryProvider<StudioRepository>.value(value: _router),
        RepositoryProvider<MediaActions>.value(value: MediaActions(widget.api)),
        RepositoryProvider<CreditStore>.value(value: widget.credits),
        RepositoryProvider<PhoneSettings>.value(value: widget.settings),
        RepositoryProvider<ProStore>.value(value: widget.pro),
      ],
      child: BlocProvider(
        create: (_) => SessionCubit(
          store: widget.store,
          settings: widget.settings,
          api: widget.api,
          router: _router,
          remote: _remote,
          local: widget.local,
        ),
        child: MaterialApp(
          title: 'ScenaAI',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: BlocBuilder<SessionCubit, SessionState>(
            buildWhen: (a, b) => a.mode != b.mode || a.connection != b.connection,
            builder: (context, state) => state.isReady
                // A new key per studio so the home screen reloads after switching.
                ? SeriesListPage(key: ValueKey('${state.mode.name}:${state.connection?.baseUrl}'))
                : const ConnectPage(),
          ),
        ),
      ),
    );
  }
}
