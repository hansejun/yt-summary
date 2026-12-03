import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/di.dart';
import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';

enum _Phase { input, sending, sent }

/// 이메일 매직 링크 로그인 화면.
///
/// 이메일 입력 → "로그인 링크 보내기" → 메일함의 링크를 누르면 앱이 다시 열리며
/// 세션이 만들어지고 라우터가 피드로 이동시킨다.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _email = TextEditingController();
  _Phase _phase = _Phase.input;
  String? _error;
  String _sentTo = '';

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  bool get _valid {
    final v = _email.text.trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v);
  }

  Future<void> _send() async {
    if (!_valid || _phase == _Phase.sending) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    setState(() {
      _phase = _Phase.sending;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendMagicLink(email);
      if (!mounted) return;
      AppHaptics.light();
      setState(() {
        _phase = _Phase.sent;
        _sentTo = email;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.input;
        _error = toFailure(e).message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.auto_awesome_mosaic_rounded,
                      size: 40, color: c.accent),
                  const SizedBox(height: AppSpacing.lg),
                  Text('YT Summary', style: t.title),
                  const SizedBox(height: AppSpacing.xs),
                  Text('이메일로 로그인 링크를 받아 로그인합니다.', style: t.bodySecondary),
                  const SizedBox(height: AppSpacing.xl),
                  if (_phase == _Phase.sent)
                    _buildSent(context)
                  else
                    _buildForm(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final c = context.colors;
    final sending = _phase == _Phase.sending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _email,
          enabled: !sending,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _send(),
          decoration: const InputDecoration(hintText: '이메일 주소'),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(_error!,
                    key: const Key('login_error'),
                    style: context.text.bodySecondary
                        .copyWith(color: c.danger, fontSize: 13.5)),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: (_valid && !sending) ? _send : null,
          child: sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('로그인 링크 보내기'),
        ),
      ],
    );
  }

  Widget _buildSent(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.mark_email_read_outlined, size: 28, color: c.accent),
              const SizedBox(height: AppSpacing.md),
              Text('메일함에서 로그인 링크를 누르세요',
                  style: t.heading.copyWith(fontSize: 16)),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '$_sentTo 로 링크를 보냈어요. iPhone의 메일 앱에서 링크를 누르면 '
                '이 앱이 열리며 로그인됩니다. 메일이 보이지 않으면 스팸함도 확인하세요.',
                style: t.bodySecondary,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton(
          onPressed: _send,
          child: const Text('링크 다시 보내기'),
        ),
        TextButton(
          onPressed: () => setState(() {
            _phase = _Phase.input;
            _error = null;
          }),
          child: const Text('다른 이메일로 로그인'),
        ),
      ],
    );
  }
}
