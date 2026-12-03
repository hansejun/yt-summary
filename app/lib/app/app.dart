import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design_system/app_theme.dart';
import '../features/settings/domain/entities/app_settings.dart';
import 'di.dart';
import 'router.dart';

class _RefreshNotifier extends ChangeNotifier {
  void ping() => notifyListeners();
}

/// 앱 루트.
class YtSummaryApp extends ConsumerStatefulWidget {
  const YtSummaryApp({super.key, this.initialLocation = '/feed'});

  final String initialLocation;

  @override
  ConsumerState<YtSummaryApp> createState() => _YtSummaryAppState();
}

class _YtSummaryAppState extends ConsumerState<YtSummaryApp> {
  /// 로그인 상태가 바뀔 때 라우터 redirect를 다시 평가시키는 신호.
  final _authRefresh = _RefreshNotifier();

  late final GoRouter _router = buildRouter(
    initialLocation: widget.initialLocation,
    isLoggedIn: () => ref.read(isLoggedInProvider),
    refreshListenable: _authRefresh,
  );

  @override
  void dispose() {
    _router.dispose();
    _authRefresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(isLoggedInProvider, (_, __) {
      _authRefresh.ping();
    });
    final theme = ref.watch(settingsProvider.select((s) => s.theme));
    return MaterialApp.router(
      title: 'YT Summary',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: switch (theme) {
        AppThemePreference.system => ThemeMode.system,
        AppThemePreference.dark => ThemeMode.dark,
        AppThemePreference.light => ThemeMode.light,
      },
      routerConfig: _router,
    );
  }
}
