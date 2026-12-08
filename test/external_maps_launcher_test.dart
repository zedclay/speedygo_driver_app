import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_driver_app/features/delivery/application/external_maps_launcher.dart';
import 'package:speedygo_driver_app/features/delivery/data/delivery_models.dart';

void main() {
  const launcher = ExternalMapsLauncher();

  test('googleMapsDirectionsUri encodes destination query', () {
    final uri = launcher.googleMapsDirectionsUri(
      latitude: 35.1939,
      longitude: -0.6417,
    );
    expect(uri.scheme, 'https');
    expect(uri.host, 'www.google.com');
    expect(uri.path, '/maps/dir/');
    expect(uri.queryParameters['api'], '1');
    expect(uri.queryParameters['destination'], '35.1939,-0.6417');
  });

  test('googleNavigationUri uses navigation scheme', () {
    final uri = launcher.googleNavigationUri(
      latitude: 35.2,
      longitude: -0.65,
    );
    expect(uri.scheme, 'google.navigation');
    // Dart parses `google.navigation:q=lat,lng` with q=… as path (not query).
    expect(uri.toString(), 'google.navigation:q=35.2,-0.65');
  });

  test('routeDestination is pickup before picked up, dropoff after', () {
    final before = DriverCurrentDelivery(
      assignmentId: 'a',
      assignmentVersion: 1,
      deliveryId: 'd',
      orderId: 'o',
      deliveryStatus: 'TO_PICKUP',
      orderStatus: 'ACTIVE',
      fulfillmentStatus: 'READY',
      assignmentStatus: 'ACCEPTED',
      allowedActions: const ['arrive-pickup'],
      pickedUpAt: null,
      arrivedCustomerAt: null,
      deliveredAt: null,
      pickupLatitude: 35.19,
      pickupLongitude: -0.64,
      dropoffLatitude: 35.20,
      dropoffLongitude: -0.65,
    );
    expect(before.routeDestination?.latitude, 35.19);
    expect(before.routeDestination?.longitude, -0.64);

    final after = DriverCurrentDelivery(
      assignmentId: 'a',
      assignmentVersion: 1,
      deliveryId: 'd',
      orderId: 'o',
      deliveryStatus: 'IN_TRANSIT',
      orderStatus: 'ACTIVE',
      fulfillmentStatus: 'READY',
      assignmentStatus: 'ACCEPTED',
      allowedActions: const ['arrive-customer'],
      pickedUpAt: '2026-12-07T12:00:00.000Z',
      arrivedCustomerAt: null,
      deliveredAt: null,
      pickupLatitude: 35.19,
      pickupLongitude: -0.64,
      dropoffLatitude: 35.20,
      dropoffLongitude: -0.65,
    );
    expect(after.isPickedUp, isTrue);
    expect(after.routeDestination?.latitude, 35.20);
    expect(after.routeDestination?.longitude, -0.65);
  });

  test('routeDestination null when coordinates missing', () {
    final d = DriverCurrentDelivery(
      assignmentId: 'a',
      assignmentVersion: 1,
      deliveryId: 'd',
      orderId: 'o',
      deliveryStatus: 'TO_PICKUP',
      orderStatus: 'ACTIVE',
      fulfillmentStatus: 'READY',
      assignmentStatus: 'ACCEPTED',
      allowedActions: const [],
      pickedUpAt: null,
      arrivedCustomerAt: null,
      deliveredAt: null,
    );
    expect(d.routeDestination, isNull);
  });
}
