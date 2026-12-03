import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'app/config_error_app.dart';
import 'app/di.dart';
import 'core/config/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Supabase 설정이 없으면 (가짜 데이터 데모가 아닌 한) 안내 화면을 띄운다.
  if (!AppConfig.isSupabaseConfigured && !AppConfig.useFakeByDefault) {
    runApp(const ConfigErrorApp());
    return;
  }
  if (AppConfig.isSupabaseConfigured) {
    // 로그인 메일 링크(딥링크)의 PKCE 코드 교환과 세션 유지는 supabase_flutter가 처리한다.
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: const YtSummaryApp(initialLocation: AppConfig.initialRoute),
    ),
  );
}
