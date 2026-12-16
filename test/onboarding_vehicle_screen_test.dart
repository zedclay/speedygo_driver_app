import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/errors/app_exception.dart';
import 'package:speedygo_driver_app/core/locale/locale_controller.dart';
import 'package:speedygo_driver_app/core/locale/locale_store.dart';
import 'package:speedygo_driver_app/core/storage/session_store.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/auth/application/session_controller.dart';
import 'package:speedygo_driver_app/features/auth/data/models.dart';
import 'package:speedygo_driver_app/features/availability/data/driver_me_models.dart';
import 'package:speedygo_driver_app/features/onboarding/application/onboarding_controller.dart';
import 'package:speedygo_driver_app/features/onboarding/presentation/onboarding_vehicle_screen.dart';
import 'package:speedygo_driver_app/features/profile/data/driver_profile_api.dart';

DriverMe _me({DriverVehicleInfo? vehicle}) {
  return DriverMe(
    driverProfileExists: true,
    profileComplete: true,
    identityDocumentComplete: true,
    drivingLicenseComplete: true,
    vehicleComplete: vehicle != null,
    verificationSubmitted: false,
    verificationApproved: false,
    operationalReady: false,
    matchingEligible: false,
    availability: null,
    profileFullName: 'Amine',
    verificationStatus: 'UNVERIFIED',
    vehicles: vehicle == null ? const [] : [vehicle],
  );
}

class _SignedIn extends SessionController {
  @override
  SessionState build() => SessionState(
    status: SessionStatus.signedIn,
    me: const AuthMe(
      accountId: 'acc-1',
      status: 'ACTIVE',
      hasDriverProfile: true,
    ),
  );
}

class _TrackingProfileClient extends FakeDriverProfileClient {
  _TrackingProfileClient({required super.me});

  int createCount = 0;
  Map<String, dynamic>? lastPayload;
  bool failCreate = false;

  @override
  Future<void> createVehicle({
    required String type,
    required String plateNumber,
    required String model,
    String? color,
  }) async {
    if (failCreate) {
      throw const NetworkException('save failed', code: 'NETWORK');
    }
    createCount += 1;
    lastPayload = {
      'type': type,
      'plateNumber': plateNumber,
      'model': model,
      'color': color,
    };
    await super.createVehicle(
      type: type,
      plateNumber: plateNumber,
      model: model,
      color: color,
    );
  }
}

Future<void> _pumpVehicle(
  WidgetTester tester, {
  required DriverProfileClient profile,
}) async {
  AppStrings.bind('fr');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        driverProfileClientProvider.overrideWithValue(profile),
        sessionControllerProvider.overrideWith(_SignedIn.new),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        localeStoreProvider.overrideWithValue(MemoryLocaleStore(locale: 'fr')),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const OnboardingVehicleScreen(popOnSave: true),
      ),
    ),
  );
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('vehicle form preserves leading zeros and saves payload', (
    tester,
  ) async {
    final api = _TrackingProfileClient(me: _me());
    await _pumpVehicle(tester, profile: api);

    expect(find.text(AppStrings.uploadDone), findsNothing);
    expect(find.byKey(const Key('vehicle_type_CAR')), findsOneWidget);
    expect(find.text(AppStrings.vehiclePlate), findsWidgets);

    await tester.tap(find.byKey(const Key('vehicle_type_CAR')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('vehicle_plate')), '01234');
    await tester.enterText(find.byKey(const Key('vehicle_model')), 'Clio');
    await tester.enterText(find.byKey(const Key('vehicle_color')), 'Blanc');
    await tester.ensureVisible(find.byKey(const Key('vehicle_save_button')));
    await tester.tap(find.byKey(const Key('vehicle_save_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(api.createCount, 1);
    expect(api.lastPayload?['plateNumber'], '01234');
    expect(api.lastPayload?['type'], 'CAR');
    expect(api.lastPayload?['model'], 'Clio');
  });

  testWidgets('failed save keeps entered values', (tester) async {
    final api = _TrackingProfileClient(me: _me())..failCreate = true;
    await _pumpVehicle(tester, profile: api);
    await tester.enterText(find.byKey(const Key('vehicle_plate')), 'ABC-99');
    await tester.enterText(find.byKey(const Key('vehicle_model')), '208');
    await tester.ensureVisible(find.byKey(const Key('vehicle_save_button')));
    await tester.tap(find.byKey(const Key('vehicle_save_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('ABC-99'), findsOneWidget);
    expect(find.text('208'), findsOneWidget);
    expect(api.createCount, 0);
  });

  testWidgets('reopen shows persisted vehicle values', (tester) async {
    final api = FakeDriverProfileClient(
      me: _me(
        vehicle: const DriverVehicleInfo(
          id: 'veh-9',
          type: 'SCOOTER',
          plateNumber: '007',
          model: 'Xiaomi',
          color: 'Noir',
          status: 'ACTIVE',
        ),
      ),
    );
    await _pumpVehicle(tester, profile: api);
    expect(find.text('007'), findsOneWidget);
    expect(find.text('Xiaomi'), findsOneWidget);
    expect(find.text('Noir'), findsOneWidget);
  });
}
