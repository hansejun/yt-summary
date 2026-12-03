import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../domain/entities/queue.dart';
import '../queue_providers.dart';

/// 등록 결과를 사용자 메시지로 변환한다.
String enqueueResultMessage(EnqueueResult r, QueueKind kind) =>
    switch (r.outcome) {
      EnqueueOutcome.queued => kind == QueueKind.subscribe
          ? '채널 구독을 예약했어요 · 다음 sync 때 반영됩니다'
          : '예약됨 · 다음 sync 때 요약됩니다',
      EnqueueOutcome.alreadyQueued => '이미 예약된 항목이에요',
      EnqueueOutcome.alreadySummarized => '이미 요약된 영상이에요',
    };

/// YouTube URL을 붙여넣어 `POST /queue`로 예약하는 바텀시트.
/// (Share Extension이 생기기 전 임시 등록 경로이자 이후에도 유용한 수동 경로)
class AddQueueSheet extends ConsumerStatefulWidget {
  const AddQueueSheet({super.key, required this.onOpenSummary});

  /// already_summarized일 때 "열기" 액션에서 호출한다.
  final void Function(String videoId) onOpenSummary;

  @override
  ConsumerState<AddQueueSheet> createState() => _AddQueueSheetState();
}

class _AddQueueSheetState extends ConsumerState<AddQueueSheet> {
  final _controller = TextEditingController();
  QueueKind _kind = QueueKind.summarize;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      setState(() {
        _controller.text = data!.text!;
        _error = null;
      });
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'YouTube 링크를 입력하세요.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final result =
          await ref.read(queueControllerProvider.notifier).enqueue(text, _kind);
      AppHaptics.light();
      navigator.pop();
      messenger.showSnackBar(SnackBar(
        content: Text(enqueueResultMessage(result, _kind)),
        action: result.outcome == EnqueueOutcome.alreadySummarized &&
                result.videoId != null
            ? SnackBarAction(
                label: '열기',
                onPressed: () => widget.onOpenSummary(result.videoId!),
              )
            : null,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = toFailure(e).message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.xl + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('요약 예약', style: t.title),
          const SizedBox(height: 4),
          Text('YouTube 링크를 붙여넣으면 다음 ytsum sync 때 처리돼요.',
              style: t.bodySecondary),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _controller,
            minLines: 1,
            maxLines: 3,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              hintText: 'https://youtu.be/…  또는  @채널핸들',
              suffixIcon: IconButton(
                tooltip: '붙여넣기',
                onPressed: _paste,
                icon: Icon(Icons.content_paste_rounded,
                    size: 20, color: c.textSecondary),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<QueueKind>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                  value: QueueKind.summarize,
                  icon: Icon(Icons.auto_awesome_rounded, size: 16),
                  label: Text('영상 요약')),
              ButtonSegment(
                  value: QueueKind.subscribe,
                  icon: Icon(Icons.rss_feed_rounded, size: 16),
                  label: Text('채널 구독')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) {
              AppHaptics.selection();
              setState(() => _kind = s.first);
            },
            style: SegmentedButton.styleFrom(
              backgroundColor: c.surfaceAlt,
              selectedBackgroundColor: c.accentSoft,
              selectedForegroundColor: c.accent,
              foregroundColor: c.textSecondary,
              side: BorderSide(color: c.border),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, size: 16, color: c.danger),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(_error!,
                        style: t.bodySecondary.copyWith(color: c.danger))),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('예약하기'),
          ),
        ],
      ),
    );
  }
}
