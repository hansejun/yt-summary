import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/tokens.dart';
import '../../../../core/design_system/widgets.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/launcher.dart';
import '../../../../core/utils/text_split.dart';
import '../../../feed/presentation/widgets/summary_feed_list.dart';
import '../../domain/entities/summary.dart';
import '../summary_providers.dart';

/// 요약 상세. 열면 읽음 처리된다.
class SummaryDetailPage extends ConsumerStatefulWidget {
  const SummaryDetailPage({super.key, required this.videoId});

  final String videoId;

  @override
  ConsumerState<SummaryDetailPage> createState() => _SummaryDetailPageState();
}

class _SummaryDetailPageState extends ConsumerState<SummaryDetailPage> {
  /// 섹션이 많을 때 접힘 상태를 관리한다. null이면 기본값 사용.
  Set<int>? _expanded;

  static const _manySections = 8;

  /// 목차에서 섹션으로 이동하기 위한 키.
  final _sectionKeys = <int, GlobalKey>{};

  GlobalKey _keyFor(int i) => _sectionKeys.putIfAbsent(i, GlobalKey.new);

  void _jumpTo(int i, Set<int> expanded) {
    AppHaptics.selection();
    if (!expanded.contains(i)) setState(() => _expanded = {...expanded, i});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _sectionKeys[i]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            alignment: 0.02);
      }
    });
  }

  Future<void> _delete(SummaryDetail d) async {
    if (!await confirmDeleteSummary(context, d.title)) return;
    try {
      await deleteSummary(ref, d.videoId);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('요약을 삭제했어요.')));
      Navigator.of(context).maybePop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(toFailure(e).message)));
    }
  }

  Set<int> _initialExpanded(int count) =>
      count > _manySections ? {0, 1} : {for (var i = 0; i < count; i++) i};

  Future<void> _toggleBookmark() async {
    AppHaptics.light();
    try {
      await ref
          .read(summaryDetailControllerProvider(widget.videoId).notifier)
          .toggleBookmark();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(toFailure(e).message)));
    }
  }

  Future<void> _open(String url) async {
    final ok = await openExternalUrl(url);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('링크를 열 수 없습니다.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(summaryDetailControllerProvider(widget.videoId));
    final c = context.colors;
    final detail = async.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (detail != null)
            IconButton(
              tooltip: detail.isBookmarked ? '북마크 해제' : '북마크',
              onPressed: _toggleBookmark,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: Icon(
                  detail.isBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  key: ValueKey(detail.isBookmarked),
                  color: detail.isBookmarked ? c.accent : c.textSecondary,
                ),
              ),
            ),
          if (detail != null)
            PopupMenuButton<String>(
              key: const ValueKey('summary-menu'),
              icon: Icon(Icons.more_horiz_rounded, color: c.textSecondary),
              onSelected: (v) {
                if (v == 'delete') _delete(detail);
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.delete_outline_rounded,
                        color: ctx.colors.danger),
                    title: Text('요약 삭제',
                        style: TextStyle(color: ctx.colors.danger)),
                  ),
                ),
              ],
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: async.when(
        loading: () => const _DetailSkeleton(),
        error: (e, _) => ErrorState(
          error: e,
          onRetry: () =>
              ref.invalidate(summaryDetailControllerProvider(widget.videoId)),
        ),
        data: _buildBody,
      ),
      bottomNavigationBar: detail == null
          ? null
          : Container(
              decoration: BoxDecoration(
                color: c.bg,
                border: Border(top: BorderSide(color: c.border)),
              ),
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
              child: SafeArea(
                top: false,
                child: FilledButton.icon(
                  onPressed: () => _open(detail.youtubeUrl),
                  icon: const Icon(Icons.play_circle_outline_rounded, size: 20),
                  label: const Text('YouTube에서 보기'),
                ),
              ),
            ),
    );
  }

  Widget _buildBody(SummaryDetail d) {
    final c = context.colors;
    final t = context.text;
    final expanded = _expanded ?? _initialExpanded(d.sections.length);
    final readChars = d.tldr.length +
        d.keyPoints.fold<int>(0, (n, k) => n + k.length) +
        d.sections.fold<int>(0, (n, s) => n + s.body.length);
    final tldrSentences = splitSentences(d.tldr);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xxl),
      children: [
        Stack(
          children: [
            ThumbnailImage(
                url: d.thumbnailUrl, aspectRatio: 16 / 9, radius: AppRadii.lg),
            if (d.isLiveArchive)
              Positioned(
                left: 10,
                top: 10,
                child:
                    StatusChip(label: 'LIVE 다시보기', color: c.danger, dot: true),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(d.title, style: t.title.copyWith(height: 1.35)),
        const SizedBox(height: AppSpacing.sm),
        if (d.channelTitle != null)
          Text(d.channelTitle!,
              style: t.body.copyWith(
                  color: c.textSecondary, fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (d.publishedAt != null)
              _MetaPill(
                  key: const ValueKey('detail-uploaded'),
                  icon: Icons.upload_rounded,
                  label: '${formatDate(d.publishedAt)} 업로드'),
            if (formatDuration(d.durationSec).isNotEmpty)
              _MetaPill(
                  icon: Icons.schedule_rounded,
                  label: formatDuration(d.durationSec)),
            _MetaPill(
                icon: Icons.menu_book_rounded,
                label: '${estimateReadMinutes(readChars)}분 읽기'),
            _MetaPill(
                icon: Icons.auto_awesome_rounded,
                label: '${formatRelative(d.createdAt)} 요약'),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),

        // TL;DR
        AppCard(
          gradient: LinearGradient(
            colors: [
              c.accent.withValues(alpha: 0.16),
              AppAccent.violet.withValues(alpha: 0.05),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderColor: c.accent.withValues(alpha: 0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 15, color: c.accent),
                  const SizedBox(width: 6),
                  Text('TL;DR', style: t.overline.copyWith(color: c.accent)),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              if (tldrSentences.length < 3)
                Text(d.tldr,
                    style: t.body.copyWith(fontSize: 15.5, height: 1.65))
              else ...[
                Text(tldrSentences.first,
                    key: const ValueKey('tldr-lead'),
                    style: t.body.copyWith(
                        fontSize: 16,
                        height: 1.55,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: AppSpacing.sm),
                for (final line in tldrSentences.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 9, right: 10),
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                                color: c.accent, shape: BoxShape.circle),
                          ),
                        ),
                        Expanded(
                          child: Text(line,
                              style: t.body.copyWith(
                                  fontSize: 15, height: 1.6)),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),

        if (d.keyPoints.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          const SectionLabel('핵심 포인트'),
          AppCard(
            child: Column(
              children: [
                for (var i = 0; i < d.keyPoints.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                        bottom:
                            i == d.keyPoints.length - 1 ? 0 : AppSpacing.lg),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.accentSoft,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text('${i + 1}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c.accent)),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(child: _KeyPointText(d.keyPoints[i])),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],

        if (d.sections.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          SectionLabel(
            '세부 내용 · ${d.sections.length}',
            trailing: d.sections.length > 2
                ? GestureDetector(
                    onTap: () => setState(() {
                      AppHaptics.selection();
                      _expanded = expanded.length == d.sections.length
                          ? <int>{}
                          : {for (var i = 0; i < d.sections.length; i++) i};
                    }),
                    child: Text(
                      expanded.length == d.sections.length ? '모두 접기' : '모두 펼치기',
                      style: t.label.copyWith(color: c.accent),
                    ),
                  )
                : null,
          ),
          if (d.sections.length >= 3) ...[
            _TableOfContents(
              titles: [for (final sec in d.sections) sec.title],
              onTap: (i) => _jumpTo(i, expanded),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (var i = 0; i < d.sections.length; i++) ...[
            _SectionCard(
              key: _keyFor(i),
              index: i + 1,
              section: d.sections[i],
              expanded: expanded.contains(i),
              onToggle: () => setState(() {
                AppHaptics.selection();
                final next = {...expanded};
                next.contains(i) ? next.remove(i) : next.add(i);
                _expanded = next;
              }),
              onLink: _open,
            ),
            if (i != d.sections.length - 1)
              const SizedBox(height: AppSpacing.sm),
          ],
        ],

        if (d.keywords.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          const SectionLabel('키워드'),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final k in d.keywords)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.surfaceAlt,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    border: Border.all(color: c.border),
                  ),
                  child: Text('#$k',
                      style: t.label.copyWith(fontWeight: FontWeight.w500)),
                ),
            ],
          ),
        ],

        if (d.sources.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          const SectionLabel('출처'),
          for (final s in d.sources) ...[
            AppCard(
              onTap: () => _open(s.url),
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: AppSpacing.md),
              child: Row(
                children: [
                  Icon(Icons.link_rounded, size: 18, color: c.accent),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.body.copyWith(
                                fontSize: 14, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 2),
                        Text(Uri.tryParse(s.url)?.host ?? s.url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption),
                      ],
                    ),
                  ),
                  Icon(Icons.north_east_rounded,
                      size: 16, color: c.textTertiary),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
        if (d.confidence != null) ...[
          const SizedBox(height: AppSpacing.lg),
          Text('요약 신뢰도 ${(d.confidence! * 100).round()}%',
              textAlign: TextAlign.center, style: t.caption),
        ],
      ],
    );
  }
}

/// 메타 정보 알약 (업로드 날짜, 길이, 읽는 시간).
class _MetaPill extends StatelessWidget {
  const _MetaPill({super.key, required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: c.textSecondary),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: c.textSecondary)),
        ],
      ),
    );
  }
}

/// 핵심 포인트: 첫 문장을 굵은 제목으로, 나머지를 설명으로.
class _KeyPointText extends StatelessWidget {
  const _KeyPointText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final parts = splitHeadline(text);
    if (parts.headline == null) {
      return Text(parts.body, style: t.body.copyWith(height: 1.6));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(parts.headline!,
            style: t.body.copyWith(fontWeight: FontWeight.w700, height: 1.5)),
        const SizedBox(height: 3),
        Text(parts.body,
            style: t.body.copyWith(
                fontSize: 14, height: 1.6, color: c.textSecondary)),
      ],
    );
  }
}

