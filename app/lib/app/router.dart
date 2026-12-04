import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design_system/tokens.dart';
import '../features/auth/presentation/pages/login_page.dart';
import '../features/bookmarks/presentation/pages/bookmarks_page.dart';
import '../features/channels/presentation/pages/channel_detail_page.dart';
import '../features/channels/presentation/pages/channels_page.dart';
import '../features/feed/presentation/pages/feed_page.dart';
import '../features/queue/presentation/pages/queue_page.dart';
import '../features/queue/presentation/queue_providers.dart';
import '../features/settings/presentation/pages/settings_page.dart';
import '../features/summary/presentation/pages/summary_detail_page.dart';
import '../features/youtube/presentation/pages/channel_search_page.dart';
import '../features/youtube/presentation/pages/youtube_channel_page.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// go_router 설정. 하단 탭 5개(피드/대기열/채널/북마크/설정) + 루트 스택
/// (요약 상세, 채널 상세, YouTube 채널 검색, YouTube 채널 영상 목록).
///
/// [isLoggedIn]이 false면 항상 `/login`으로 보내고, 로그인 상태에서 `/login`이면 피드로 보낸다.
/// 로그인 메일 링크(`com.hansejun.ytsummary://login-callback?...`)가 라우트로 들어와도
/// 세션 처리는 supabase_flutter가 하므로 여기서는 화면만 정리한다.
GoRouter buildRouter({
  String initialLocation = '/feed',
  required bool Function() isLoggedIn,
  Listenable? refreshListenable,
}) =>
    GoRouter(
      navigatorKey: _rootKey,
      initialLocation: initialLocation,
      refreshListenable: refreshListenable,
      redirect: (context, state) {
        final loggedIn = isLoggedIn();
        final uri = state.uri;
        final isAuthCallback = uri.toString().contains('login-callback');
        final atLogin = uri.path == '/login';
        if (isAuthCallback) return loggedIn ? '/feed' : '/login';
        if (!loggedIn) return atLogin ? null : '/login';
        if (atLogin) return '/feed';
        return null;
      },
      onException: (context, state, router) =>
          router.go(isLoggedIn() ? '/feed' : '/login'),
      routes: [
        GoRoute(
          path: '/login',
          builder: (_, __) => const LoginPage(),
        ),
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
                path: '/channels',
                builder: (_, __) => const ChannelsPage(),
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
          path: '/channel/:id',
          parentNavigatorKey: _rootKey,
          pageBuilder: (context, state) => CupertinoPage(
            key: state.pageKey,
            child: ChannelDetailPage(channelId: state.pathParameters['id']!),
          ),
        ),
        GoRoute(
          path: '/channels/search',
          parentNavigatorKey: _rootKey,
          pageBuilder: (context, state) => CupertinoPage(
            key: state.pageKey,
            child: const ChannelSearchPage(),
          ),
        ),
        GoRoute(
          path: '/yt/:ucid',
          parentNavigatorKey: _rootKey,
          pageBuilder: (context, state) => CupertinoPage(
            key: state.pageKey,
            child: YoutubeChannelPage(
              youtubeChannelId: state.pathParameters['ucid']!,
              initialTitle: state.uri.queryParameters['title'],
            ),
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
              icon: Icon(Icons.subscriptions_outlined),
              selectedIcon: Icon(Icons.subscriptions_rounded),
              label: '채널',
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
