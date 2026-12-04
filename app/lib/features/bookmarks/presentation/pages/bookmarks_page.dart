import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/design_system/widgets.dart';
import '../../../feed/presentation/feed_providers.dart';
import '../../../feed/presentation/widgets/sort_button.dart';
import '../../../feed/presentation/widgets/summary_feed_list.dart';

/// 북마크한 요약 모아보기 (`bookmarked=true`).
class BookmarksPage extends ConsumerWidget {
  const BookmarksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(summarySortProvider);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const AppPageHeader(
              title: '북마크',
              subtitle: '나중에 다시 볼 요약',
              actions: [SortButton()]),
          Expanded(
            child: SummaryFeedList(
              query: FeedQuery(bookmarked: true, sort: sort),
              emptyIcon: Icons.bookmark_border_rounded,
              emptyTitle: '북마크한 요약이 없어요',
              emptyMessage: '요약 상세 화면에서 북마크 아이콘을 눌러\n나중에 볼 요약을 모아두세요.',
            ),
          ),
        ],
      ),
    );
  }
}