/// 세부 내용 목차. 누르면 해당 섹션으로 스크롤한다.
class _TableOfContents extends StatelessWidget {
  const _TableOfContents({required this.titles, required this.onTap});
  final List<String> titles;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return AppCard(
      key: const ValueKey('toc'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xs),
            child: Text('목차', style: t.overline.copyWith(color: c.accent)),
          ),
          for (var i = 0; i < titles.length; i++)
            InkWell(
              onTap: () => onTap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg, vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${i + 1}',
                          style: t.label.copyWith(
                              color: c.textTertiary,
                              fontWeight: FontWeight.w700)),
                    ),
                    Expanded(
                      child: Text(titles[i],
                          style: t.body.copyWith(fontSize: 14.5, height: 1.4)),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
    required this.index,
    required this.section,
    required this.expanded,
    required this.onToggle,
    required this.onLink,
  });

  final int index;
  final SummarySection section;
  final bool expanded;
  final VoidCallback onToggle;
  final void Function(String url) onLink;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    margin: const EdgeInsets.only(right: AppSpacing.md, top: 1),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text('$index',
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: c.accent)),
                  ),
                  Expanded(
                    child: Text(section.title,
                        style: t.heading.copyWith(height: 1.35)),
                  ),
                  if (section.enriched) ...[
                    const SizedBox(width: AppSpacing.sm),
                    StatusChip(label: '🔎 보충됨', color: c.accent),
                  ],
                  const SizedBox(width: AppSpacing.sm),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.keyboard_arrow_down_rounded,
                        color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
                    child: MarkdownBody(
                      data: section.body,
                      styleSheet: _markdownStyle(context),
                      onTapLink: (text, href, title) {
                        if (href != null) onLink(href);
                      },
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  MarkdownStyleSheet _markdownStyle(BuildContext context) {
    final c = context.colors;
    final t = context.text;
    final body = t.body.copyWith(fontSize: 15, height: 1.75);
    return MarkdownStyleSheet(
      p: body,
      // 굵은 글씨는 포인트 색으로 눈에 띄게
      strong: body.copyWith(fontWeight: FontWeight.w700, color: c.accent),
      em: body.copyWith(fontStyle: FontStyle.italic),
      a: body.copyWith(color: c.accent),
      listBullet: body.copyWith(color: c.accent, fontWeight: FontWeight.w700),
      listIndent: 20,
      h1: t.title,
      h2: t.heading,
      h3: t.heading,
      code: TextStyle(
        fontFamily: 'Menlo',
        fontSize: 13,
        color: c.accent,
        backgroundColor: c.surfaceAlt,
      ),
      codeblockDecoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: c.border),
      ),
      codeblockPadding: const EdgeInsets.all(AppSpacing.md),
      blockquoteDecoration: BoxDecoration(
        border: Border(left: BorderSide(color: c.accent, width: 3)),
      ),
      tableBorder: TableBorder.all(
          color: c.border, borderRadius: BorderRadius.circular(6)),
      tableHead: body.copyWith(fontWeight: FontWeight.w700),
      tableBody: body,
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      blockSpacing: AppSpacing.md,
    );
  }
}

class _DetailSkeleton extends StatelessWidget {
  const _DetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      physics: const NeverScrollableScrollPhysics(),
      children: const [
        AspectRatio(
            aspectRatio: 16 / 9,
            child: SkeletonBox(height: double.infinity, radius: 16)),
        SizedBox(height: AppSpacing.lg),
        SkeletonBox(height: 20),
        SizedBox(height: 8),
        SkeletonBox(width: 180, height: 20),
        SizedBox(height: AppSpacing.xl),
        SkeletonBox(height: 110, radius: 16),
        SizedBox(height: AppSpacing.lg),
        SkeletonBox(height: 160, radius: 16),
      ],
    );
  }
}
