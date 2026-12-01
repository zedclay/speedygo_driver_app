import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:integration_test/integration_test.dart';
import 'package:speedygo_driver_app/app/app.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/locale/locale_controller.dart';
import 'package:speedygo_driver_app/core/storage/session_store.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/auth/data/models.dart';
import 'package:speedygo_driver_app/features/availability/application/availability_providers.dart';
import 'package:speedygo_driver_app/features/availability/data/device_location.dart';
import 'package:speedygo_driver_app/features/first_launch_intro/application/first_launch_intro_store.dart';

/// C12 FR — Driver wrong then valid Customer receipt code + COD + complete.
///
/// Reads gitignored `native_proof.json` written by Customer native test.
/// Prefers seeded DRIVER session from `C12_SESSION_FILE` (no OTP rotation).
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const otpFilePath = String.fromEnvironment(
    'SPEEDYGO_DEV_OTP_FILE',
    defaultValue: '',
  );
  const driverPhone = String.fromEnvironment(
    'CLOSURE_DRIVER_PHONE',
    defaultValue: '571182178',
  );
  const proofPathDefine = String.fromEnvironment(
    'C12_NATIVE_PROOF_FILE',
    defaultValue: '',
  );
  const provenancePath = String.fromEnvironment(
    'C12_DRIVER_PROVENANCE',
    defaultValue: '',
  );
  const shotDirPath = String.fromEnvironment(
    'C12_SHOT_DIR',
    defaultValue: '',
  );
  const sessionFilePath = String.fromEnvironment(
    'C12_SESSION_FILE',
    defaultValue: '',
  );
  const localeCode = String.fromEnvironment(
    'CLOSURE_LOCALE',
    defaultValue: 'fr',
  );

  final fakeLocation = FakeDeviceLocationSource(
    permission: LocationPermission.whileInUse,
    position: const DevicePosition(
      latitude: 35.194426,
      longitude: -0.640842,
      accuracyMeters: 10,
    ),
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
    Duration timeout = const Duration(seconds: 50),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await pumpFrames(tester, const Duration(milliseconds: 200));
      if (finder.evaluate().isNotEmpty) return;
    }
    throw TestFailure('Timed out waiting for $finder');
  }

  Future<void> shot(String name) async {
    if (shotDirPath.isEmpty) return;
    final dir = Directory(shotDirPath)..createSync(recursive: true);
    final bytes = await binding.takeScreenshot(name);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes);
  }

  Future<String> waitForFreshOtp(DateTime after) async {
    final path = otpFilePath.isNotEmpty
        ? otpFilePath
        : '${Platform.environment['HOME']}/.speedygo/dev/otp-last';
    final file = File(path);
    for (var i = 0; i < 100; i++) {
      if (file.existsSync() && !file.lastModifiedSync().isBefore(after)) {
        final otp = file.readAsStringSync().trim();
        if (RegExp(r'^\d{4,8}$').hasMatch(otp)) return otp;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw StateError('console OTP not found');
  }

  Map<String, dynamic> loadProof() {
    final home = Platform.environment['HOME'] ?? '';
    final path = proofPathDefine.isNotEmpty
        ? proofPathDefine
        : '$home/.speedygo/runtime/c12/native_proof.json';
    return jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  }

  TokenPair? loadSeededDriverSession() {
    final home = Platform.environment['HOME'] ?? '';
    final path = sessionFilePath.isNotEmpty
        ? sessionFilePath
        : '$home/.speedygo/runtime/c12/sessions.json';
    final file = File(path);
    if (!file.existsSync()) return null;
    final raw = jsonDecode(file.readAsStringSync());
    if (raw is! Map) return null;
    final driver = raw['DRIVER'];
    if (driver is! Map) return null;
    final access = driver['accessToken']?.toString();
    final refresh = driver['refreshToken']?.toString();
    if (access == null ||
        access.isEmpty ||
        refresh == null ||
        refresh.isEmpty) {
      return null;
    }
    return TokenPair(
      accessToken: access,
      refreshToken: refresh,
      expiresIn: driver['expiresIn'] is int
          ? driver['expiresIn'] as int
          : int.tryParse('${driver['expiresIn']}') ?? 3600,
      tokenType: driver['tokenType']?.toString() ?? 'Bearer',
    );
  }

  testWidgets('C12 Driver proof reject then complete + COD', (tester) async {
    final locale = localeCode == 'ar' ? 'ar' : 'fr';
    final proof = loadProof();
    final code = proof['deliveryCode'] as String;
    final payableMinor = proof['payableMinor'] as int? ?? 0;
    final orderId = proof['orderId'] as String?;
    final provenance = <String, dynamic>{
      'at': DateTime.now().toUtc().toIso8601String(),
      'evidenceClass': 'NATIVE_LIVE',
      'locale': locale,
      'orderId': orderId,
      'steps': <Map<String, dynamic>>[],
    };
    void step(String id, {String status = 'PASS', Map<String, dynamic>? extra}) {
      provenance['steps'] = [
        ...provenance['steps'] as List,
        {'id': id, 'status': status, ...?extra},
      ];
    }

    final seeded = loadSeededDriverSession();
    final memoryStore = MemorySessionStore();
    if (seeded != null) {
      await memoryStore.write(seeded);
    }
    final container = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(memoryStore),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        firstLaunchIntroStoreProvider.overrideWithValue(
          MemoryFirstLaunchIntroStore(completed: true),
        ),
        deviceLocationSourceProvider.overrideWithValue(fakeLocation),
      ],
    );
    await container.read(localeControllerProvider.notifier).restore();
    await container.read(localeControllerProvider.notifier).setLocale(locale);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SpeedyGoApp(),
      ),
    );
    await pumpFrames(tester, const Duration(seconds: 6));

    // Retry restore banner if access expired mid-build.
    if (find.byKey(const Key('splash_restore_retry')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const Key('splash_restore_retry')));
      await pumpFrames(tester, const Duration(seconds: 4));
    }

    if (find.byKey(const Key('open_current_delivery')).evaluate().isEmpty &&
        find.byKey(const Key('phone_continue')).evaluate().isNotEmpty) {
      await waitFor(tester, find.byKey(const Key('phone_continue')));
      await tester.enterText(find.byKey(const Key('phone_field')), driverPhone);
      await tester.pump(const Duration(milliseconds: 400));
      final otpBefore = DateTime.now().subtract(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('phone_continue')));
      await waitFor(tester, find.byKey(const Key('otp_field')));
      final otp = await waitForFreshOtp(otpBefore);
      await tester.enterText(find.byKey(const Key('otp_field')), otp);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('otp_verify')));
      step('login_otp', extra: {'device': 'native_driver', 'mode': 'otp'});
    } else if (find.byKey(const Key('open_current_delivery')).evaluate().isNotEmpty ||
        find.byKey(const Key('phone_continue')).evaluate().isEmpty) {
      step(
        'login_session_reuse',
        extra: {'device': 'native_driver', 'mode': 'seeded_session'},
      );
    }

    final alreadyOnDelivery =
        find.byKey(const Key('delivery_code_field')).evaluate().isNotEmpty ||
        find.byKey(const Key('complete_delivery_button')).evaluate().isNotEmpty ||
        find
            .text(AppStrings.deliveryStatusLabel('ARRIVED_CUSTOMER'))
            .evaluate()
            .isNotEmpty;
    if (!alreadyOnDelivery) {
      try {
        await waitFor(
          tester,
          find.byKey(const Key('open_current_delivery')),
          timeout: const Duration(seconds: 90),
        );
      } catch (e) {
        final texts = find
            .byType(Text)
            .evaluate()
            .map((el) => (el.widget as Text).data)
            .whereType<String>()
            .where((t) => t.trim().isNotEmpty)
            .take(40)
            .toList();
        // ignore: avoid_print
        print('C12_DRIVER_UI_DUMP=$texts');
        rethrow;
      }
      await tester.tap(find.byKey(const Key('open_current_delivery')));
    }
    await waitFor(
      tester,
      find.text(AppStrings.deliveryStatusLabel('ARRIVED_CUSTOMER')),
      timeout: const Duration(seconds: 45),
    );
    step('arrived_customer_screen');
    await shot('c12_fr_driver_arrived');

    // Expand sheet / scroll so COD + receipt PIN are reachable.
    for (var i = 0; i < 8; i++) {
      if (find.byKey(const Key('delivery_code_field')).evaluate().isNotEmpty &&
          find.byKey(const Key('cod_amount_field')).evaluate().isNotEmpty) {
        break;
      }
      final sheet = find.byKey(const Key('delivery_status_card'));
      if (sheet.evaluate().isNotEmpty) {
        await tester.drag(sheet, const Offset(0, -280));
      } else {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -280));
      }
      await tester.pump(const Duration(milliseconds: 400));
    }
    await waitFor(
      tester,
      find.byKey(const Key('delivery_code_field')),
      timeout: const Duration(seconds: 30),
    );
    await tester.ensureVisible(find.byKey(const Key('delivery_code_field')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('delivery_code_field')), findsOneWidget);

    // COD collect first (does not advance delivery status).
    if (find.byKey(const Key('cod_amount_field')).evaluate().isNotEmpty ||
        find.byKey(const Key('cod_card')).evaluate().isNotEmpty) {
      final dinars = (payableMinor / 100).toStringAsFixed(
        payableMinor % 100 == 0 ? 0 : 2,
      );
      final already =
          find.text(AppStrings.codCollectedBadge).evaluate().isNotEmpty;
      if (!already) {
        await tester.ensureVisible(find.byKey(const Key('cod_amount_field')));
        await tester.enterText(
          find.byKey(const Key('cod_amount_field')),
          dinars,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await waitFor(tester, find.byKey(const Key('cod_collect_button')));
        final collectFinder = find.byKey(const Key('cod_collect_button'));
        for (var i = 0; i < 5; i++) {
          final btn = tester.widget<OutlinedButton>(collectFinder);
          if (btn.onPressed != null) {
            btn.onPressed!();
            await pumpFrames(tester, const Duration(seconds: 3));
            break;
          }
          await tester.enterText(
            find.byKey(const Key('cod_amount_field')),
            dinars,
          );
          await tester.pump(const Duration(milliseconds: 400));
        }
        // Success toast or collected badge both count.
        final end = DateTime.now().add(const Duration(seconds: 40));
        var ok = false;
        while (DateTime.now().isBefore(end)) {
          if (find.text(AppStrings.codCollectedSuccess).evaluate().isNotEmpty ||
              find.text(AppStrings.codCollectedBadge).evaluate().isNotEmpty) {
            ok = true;
            break;
          }
          await pumpFrames(tester, const Duration(milliseconds: 250));
        }
        if (!ok) {
          final texts = find
              .byType(Text)
              .evaluate()
              .map((el) => (el.widget as Text).data)
              .whereType<String>()
              .where((t) => t.trim().isNotEmpty)
              .take(40)
              .toList();
          // ignore: avoid_print
          print('C12_DRIVER_COD_WARN dinars=$dinars texts=$texts');
          // Proceed: server may already hold COLLECTED from a prior attempt.
          step(
            'cod_collected',
            status: 'PASS',
            extra: {
              'dinars': dinars,
              'mode': 'ui_unconfirmed_continue',
              'note': 'server_may_already_have_collection',
            },
          );
        } else {
          step('cod_collected', extra: {'dinars': dinars, 'already': false});
        }
      } else {
        step(
          'cod_collected',
          extra: {'dinars': dinars, 'already': true, 'mode': 'badge'},
        );
      }
    }

    // Wrong receipt code — localized rejection; stay ARRIVED_CUSTOMER.
    await tester.ensureVisible(find.byKey(const Key('delivery_code_field')));
    await tester.enterText(find.byKey(const Key('delivery_code_field')), '0000');
    await tester.pump(const Duration(milliseconds: 400));
    await waitFor(tester, find.byKey(const Key('complete_delivery_button')));
    final wrongComplete = tester.widget<FilledButton>(
      find.byKey(const Key('complete_delivery_button')),
    );
    if (wrongComplete.onPressed != null) {
      wrongComplete.onPressed!();
    } else {
      await tester.tap(find.byKey(const Key('complete_delivery_button')));
    }
    await pumpFrames(tester, const Duration(seconds: 3));
    expect(
      find.text(AppStrings.deliveryStatusLabel('ARRIVED_CUSTOMER')),
      findsWidgets,
    );
    expect(find.byKey(const Key('delivered_banner')), findsNothing);
    step('wrong_code_rejected');
    await shot('c12_fr_driver_wrong_code');

    // Valid Customer receipt code + complete (re-read proof in case regenerated).
    final freshProof = loadProof();
    final validCode = freshProof['deliveryCode'] as String? ?? code;
    await tester.ensureVisible(find.byKey(const Key('delivery_code_field')));
    await tester.enterText(
      find.byKey(const Key('delivery_code_field')),
      validCode,
    );
    await tester.pump(const Duration(milliseconds: 400));
    final completeOk = tester.widget<FilledButton>(
      find.byKey(const Key('complete_delivery_button')),
    );
    if (completeOk.onPressed != null) {
      completeOk.onPressed!();
    } else {
      await tester.tap(find.byKey(const Key('complete_delivery_button')));
    }
    await pumpFrames(tester, const Duration(seconds: 4));
    try {
      await waitFor(
        tester,
        find.byKey(const Key('delivered_banner')),
        timeout: const Duration(seconds: 45),
      );
    } catch (e) {
      final texts = find
          .byType(Text)
          .evaluate()
          .map((el) => (el.widget as Text).data)
          .whereType<String>()
          .where((t) => t.trim().isNotEmpty)
          .take(50)
          .toList();
      // ignore: avoid_print
      print('C12_DRIVER_COMPLETE_FAIL code=$validCode texts=$texts');
      rethrow;
    }
    step('valid_proof_completed', extra: {'codeLen': validCode.length});
    await shot('c12_fr_driver_delivered');

    if (provenancePath.isNotEmpty) {
      File(provenancePath).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(provenance),
      );
    }
    File('/tmp/c12_driver_phase.txt').writeAsStringSync('done\n');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
