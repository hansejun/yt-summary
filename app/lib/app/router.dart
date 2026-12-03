import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design_system/tokens.dart';
import '../features/bookmarks/presentation/pages/bookmarks_page.dart';
import '../features/channels/presentation/pages/channels_page.dart';
import '../features/feed/presentation/pages/feed_page.dart';
import '../features/queue/presentation/pages/queue_page.dart';
import '../features/queue/presentation/queue_providers.dart';
import '../features/settings/presentation/pages/settings_page.dart';
import '../features/summary/presentation/pages/summary_detail_page.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// go_router 설정. 하단 탭 4개(피드/대기열/북마크/설정) + 루트 스택(상세, 채널 관리).
GoRouter buildRouter({String initialLocation = '/feed'}) => GoRouter(
      navigatorKey: _rootKey,
      initialLocation: initialLocation,
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => _Shell(shell: shell),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/feed',
                builder: (_, __) => const FeedPage(),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/queue',
                builder: (_, __) => const QueuePage(),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/bookmarks',
                builder: (_, __) => const BookmarksPage(),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/settings',
                builder: (_, __) => const SettingsPage(),
              ),
            ]),
          ],
        ),
        GoRoute(
          path: '/summary/:id',
          parentNavigatorKey: _rootKey,
          pageBuilder: (context, state) => CupertinoPage(
            key: state.pageKey,
            child: SummaryDetailPage(videoId: state.pathParameters['id']!),
          ),
        ),
        GoRoute(
          path: '/channels',
          parentNavigatorKey: _rootKey,
          pageBuilder: (context, state) => CupertinoPage(
            key: state.pageKey,
            child: const ChannelsPage(),
          ),
        ),
      ],
    );

class _Shell extends ConsumerWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final pending =
        ref.watch(queueControllerProvider).valueOrNull?.pendingCount ?? 0;
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border)),
        ),
        child: NavigationBar(
          selectedIndex: shell.currentIndex,
          onDestinationSelected: (i) {
            if (i != shell.currentIndex) {
              HapticFeedback.selectionClick();
            }
            shell.goBranch(i, initialLocation: i == shell.currentIndex);
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.auto_awesome_mosaic_outlined),
              selectedIcon: Icon(Icons.auto_awesome_mosaic_rounded),
              label: '피드',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: pending > 0,
                label: Text('$pending'),
                backgroundColor: c.accent,
                child: const Icon(Icons.schedule_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: pending > 0,
                label: Text('$pending'),
                backgroundColor: c.accent,
                child: const Icon(Icons.schedule_rounded),
              ),
              label: '대기열',
            ),
            const NavigationDestination(
              icon: Icon(Icons.bookmark_border_rounded),
              selectedIcon: Icon(Icons.bookmark_rounded),
              label: '북마크',
            ),
            const NavigationDestination(
              icon: Icon(Icons.tune_rounded),
              selectedIcon: Icon(Icons.tune_rounded),
              label: '설정',
            ),
          ],
        ),
      ),
    );
  }
}
