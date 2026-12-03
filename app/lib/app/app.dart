import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design_system/app_theme.dart';
import '../features/settings/domain/entities/app_settings.dart';
import 'di.dart';
import 'router.dart';

/// 앱 루트.
class YtSummaryApp extends ConsumerStatefulWidget {
  const YtSummaryApp({super.key, this.initialLocation = '/feed'});

  final String initialLocation;

  @override
  ConsumerState<YtSummaryApp> createState() => _YtSummaryAppState();
}

class _YtSummaryAppState extends ConsumerState<YtSummaryApp> {
  late final GoRouter _router =
      buildRouter(initialLocation: widget.initialLocation);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
