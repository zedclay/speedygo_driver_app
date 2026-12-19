import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/errors/app_exception.dart';
import 'package:speedygo_driver_app/core/storage/session_store.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/availability/application/availability_providers.dart';
import 'package:speedygo_driver_app/features/availability/data/availability_api.dart';
import 'package:speedygo_driver_app/features/availability/data/device_location.dart';
import 'package:speedygo_driver_app/features/delivery/application/current_delivery_controller.dart';
import 'package:speedygo_driver_app/features/delivery/data/delivery_api.dart';
import 'package:speedygo_driver_app/features/delivery/data/delivery_models.dart';

DriverCurrentDelivery _delivery({
  String status = 'AT_PICKUP',
  List<String> actions = const ['confirm-pickup'],
  String? expectedCod,
  bool proofRequired = true,
  int version = 1,
}) {
  return DriverCurrentDelivery(
    assignmentId: 'asg-1',
    assignmentVersion: version,
    deliveryId: 'del-1',
    orderId: 'ord-1',
    deliveryStatus: status,
    orderStatus: 'ACTIVE',
    fulfillmentStatus: 'READY',
    assignmentStatus: 'ACCEPTED',
    allowedActions: actions,
    pickedUpAt: status == 'PICKED_UP' ||
            status == 'IN_TRANSIT' ||
            status == 'ARRIVED_CUSTOMER' ||
            status == 'DELIVERED'
        ? '2026-10-04T12:00:00.000Z'
        : null,
    arrivedCustomerAt:
        status == 'ARRIVED_CUSTOMER' || status == 'DELIVERED'
            ? '2026-10-04T12:30:00.000Z'
            : null,
    deliveredAt: status == 'DELIVERED' ? '2026-10-04T12:45:00.000Z' : null,
    expectedCodAmountMinor: expectedCod,
    deliveryProofRequired: proofRequired,
  );
}

