import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yt_summary/app/app.dart';
import 'package:yt_summary/app/di.dart';
import 'package:yt_summary/features/auth/data/fake_auth_repository.dart';
import 'package:yt_summary/core/design_system/widgets.dart';
import 'package:yt_summary/core/network/app_backend.dart';
import 'package:yt_summary/core/network/fake/fake_data_source.dart';

/// 지연 없는 가짜 백엔드.
FakeDataSource newFake() => FakeDataSource(latency: Duration.zero);

/// 앱 전체를 가짜 백엔드로 띄운다.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  String location = '/feed',
  AppBackend? backend,
  FakeAuthRepository? auth,
}) async {
  ThumbnailImage.disableNetworkImages = true;
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(prefs),
    backendProvider.overrideWithValue(backend ?? newFake()),
    authRepositoryProvider.overrideWithValue(auth ?? FakeAuthRepository()),
  ]);
  addTearDown(container.dispose);

  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: YtSummaryApp(initialLocation: location),
  ));
  await tester.pumpAndSettle();
  return container;
}

/// 세로 스크롤 영역 (가로 칩 목록 제외).
Finder verticalScrollable() => find
    .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
    .first;
