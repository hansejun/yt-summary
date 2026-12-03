import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';
import '../core/network/app_backend.dart';
import '../core/network/fake/fake_data_source.dart';
import '../core/network/local_api_data_source.dart';
import '../features/channels/data/datasources/channel_remote_data_source.dart';
import '../features/channels/data/repositories/channel_repository_impl.dart';
import '../features/channels/domain/repositories/channel_repository.dart';
import '../features/feed/data/repositories/feed_repository_impl.dart';
import '../features/feed/domain/repositories/feed_repository.dart';
import '../features/queue/data/datasources/queue_remote_data_source.dart';
import '../features/queue/data/repositories/queue_repository_impl.dart';
import '../features/queue/domain/repositories/queue_repository.dart';
import '../features/settings/data/repositories/connection_tester_impl.dart';
import '../features/settings/data/repositories/settings_repository_impl.dart';
import '../features/settings/domain/entities/app_settings.dart';
import '../features/settings/domain/repositories/settings_repository.dart';
import '../features/summary/data/datasources/summary_remote_data_source.dart';
import '../features/summary/data/repositories/summary_repository_impl.dart';
import '../features/summary/domain/repositories/summary_repository.dart';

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

  Future<void> setServer({required String baseUrl, required String token}) =>
      update(state.copyWith(baseUrl: baseUrl.trim(), token: token.trim()));

  Future<void> setUseFake(bool v) => update(state.copyWith(useFake: v));

  Future<void> setTheme(AppThemePreference v) =>
      update(state.copyWith(theme: v));
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// 백엔드 데이터 소스 DI 지점.
/// 현재: 가짜 / 로컬 API. 추후 SupabaseDataSource를 여기서 교체한다.
final backendProvider = Provider<AppBackend>((ref) {
  final useFake = ref.watch(settingsProvider.select((s) => s.useFake));
  final baseUrl = ref.watch(settingsProvider.select((s) => s.baseUrl));
  final token = ref.watch(settingsProvider.select((s) => s.token));
  if (useFake) return FakeDataSource();
  final dio = buildDio(baseUrl: baseUrl, token: token);
  ref.onDispose(dio.close);
  return LocalApiDataSource(dio);
});

final summaryDataSourceProvider = Provider<SummaryRemoteDataSource>(
    (ref) => ref.watch(backendProvider));
final queueDataSourceProvider = Provider<QueueRemoteDataSource>(
    (ref) => ref.watch(backendProvider));
final channelDataSourceProvider = Provider<ChannelRemoteDataSource>(
    (ref) => ref.watch(backendProvider));

final feedRepositoryProvider = Provider<FeedRepository>(
    (ref) => FeedRepositoryImpl(ref.watch(summaryDataSourceProvider)));
final summaryRepositoryProvider = Provider<SummaryRepository>(
    (ref) => SummaryRepositoryImpl(ref.watch(summaryDataSourceProvider)));
final queueRepositoryProvider = Provider<QueueRepository>(
    (ref) => QueueRepositoryImpl(ref.watch(queueDataSourceProvider)));
final channelRepositoryProvider = Provider<ChannelRepository>(
    (ref) => ChannelRepositoryImpl(ref.watch(channelDataSourceProvider)));

final connectionTesterProvider = Provider<ConnectionTester>((ref) =>
    ref.watch(settingsProvider.select((s) => s.useFake))
        ? const FakeConnectionTester()
        : const ConnectionTesterImpl());
