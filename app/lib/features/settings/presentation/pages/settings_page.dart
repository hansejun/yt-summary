import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/di.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../domain/entities/app_settings.dart';

/// 계정(로그아웃), 공유 확장 안내, 가짜 모드, 테마.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _signingOut = false;

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('로그아웃할까요?'),
        content: const Text('다시 로그인하려면 이메일로 링크를 받아야 해요.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('로그아웃')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _signingOut = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(toFailure(e).message)));
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  Future<void> _copyIntake() async {
    await Clipboard.setData(ClipboardData(text: AppConfig.intakeUrl));
    AppHaptics.light();
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('주소를 복사했어요')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final user = ref.watch(authUserProvider);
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
                const SectionLabel('계정'),
                AppCard(
                  child: Row(
                    children: [
                      Icon(Icons.account_circle_outlined,
                          size: 22, color: c.accent),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                user?.email ??
                                    (settings.useFake ? '데모 모드' : '로그인 안 됨'),
                                key: const Key('account_email'),
                                style: t.heading.copyWith(fontSize: 15)),
                            const SizedBox(height: 2),
                            Text('이메일 링크로 로그인됨', style: t.caption),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed:
                            (_signingOut || user == null) ? null : _logout,
                        child: const Text('로그아웃'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                const SectionLabel('공유 확장 설정'),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('인테이크 주소', style: t.label),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(AppConfig.intakeUrl,
                                key: const Key('intake_url'),
                                style: t.caption.copyWith(color: c.text)),
                          ),
                          IconButton(
                            tooltip: '주소 복사',
                            onPressed: _copyIntake,
                            icon: Icon(Icons.copy_rounded,
                                size: 20, color: c.textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text('YouTube 공유 시트의 YT Summary 확장 설정에 위 주소와 토큰을 입력하세요.',
                          style: t.caption),
                      const SizedBox(height: AppSpacing.xs),
                      Text('토큰은 Mac에서 `ytsum intake-token --copy`',
                          style: t.caption),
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
                            Text('가짜 데이터 모드',
                                style: t.heading.copyWith(fontSize: 15)),
                            const SizedBox(height: 2),
                            Text('로그인 없이 샘플 데이터로 앱을 시연합니다.', style: t.caption),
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
                            value: AppThemePreference.system,
                            label: Text('시스템')),
                        ButtonSegment(
                            value: AppThemePreference.dark, label: Text('다크')),
                        ButtonSegment(
                            value: AppThemePreference.light,
                            label: Text('라이트')),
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
                  child: Text('YT Summary 0.2.0 · Supabase', style: t.caption),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
