import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_driver_app/features/availability/data/device_location.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 16, 12, 0, 0);

  test('acceptLastKnownIfFresh rejects older than maxLastKnownAge', () {
    final stale = DevicePosition(
      latitude: 36.75,
      longitude: 3.06,
      measuredAt: clock.subtract(
        GeolocatorLocationSource.maxLastKnownAge + const Duration(seconds: 1),
      ),
      fromLastKnown: true,
    );
    expect(
      GeolocatorLocationSource.acceptLastKnownIfFresh(stale, now: clock),
      isNull,
    );
  });

  test('acceptLastKnownIfFresh keeps last-known inside the window', () {
    final fresh = DevicePosition(
      latitude: 36.75,
      longitude: 3.06,
      accuracyMeters: 8,
      measuredAt: clock.subtract(const Duration(seconds: 30)),
      fromLastKnown: true,
    );
    final accepted = GeolocatorLocationSource.acceptLastKnownIfFresh(
      fresh,
      now: clock,
    );
    expect(accepted, isNotNull);
    expect(accepted!.latitude, 36.75);
    expect(accepted.fromLastKnown, isTrue);
    expect(accepted.measuredAt, fresh.measuredAt);
  });

  test('acceptLastKnownIfFresh passes through non-last-known fixes', () {
    final live = DevicePosition(
      latitude: 35.0,
      longitude: 2.0,
      measuredAt: clock.subtract(const Duration(hours: 2)),
      fromLastKnown: false,
    );
    expect(
      GeolocatorLocationSource.acceptLastKnownIfFresh(live, now: clock),
      same(live),
    );
  });

  test('FakeDeviceLocationSource timeout + stale last-known → timeout',
      () async {
    final source = FakeDeviceLocationSource(
      currentTimesOut: true,
      now: () => clock,
      lastKnown: DevicePosition(
        latitude: 36.75,
        longitude: 3.06,
        measuredAt: clock.subtract(
          GeolocatorLocationSource.maxLastKnownAge +
              const Duration(seconds: 5),
        ),
        fromLastKnown: true,
      ),
    );
    expect(
      () => source.getCurrentPosition(),
      throwsA(
        isA<DeviceLocationException>().having(
          (e) => e.failure,
          'failure',
          DeviceLocationFailure.timeout,
        ),
      ),
    );
  });

  test('FakeDeviceLocationSource timeout + fresh last-known reuses fix',
      () async {
    final source = FakeDeviceLocationSource(
      currentTimesOut: true,
      now: () => clock,
      lastKnown: DevicePosition(
        latitude: 36.7,
        longitude: 3.1,
        measuredAt: clock.subtract(const Duration(seconds: 10)),
        fromLastKnown: true,
      ),
    );
    final fix = await source.getCurrentPosition();
    expect(fix.latitude, 36.7);
    expect(fix.fromLastKnown, isTrue);
    expect(fix.measuredAt, clock.subtract(const Duration(seconds: 10)));
  });
}
