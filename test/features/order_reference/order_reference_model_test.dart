import 'package:flutter_test/flutter_test.dart';
import 'package:speedygo_driver_app/features/availability/data/offer_models.dart';
import 'package:speedygo_driver_app/features/history/data/history_models.dart';

void main() {
  test('offer displays the short reference, falls back for older backends', () {
    final base = {
      'assignmentId': 'a',
      'deliveryId': 'd',
      'orderPublicReference': 'sgo_01a286c762487789b8b90fcd2b1a7f38',
      'status': 'OFFERED',
      'offeredAt': '2026-12-18T01:00:00.000Z',
      'expiresAt': '2026-12-18T01:01:00.000Z',
      'driverRemunerationMinor': '15000',
      'pickupDistanceMeters': 120,
    };
    expect(
      AssignmentOffer.fromJson({...base, 'orderReference': 'SG-000085'})
          .displayReference,
      'SG-000085',
    );
    expect(
      AssignmentOffer.fromJson(base).displayReference,
      'sgo_01a286c762487789b8b90fcd2b1a7f38',
    );
  });

  test('history item displays the short reference', () {
    final item = HistoryItem.fromJson({
      'deliveryId': 'd',
      'orderPublicReference': 'sgo_x',
      'orderReference': 'SG-000085',
      'deliveryStatus': 'DELIVERED',
      'deliveredAt': '2026-12-18T01:00:00.000Z',
      'merchantName': 'Houda',
      'branchName': 'Centre',
    });
    expect(item.displayReference, 'SG-000085');
  });
}
