import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/di.dart';
import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../domain/entities/app_settings.dart';

/// 서버 주소·토큰, 연결 테스트, 가짜 모드, 테마.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final TextEditingController _url;
  late final TextEditingController _token;
  bool _obscure = true;
  bool _testing = false;
  ConnectionTestResultView? _result;

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _url = TextEditingController(text: s.baseUrl);
    _token = TextEditingController(text: s.token);
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  bool get _dirty {
    final s = ref.read(settingsProvider);
    return _url.text.trim() != s.baseUrl || _token.text.trim() != s.token;
  }

  Future<void> _save() async {
    await ref
        .read(settingsProvider.notifier)
        .setServer(baseUrl: _url.text, token: _token.text);
    AppHaptics.light();
    if (mounted) {
      FocusScope.of(context).unfocus();
      setState(() {});
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('저장했어요')));
    }
  }

  Future<void> _test() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _result = null;
    });
    final r = await ref
        .read(connectionTesterProvider)
        .test(baseUrl: _url.text, token: _token.text);
    if (!mounted) return;
    AppHaptics.selection();
    setState(() {
      _testing = false;
      _result = ConnectionTestResultView(r.ok, r.message);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final c = context.colors;
    final t = context.text;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const AppPageHeader(title: '설정'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.xxl),
              children: [
                const SectionLabel('서버'),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('서버 주소', style: t.label),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _url,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                            hintText: 'http://127.0.0.1:8787'),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        '시뮬레이터: http://127.0.0.1:8787\n실기기: http://<Mac 이름>.local:8787',
                        style: t.caption,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text('API 토큰', style: t.label),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _token,
                        obscureText: _obscure,
                        autocorrect: false,
                        enableSuggestions: false,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '~/.ytsum/config.json의 api_token',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 20,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _testing ? null : _test,
                              child: _testing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Text('연결 테스트'),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: FilledButton(
                              onPressed: _dirty ? _save : null,
                              child: const Text('저장'),
                            ),
                          ),
                        ],
                      ),
                      if (_result != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        _ResultBanner(result: _result!),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                const SectionLabel('개발'),
                AppCard(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('가짜 데이터 모드', style: t.heading.copyWith(fontSize: 15)),
                            const SizedBox(height: 2),
                            Text('서버 없이 샘플 데이터로 앱을 시연합니다.',
                                style: t.caption),
                          ],
                        ),
                      ),
                      Switch(
                        value: settings.useFake,
                        onChanged: (v) {
                          AppHaptics.selection();
                          ref.read(settingsProvider.notifier).setUseFake(v);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                const SectionLabel('화면'),
                AppCard(
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<AppThemePreference>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                            value: AppThemePreference.system, label: Text('시스템')),
                        ButtonSegment(
                            value: AppThemePreference.dark, label: Text('다크')),
                        ButtonSegment(
                            value: AppThemePreference.light, label: Text('라이트')),
                      ],
                      selected: {settings.theme},
                      onSelectionChanged: (s) {
                        AppHaptics.selection();
                        ref.read(settingsProvider.notifier).setTheme(s.first);
                      },
                      style: SegmentedButton.styleFrom(
                        backgroundColor: c.surfaceAlt,
                        selectedBackgroundColor: c.accentSoft,
                        selectedForegroundColor: c.accent,
                        foregroundColor: c.textSecondary,
                        side: BorderSide(color: c.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                const SectionLabel('관리'),
                AppCard(
                  onTap: () => context.push('/channels'),
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
                  child: Row(
                    children: [
                      Icon(Icons.tv_rounded, size: 20, color: c.accent),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                          child: Text('채널 관리',
                              style: t.heading.copyWith(fontSize: 15))),
                      Icon(Icons.chevron_right_rounded, color: c.textTertiary),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Center(
                  child: Text('YT Summary 0.1.0 · API 계약 v1', style: t.caption),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 연결 테스트 결과 표시용 값.
class ConnectionTestResultView {
  const ConnectionTestResultView(this.ok, this.message);
  final bool ok;
  final String message;
}

class _ResultBanner extends StatelessWidget {
  const _ResultBanner({required this.result});
  final ConnectionTestResultView result;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = result.ok ? c.success : c.danger;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
              result.ok
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
              size: 18,
              color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
              child: Text(result.message,
                  style: context.text.bodySecondary
                      .copyWith(color: c.text, fontSize: 13.5))),
        ],
      ),
    );
  }
}
