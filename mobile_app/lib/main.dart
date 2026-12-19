import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/billing/pro_store.dart';
import 'core/network/api_client.dart';
import 'core/storage/connection_store.dart';
import 'core/storage/credit_store.dart';
import 'core/storage/phone_settings.dart';
import 'core/theme/app_theme.dart';
import 'data/local/local_store.dart';
import 'data/local/local_studio_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.background,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final prefs = await SharedPreferences.getInstance();
  final settings = PhoneSettings(prefs);
  final localStore = await LocalStore.open();
  final pro = ProStore(prefs);
  pro.init(); // checks the store in the background
  runApp(AiShortDramaApp(
    store: ConnectionStore(prefs),
    credits: CreditStore(prefs),
    settings: settings,
    pro: pro,
    api: ApiClient(),
    local: LocalStudioRepository(store: localStore, geminiKey: settings.readGeminiKey, geminiModels: () => settings.models, isPro: () => pro.isPro),
  ));
}
