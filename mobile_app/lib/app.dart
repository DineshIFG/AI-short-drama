import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/network/api_client.dart';
import 'core/storage/connection_store.dart';
import 'core/storage/credit_store.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/media_actions.dart';
import 'data/studio_repository_impl.dart';
import 'domain/repositories/studio_repository.dart';
import 'presentation/series/series_list_page.dart';
import 'presentation/session/connect_page.dart';
import 'presentation/session/session_cubit.dart';

/// Composition root: one ApiClient, repository and session for the whole app.
class AiShortDramaApp extends StatelessWidget {
  final ConnectionStore store;
  final CreditStore credits;
  final ApiClient api;

  const AiShortDramaApp({super.key, required this.store, required this.credits, required this.api});

  @override
  Widget build(BuildContext context) {
    final repo = StudioRepositoryImpl(api);
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ApiClient>.value(value: api),
        RepositoryProvider<StudioRepository>.value(value: repo),
        RepositoryProvider<MediaActions>.value(value: MediaActions(api)),
        RepositoryProvider<CreditStore>.value(value: credits),
      ],
      child: BlocProvider(
        create: (_) => SessionCubit(store, api, repo),
        child: MaterialApp(
          title: 'AI Short Drama',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          home: BlocBuilder<SessionCubit, SessionState>(
            buildWhen: (a, b) => a.connection != b.connection,
            builder: (context, state) => state.isPaired
                // A new key per server so the home screen reloads after re-pairing.
                ? SeriesListPage(key: ValueKey(state.connection!.baseUrl))
                : const ConnectPage(),
          ),
        ),
      ),
    );
  }
}
