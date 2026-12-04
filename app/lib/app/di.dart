import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/app_config.dart';
import '../core/network/app_backend.dart';
import '../core/network/fake/fake_data_source.dart';
import '../core/network/supabase/supabase_data_source.dart';
import '../features/auth/data/fake_auth_repository.dart';
import '../features/auth/data/supabase_auth_repository.dart';
import '../features/auth/domain/auth_repository.dart';
import '../features/channels/data/datasources/channel_remote_data_source.dart';
import '../features/channels/data/repositories/channel_repository_impl.dart';
import '../features/channels/domain/repositories/channel_repository.dart';
import '../features/feed/data/repositories/feed_repository_impl.dart';
import '../features/feed/domain/repositories/feed_repository.dart';
import '../features/queue/data/datasources/queue_remote_data_source.dart';
import '../features/queue/data/repositories/queue_repository_impl.dart';
import '../features/queue/domain/repositories/queue_repository.dart';
import '../features/settings/data/repositories/settings_repository_impl.dart';
import '../features/settings/domain/entities/app_settings.dart';
import '../features/settings/domain/repositories/settings_repository.dart';
import '../features/summary/data/datasources/summary_remote_data_source.dart';
import '../features/summary/data/repositories/summary_repository_impl.dart';
import '../features/summary/domain/repositories/summary_repository.dart';
import '../features/youtube/data/datasources/youtube_remote_data_source.dart';

/// main()에서 override 한다.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPreferencesProvider를 override 하세요'),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepositoryImpl(ref.watch(sharedPreferencesProvider)),
);

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(settingsRepositoryProvider).load();

  Future<void> update(AppSettings next) async {
    state = next;
    await ref.read(settingsRepositoryProvider).save(next);
  }

  Future<void> setUseFake(bool v) => update(state.copyWith(useFake: v));

  Future<void> setTheme(AppThemePreference v) =>
      update(state.copyWith(theme: v));
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// 인증 저장소. Supabase 설정이 없으면(데모/테스트) 가짜 저장소를 쓴다.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (!AppConfig.isSupabaseConfigured) {
    return FakeAuthRepository(signedIn: false);
  }
  return SupabaseAuthRepository(Supabase.instance.client.auth);
});

/// 현재 로그인 사용자 (세션 변화를 구독). 로그아웃 상태면 null.
class AuthUserNotifier extends Notifier<AppUser?> {
  @override
  AppUser? build() {
    final repo = ref.watch(authRepositoryProvider);
    final sub = repo.changes.listen((u) => state = u);
    ref.onDispose(sub.cancel);
    return repo.currentUser;
  }
}

final authUserProvider =
    NotifierProvider<AuthUserNotifier, AppUser?>(AuthUserNotifier.new);

/// 라우터가 보는 로그인 여부. 가짜 데이터 모드(데모)는 로그인 없이 통과한다.
final isLoggedInProvider = Provider<bool>((ref) {
  final useFake = ref.watch(settingsProvider.select((s) => s.useFake));
  return useFake || ref.watch(authUserProvider) != null;
});

/// 백엔드 데이터 소스 DI 지점: 가짜(데모/테스트) 또는 Supabase.
final backendProvider = Provider<AppBackend>((ref) {
  final useFake = ref.watch(settingsProvider.select((s) => s.useFake));
  if (useFake) return FakeDataSource();
  // 사용자가 바뀌면(로그아웃/재로그인) 백엔드와 그 위의 캐시 상태를 모두 새로 만든다.
  ref.watch(authUserProvider.select((u) => u?.id));
  return SupabaseDataSource(Supabase.instance.client);
});

final summaryDataSourceProvider =
    Provider<SummaryRemoteDataSource>((ref) => ref.watch(backendProvider));
final queueDataSourceProvider =
    Provider<QueueRemoteDataSource>((ref) => ref.watch(backendProvider));
final channelDataSourceProvider =
    Provider<ChannelRemoteDataSource>((ref) => ref.watch(backendProvider));
final youtubeDataSourceProvider =
    Provider<YoutubeRemoteDataSource>((ref) => ref.watch(backendProvider));

final feedRepositoryProvider = Provider<FeedRepository>(
    (ref) => FeedRepositoryImpl(ref.watch(summaryDataSourceProvider)));
final summaryRepositoryProvider = Provider<SummaryRepository>(
    (ref) => SummaryRepositoryImpl(ref.watch(summaryDataSourceProvider)));
final queueRepositoryProvider = Provider<QueueRepository>(
    (ref) => QueueRepositoryImpl(ref.watch(queueDataSourceProvider)));
final channelRepositoryProvider = Provider<ChannelRepository>(
    (ref) => ChannelRepositoryImpl(ref.watch(channelDataSourceProvider)));
