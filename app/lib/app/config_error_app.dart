import 'package:flutter/material.dart';

/// Supabase 접속 정보(`--dart-define-from-file=env.json`)가 없을 때 보여주는 안내 화면.
class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.settings_suggest_outlined, size: 40),
                SizedBox(height: 16),
                Text('앱 설정이 없습니다',
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                SizedBox(height: 12),
                Text(
                  'SUPABASE_URL / SUPABASE_ANON_KEY 가 빌드에 포함되지 않았습니다.\n\n'
                  'app/env.example.json 을 app/env.json 으로 복사해 값을 채우고 '
                  '다음처럼 실행/빌드하세요.\n\n'
                  'flutter run --dart-define-from-file=env.json\n'
                  'flutter build ios --release --dart-define-from-file=env.json',
                  style: TextStyle(fontSize: 15, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