void main() {
  late FakeDeliveryClient fake;
  late FakeAvailabilityClient availability;
  late FakeDeviceLocationSource location;
  late ProviderContainer container;

  setUp(() {
    fake = FakeDeliveryClient();
    availability = FakeAvailabilityClient();
    location = FakeDeviceLocationSource(
      position: const DevicePosition(latitude: 36.75, longitude: 3.06),
    );
    container = ProviderContainer(
      overrides: [
        deliveryClientProvider.overrideWithValue(fake),
        availabilityClientProvider.overrideWithValue(availability),
        deviceLocationSourceProvider.overrideWithValue(location),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
    );
  });

  tearDown(() => container.dispose());

  CurrentDeliveryController ctl() =>
      container.read(currentDeliveryControllerProvider.notifier);
  CurrentDeliveryState st() =>
      container.read(currentDeliveryControllerProvider);

  test('invalid pickup code keeps value for retry', () async {
    fake.current = _delivery();
    fake.confirmHandler = (_) async {
      throw const ApiException(
        'bad',
        code: 'PICKUP_HANDOFF_CODE_INVALID',
        statusCode: 409,
      );
    };
    await ctl().load();
    ctl().updatePickupCode('1111');
    await ctl().confirmPickupStage();
    expect(st().pickupCode, '1111');
    expect(st().errorCode, 'PICKUP_HANDOFF_CODE_INVALID');
    expect(st().delivery?.deliveryStatus, 'AT_PICKUP');

    fake.confirmHandler = (_) async {
      return _delivery(
        status: 'PICKED_UP',
        actions: const ['start-delivery'],
      );
    };
    fake.actionHandler = (path) async {
      expect(path.contains('start-delivery'), isTrue);
      return _delivery(
        status: 'IN_TRANSIT',
        actions: const ['arrive-customer'],
      );
    };
    await ctl().confirmPickupStage();
    expect(st().delivery?.deliveryStatus, 'IN_TRANSIT');
    expect(fake.confirmCount, 2);
  });

  test('before arrival, no code: confirms arrival only and asks for the code',
      () async {
    fake.current = _delivery(
      status: 'TO_PICKUP',
      actions: const ['arrive-pickup'],
    );
    final paths = <String>[];
    fake.actionHandler = (path) async {
      paths.add(path);
      return _delivery();
    };
    await ctl().load();
    expect(st().canRunConfirmPickupStage, isTrue);
    await ctl().confirmPickupStage();
    expect(paths.single.contains('arrive-pickup'), isTrue);
    expect(fake.confirmCount, 0);
    expect(st().delivery?.deliveryStatus, 'AT_PICKUP');
    expect(st().successMessage, AppStrings.pickupArrivedAskCode);
    expect(st().errorMessage, isNull);
    expect(st().canRunConfirmPickupStage, isFalse);

    ctl().updatePickupCode('4242');
    expect(st().canRunConfirmPickupStage, isTrue);
  });

  test('before arrival with a code typed: keeps the one-tap flow', () async {
    fake.current = _delivery(
      status: 'TO_PICKUP',
      actions: const ['arrive-pickup'],
    );
    fake.actionHandler = (path) async {
      if (path.contains('arrive-pickup')) return _delivery();
      return _delivery(status: 'IN_TRANSIT', actions: const ['arrive-customer']);
    };
    fake.confirmHandler = (_) async =>
        _delivery(status: 'PICKED_UP', actions: const ['start-delivery']);
    await ctl().load();
    ctl().updatePickupCode('4242');
    await ctl().confirmPickupStage();
    expect(fake.confirmCount, 1);
    expect(st().delivery?.deliveryStatus, 'IN_TRANSIT');
  });

  test('at pickup, no code: confirm stays disabled', () async {
    fake.current = _delivery();
    await ctl().load();
    expect(st().canRunConfirmPickupStage, isFalse);
    await ctl().confirmPickupStage();
    expect(fake.confirmCount, 0);
  });

  test('pickup succeeds but start-delivery failure keeps PICKED_UP', () async {
    fake.current = _delivery();
    fake.confirmHandler = (_) async {
      return _delivery(
        status: 'PICKED_UP',
        actions: const ['start-delivery'],
      );
    };
    fake.actionHandler = (_) async {
      throw const ApiException(
        'fail',
        code: 'DRIVER_DELIVERY_INVALID_STATE',
        statusCode: 409,
      );
    };
    await ctl().load();
    ctl().updatePickupCode('4242');
    await ctl().confirmPickupStage();
    expect(st().delivery?.deliveryStatus, 'PICKED_UP');
    expect(st().errorMessage, AppStrings.pickupConfirmedTravelFailed);
    expect(st().successMessage, AppStrings.pickedUpSuccess);
  });

  test('COD success then complete failure preserves collection', () async {
    fake.current = _delivery(
      status: 'IN_TRANSIT',
      actions: const ['arrive-customer'],
      expectedCod: '1500.00',
    );
    var collectCalls = 0;
    fake.actionHandler = (path) async {
      if (path.contains('arrive-customer')) {
        return _delivery(
          status: 'ARRIVED_CUSTOMER',
          actions: const ['complete-delivery'],
          expectedCod: '1500.00',
        );
      }
      throw StateError(path);
    };
    fake.collectCodHandler = (_) async {
      collectCalls += 1;
    };
    fake.completeDeliveryHandler = (_) async {
      throw const ApiException(
        'bad proof',
        code: 'DELIVERY_PROOF_CODE_INVALID',
        statusCode: 409,
      );
    };

    await ctl().load();
    ctl().updateDeliveryCode('9999');
    await ctl().completeCustomerStage();
    expect(collectCalls, 1);
    expect(st().codCollected, isTrue);
    expect(st().delivery?.isDelivered, isFalse);
    expect(st().errorCode, 'DELIVERY_PROOF_CODE_INVALID');

    // Retry complete without re-collecting.
    fake.completeDeliveryHandler = (_) async {
      return _delivery(
        status: 'DELIVERED',
        actions: const [],
        expectedCod: '1500.00',
      );
    };
    ctl().updateDeliveryCode('1234');
    await ctl().completeCustomerStage();
    expect(collectCalls, 1);
    expect(st().delivery?.isDelivered, isTrue);
  });

  test('reopening Stage C after COD keeps collected and finishes', () async {
    fake.current = _delivery(
      status: 'ARRIVED_CUSTOMER',
      actions: const ['complete-delivery'],
      expectedCod: '2000.00',
    );
    var collectCalls = 0;
    fake.collectCodHandler = (_) async {
      collectCalls += 1;
    };
    // First attempt: COD ok, proof invalid.
    fake.completeDeliveryHandler = (_) async {
      throw const ApiException(
        'bad',
        code: 'DELIVERY_PROOF_CODE_INVALID',
        statusCode: 409,
      );
    };
    await ctl().load();
    ctl().updateDeliveryCode('0000');
    await ctl().completeCustomerStage();
    expect(collectCalls, 1);
    expect(st().codCollected, isTrue);

    fake.completeDeliveryHandler = (_) async {
      return _delivery(status: 'DELIVERED', actions: const []);
    };
    ctl().updateDeliveryCode('5555');
    await ctl().completeCustomerStage();
    expect(collectCalls, 1);
    expect(st().delivery?.isDelivered, isTrue);
  });

  test('non-COD path completes without collect', () async {
    fake.current = _delivery(
      status: 'IN_TRANSIT',
      actions: const ['arrive-customer'],
    );
    fake.actionHandler = (_) async {
      return _delivery(
        status: 'ARRIVED_CUSTOMER',
        actions: const ['complete-delivery'],
      );
    };
    fake.completeDeliveryHandler = (_) async {
      return _delivery(status: 'DELIVERED', actions: const []);
    };
    await ctl().load();
    ctl().updateDeliveryCode('7777');
    await ctl().completeCustomerStage();
    expect(fake.collectCodCount, 0);
    expect(st().delivery?.isDelivered, isTrue);
  });

  test('double tap on confirmPickupStage is ignored while busy', () async {
    fake.current = _delivery();
    var confirms = 0;
    fake.confirmHandler = (_) async {
      confirms += 1;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      return _delivery(
        status: 'PICKED_UP',
        actions: const ['start-delivery'],
      );
    };
    fake.actionHandler = (_) async {
      return _delivery(
        status: 'IN_TRANSIT',
        actions: const ['arrive-customer'],
      );
    };
    await ctl().load();
    ctl().updatePickupCode('1212');
    final first = ctl().confirmPickupStage();
    final second = ctl().confirmPickupStage();
    await Future.wait([first, second]);
    expect(confirms, 1);
  });

  test('G: proximity failure during Stage B keeps AT_PICKUP path', () async {
    fake.current = _delivery(
      status: 'TO_PICKUP',
      actions: const ['arrive-pickup'],
    );
    fake.actionHandler = (_) async {
      throw const ApiException(
        'too far',
        code: 'DRIVER_DELIVERY_NOT_NEAR_PICKUP',
        statusCode: 409,
      );
    };
    await ctl().load();
    ctl().updatePickupCode('3333');
    await ctl().confirmPickupStage();
    expect(fake.confirmCount, 0);
    expect(st().delivery?.deliveryStatus, 'TO_PICKUP');
    expect(st().errorCode, 'DRIVER_DELIVERY_NOT_NEAR_PICKUP');
    expect(st().pickupCode, '3333');
  });

  test('G: location publish 429 aborts Stage B without consuming proof', () async {
    fake.current = _delivery(
      status: 'TO_PICKUP',
      actions: const ['arrive-pickup'],
    );
    availability.publishHandler = (_) async {
      throw const ApiException(
        'rate limited',
        code: 'DRIVER_LOCATION_RATE_LIMITED',
        statusCode: 429,
      );
    };
    await ctl().load();
    ctl().updatePickupCode('4444');
    await ctl().confirmPickupStage();
    expect(fake.confirmCount, 0);
    expect(st().errorCode, 'DRIVER_LOCATION_RATE_LIMITED');
    expect(st().pickupCode, '4444');
    expect(st().submitting, isFalse);
  });

  test(
    'G: stale last-known only blocks Stage B — no publish, no confirm',
    () async {
      final clock = DateTime.utc(2026, 12, 16, 12, 0, 0);
      fake.current = _delivery(
        status: 'TO_PICKUP',
        actions: const ['arrive-pickup', 'confirm-pickup'],
      );
      // Fresh GPS unavailable; only a last-known older than freshness window.
      location
        ..currentTimesOut = true
        ..now = () {
          return clock;
        }
        ..lastKnown = DevicePosition(
          latitude: 36.75,
          longitude: 3.06,
          accuracyMeters: 20,
          measuredAt: clock.subtract(
            GeolocatorLocationSource.maxLastKnownAge +
                const Duration(seconds: 1),
          ),
          fromLastKnown: true,
        );
      var arriveCalls = 0;
      fake.actionHandler = (_) async {
        arriveCalls += 1;
        throw StateError('arrive must not run without a fresh location');
      };
      await ctl().load();
      ctl().updatePickupCode('7777');
      await ctl().confirmPickupStage();
      expect(availability.publishCount, 0);
      expect(fake.confirmCount, 0);
      expect(arriveCalls, 0);
      expect(st().errorCode, 'timeout');
      expect(st().pickupCode, '7777');
      expect(st().submitting, isFalse);
      expect(st().delivery?.deliveryStatus, 'TO_PICKUP');
    },
  );

  test(
    'G: fresh last-known within window is reused for Stage B publish',
    () async {
      fake.current = _delivery(
        status: 'TO_PICKUP',
        actions: const ['arrive-pickup'],
      );
      // Wall-clock relative: delivery publisher also checks age vs DateTime.now.
      final measuredAt = DateTime.now().toUtc().subtract(
        const Duration(seconds: 20),
      );
      location
        ..currentTimesOut = true
        ..lastKnown = DevicePosition(
          latitude: 36.75,
          longitude: 3.06,
          accuracyMeters: 12,
          measuredAt: measuredAt,
          fromLastKnown: true,
        );
      fake.actionHandler = (_) async {
        // Arrive only — assert publish happened; do not consume pickup proof.
        fake.current = _delivery(status: 'AT_PICKUP', actions: const []);
        return fake.current!;
      };
      await ctl().load();
      ctl().updatePickupCode('8888');
      await ctl().confirmPickupStage();
      expect(availability.publishCount, 1);
      expect(availability.lastLocation?.latitude, 36.75);
      expect(st().delivery?.deliveryStatus, 'AT_PICKUP');
      expect(fake.confirmCount, 0);
      expect(st().submitting, isFalse);
    },
  );

  test(
    'G: Stage B publisher refuses stale last-known if source returns it',
    () async {
      fake.current = _delivery(
        status: 'TO_PICKUP',
        actions: const ['arrive-pickup'],
      );
      // Misbehaving source returns a stale last-known as current — delivery
      // path must still refuse before Nest receive-time would renew LIVE.
      location.position = DevicePosition(
        latitude: 36.75,
        longitude: 3.06,
        accuracyMeters: 25,
        measuredAt: DateTime.now().toUtc().subtract(
          GeolocatorLocationSource.maxLastKnownAge +
              const Duration(seconds: 30),
        ),
        fromLastKnown: true,
      );
      var arriveCalls = 0;
      fake.actionHandler = (_) async {
        arriveCalls += 1;
        return _delivery(status: 'AT_PICKUP', actions: const ['confirm-pickup']);
      };
      await ctl().load();
      ctl().updatePickupCode('9999');
      await ctl().confirmPickupStage();
      expect(availability.publishCount, 0);
      expect(arriveCalls, 0);
      expect(fake.confirmCount, 0);
      expect(st().errorCode, 'timeout');
      expect(st().pickupCode, '9999');
      expect(st().delivery?.deliveryStatus, 'TO_PICKUP');
    },
  );

  test('L: reassignment conflict during Stage B refreshes and clears code',
      () async {
    fake.current = _delivery();
    await ctl().load();
    ctl().updatePickupCode('5555');
    fake.confirmHandler = (_) async {
      fake.current = null;
      throw const ApiException(
        'conflict',
        code: 'PICKUP_HANDOFF_ASSIGNMENT_CONFLICT',
        statusCode: 409,
      );
    };
    await ctl().confirmPickupStage();
    expect(st().errorCode, 'PICKUP_HANDOFF_ASSIGNMENT_CONFLICT');
    expect(st().pickupCode, '');
    expect(st().loadStatus, DeliveryLoadStatus.empty);
    expect(st().delivery, isNull);
  });

  test('H: lost response after confirm reconciles to PICKED_UP', () async {
    fake.current = _delivery();
    fake.confirmHandler = (_) async {
      fake.current = _delivery(
        status: 'PICKED_UP',
        actions: const ['start-delivery'],
      );
      throw const NetworkException('lost', code: 'NETWORK');
    };
    await ctl().load();
    ctl().updatePickupCode('6666');
    await ctl().confirmPickupStage();
    // Stage B catches AppException; NetworkException may surface via confirm.
    // Either way, a subsequent load must show authoritative PICKED_UP.
    await ctl().load();
    expect(st().delivery?.deliveryStatus, 'PICKED_UP');
    expect(fake.confirmCount, 1);
  });

  test('K: recreate controller after COD — no duplicate collect', () async {
    fake.current = _delivery(
      status: 'ARRIVED_CUSTOMER',
      actions: const ['complete-delivery'],
      expectedCod: '900.00',
    );
    var collects = 0;
    fake.collectCodHandler = (_) async {
      collects += 1;
    };
    fake.completeDeliveryHandler = (_) async {
      throw const ApiException(
        'bad',
        code: 'DELIVERY_PROOF_CODE_INVALID',
        statusCode: 409,
      );
    };
    await ctl().load();
    ctl().updateDeliveryCode('0001');
    await ctl().completeCustomerStage();
    expect(collects, 1);
    expect(st().codCollected, isTrue);

    // Recreate provider (app resume) while fake still at ARRIVED_CUSTOMER.
    container.dispose();
    container = ProviderContainer(
      overrides: [
        deliveryClientProvider.overrideWithValue(fake),
        availabilityClientProvider.overrideWithValue(availability),
        deviceLocationSourceProvider.overrideWithValue(location),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
    );
    await ctl().load();
    // Local flag reset on fresh controller — server idempotent same-amount collect.
    expect(st().codCollected, isFalse);
    fake.completeDeliveryHandler = (_) async {
      return _delivery(status: 'DELIVERED', actions: const []);
    };
    ctl().updateDeliveryCode('1234');
    await ctl().completeCustomerStage();
    expect(collects, 2); // one replay attempt; server must be idempotent
    expect(st().delivery?.isDelivered, isTrue);
  });
}
