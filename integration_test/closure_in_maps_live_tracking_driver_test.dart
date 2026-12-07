import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:speedygo_driver_app/app/app.dart';
import 'package:speedygo_driver_app/core/constants/app_constants.dart';
import 'package:speedygo_driver_app/core/locale/locale_controller.dart';
import 'package:speedygo_driver_app/core/storage/session_store.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/auth/data/models.dart';
import 'package:speedygo_driver_app/features/first_launch_intro/application/first_launch_intro_store.dart';

/// IN-MAPS Driver: real Geolocator + Nest Geoapify route on current delivery.
///
/// Tokens via dart-define (device cannot read host session files).
/// Does NOT fake DeviceLocationSource — emulator GPS drives the publisher.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const access = String.fromEnvironment('C12_ACCESS_TOKEN');
  const refresh = String.fromEnvironment('C12_REFRESH_TOKEN');
  const holdSeconds = int.fromEnvironment(
    'IN_MAPS_HOLD_SECONDS',
    defaultValue: 75,
  );
  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );

  Future<void> pumpFrames(WidgetTester tester, Duration total) async {
    final end = DateTime.now().add(total);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await pumpFrames(tester, const Duration(milliseconds: 200));
      if (finder.evaluate().isNotEmpty) return;
    }
    throw TestFailure('Timed out waiting for $finder');
  }

  Future<void> shot(String name) async {
    // Screenshots are best-effort and must never block the GPS/publisher hold.
    try {
      await binding.convertFlutterSurfaceToImage().timeout(
        const Duration(seconds: 5),
      );
      await binding.takeScreenshot(name).timeout(const Duration(seconds: 5));
      // ignore: avoid_print
      print('IN_MAPS_SHOT:$name');
    } catch (e) {
      // ignore: avoid_print
      print('IN_MAPS_SHOT_FAIL:$name:$e');
    }
  }

  testWidgets('IN-MAPS driver live map + native GPS publisher hold', (
    tester,
  ) async {
    final evidence = <String, dynamic>{
      'suite': 'IN-MAPS',
      'role': 'DRIVER',
      'locale': localeCode,
      'sha': '1f2b0571f3dbed56d27e432b9a84a104b87c3f9c',
      'fakeLocationOverride': false,
      'publisher': 'DriverHomeController+Geolocator',
      'at': DateTime.now().toUtc().toIso8601String(),
      'steps': <Map<String, dynamic>>[],
    };
    void step(String id, {String status = 'PASS', Map<String, dynamic>? extra}) {
      (evidence['steps'] as List).add({
        'id': id,
        'status': status,
        ...?extra,
      });
      // ignore: avoid_print
      print('IN_MAPS_STEP:$id:$status');
    }

    expect(access.isNotEmpty, isTrue, reason: 'C12_ACCESS_TOKEN required');
    expect(refresh.isNotEmpty, isTrue, reason: 'C12_REFRESH_TOKEN required');

    final memoryStore = MemorySessionStore();
    await memoryStore.write(
      TokenPair(
        accessToken: access,
        refreshToken: refresh,
        expiresIn: 3600,
        tokenType: 'Bearer',
      ),
    );

    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(memoryStore),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        firstLaunchIntroStoreProvider.overrideWithValue(
          MemoryFirstLaunchIntroStore(completed: true),
        ),
      ],
    );
    await container.read(localeControllerProvider.notifier).restore();
    await container
        .read(localeControllerProvider.notifier)
        .setLocale(localeCode == 'ar' ? 'ar' : 'fr');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SpeedyGoApp(),
      ),
    );
    await pumpFrames(tester, const Duration(seconds: 8));

    if (find.byKey(const Key('splash_restore_retry')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('splash_restore_retry')));
      await pumpFrames(tester, const Duration(seconds: 4));
    }

    BuildContext? routerCtx;
    for (final key in const [
      Key('open_current_delivery'),
      Key('availability_card'),
      Key('delivery_live_map'),
      Key('shell_menu_button'),
      Key('nav_orders'),
    ]) {
      final f = find.byKey(key);
      if (f.evaluate().isNotEmpty) {
        routerCtx = tester.element(f.first);
        break;
      }
    }
    // Visit Home first so DriverHomeController.bootstrap() starts the real
    // Geolocator publisher (shell alone does not call bootstrap).
    if (routerCtx != null) {
      GoRouter.of(routerCtx).go(AppRoutes.home);
      await pumpFrames(tester, const Duration(seconds: 6));
      step('home_bootstrap');
      // Refresh router context after navigation.
      if (find.byKey(const Key('availability_card')).evaluate().isNotEmpty) {
        routerCtx = tester.element(find.byKey(const Key('availability_card')));
      } else if (find.byKey(const Key('open_current_delivery')).evaluate().isNotEmpty) {
        routerCtx = tester.element(find.byKey(const Key('open_current_delivery')));
      }
    } else {
      step('home_bootstrap', status: 'NO_ROUTER_CONTEXT');
    }

    if (find.byKey(const Key('open_current_delivery')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('open_current_delivery')));
      await pumpFrames(tester, const Duration(seconds: 3));
      step('open_current_delivery');
    } else if (find.byKey(const Key('delivery_live_map')).evaluate().isEmpty) {
      if (routerCtx != null) {
        GoRouter.of(routerCtx!).go(AppRoutes.currentDelivery);
        await pumpFrames(tester, const Duration(seconds: 4));
        step('go_current_delivery');
      } else {
        step('open_current_delivery', status: 'NO_NAV_CONTEXT');
      }
    } else {
      step('open_current_delivery', status: 'ALREADY_ON_DELIVERY');
    }

    await waitFor(tester, find.byKey(const Key('delivery_live_map')));
    step('delivery_live_map_visible');

    final routeReady = find.byKey(const Key('delivery_route_ready'));
    final selfReady = find.byKey(const Key('delivery_self_marker_ready'));
    final endRoute = DateTime.now().add(const Duration(seconds: 90));
    var sawRoute = false;
    var sawSelf = false;
    while (DateTime.now().isBefore(endRoute)) {
      await pumpFrames(tester, const Duration(milliseconds: 250));
      if (routeReady.evaluate().isNotEmpty) sawRoute = true;
      if (selfReady.evaluate().isNotEmpty) sawSelf = true;
      if (sawRoute && sawSelf) break;
    }
    step('self_marker', status: sawSelf ? 'PASS' : 'FAIL', extra: {
      'present': sawSelf,
    });
    step('route_polyline', status: sawRoute ? 'PASS' : 'FAIL', extra: {
      'present': sawRoute,
      'routeUnavailable': find
          .byKey(const Key('delivery_route_unavailable'))
          .evaluate()
          .isNotEmpty,
    });
    // ignore: avoid_print
    print('IN_MAPS_PROGRESS:self=$sawSelf route=$sawRoute');

    // Emit early evidence so orchestrator can SIGTERM after GPS proof
    // without losing Driver native map/route results.
    evidence['pass'] = sawSelf && sawRoute;
    // ignore: avoid_print
    print('IN_MAPS_EVIDENCE:${jsonEncode(evidence)}');

    // Hold for native publisher even if route is still resolving — orchestrator
    // moves emulator GPS during this window.
    final holdUntil = DateTime.now().add(Duration(seconds: holdSeconds));
    var ticks = 0;
    while (DateTime.now().isBefore(holdUntil)) {
      await pumpFrames(tester, const Duration(seconds: 1));
      ticks++;
      if (!sawSelf && selfReady.evaluate().isNotEmpty) sawSelf = true;
      if (!sawRoute && routeReady.evaluate().isNotEmpty) sawRoute = true;
    }
    step('gps_publisher_hold', extra: {
      'holdSeconds': holdSeconds,
      'pumpTicks': ticks,
      'selfAfterHold': sawSelf,
      'routeAfterHold': sawRoute,
    });
    await shot('dr_map_after_gps_hold');

    evidence['pass'] = sawSelf && sawRoute;
    expect(sawSelf, isTrue, reason: 'Driver self marker from real GPS');
    expect(sawRoute, isTrue, reason: 'Geoapify road route via Nest');
    // ignore: avoid_print
    print('IN_MAPS_EVIDENCE:${jsonEncode(evidence)}');
    expect(evidence['pass'], isTrue);
  });
}
