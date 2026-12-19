import 'package:speedygo_driver_app/features/availability/data/offer_models.dart'
    show optOrderReference;

class DeliveryActions {
  DeliveryActions._();

  static const startToPickup = 'start-to-pickup';
  static const arrivePickup = 'arrive-pickup';
  static const confirmPickup = 'confirm-pickup';
  static const startDelivery = 'start-delivery';
  static const arriveCustomer = 'arrive-customer';
  static const completeDelivery = 'complete-delivery';

  static const locationGated = <String>{arrivePickup, arriveCustomer};

  static const ordered = <String>[
    startToPickup,
    arrivePickup,
    confirmPickup,
    startDelivery,
    arriveCustomer,
    completeDelivery,
  ];
}

class DriverCurrentDelivery {
  const DriverCurrentDelivery({
    required this.assignmentId,
    required this.assignmentVersion,
    required this.deliveryId,
    required this.orderId,
    this.orderReference,
    required this.deliveryStatus,
    required this.orderStatus,
    required this.fulfillmentStatus,
    required this.assignmentStatus,
    required this.allowedActions,
    required this.pickedUpAt,
    required this.arrivedCustomerAt,
    required this.deliveredAt,
    this.expectedCodAmountMinor,
    this.dropoffAddressText,
    this.dropoffBuilding,
    this.dropoffFloor,
    this.dropoffEntrance,
    this.dropoffLandmark,
    this.dropoffInstructions,
    this.pickupLatitude,
    this.pickupLongitude,
    this.dropoffLatitude,
    this.dropoffLongitude,
    /// CU036: when true, Driver must supply deliveryCode to complete delivery.
    this.deliveryProofRequired = false,
  });

  final String assignmentId;
  final int assignmentVersion;
  final String deliveryId;
  final String orderId;

  /// Short `SG-000123` reference; null when an older backend omits it.
  final String? orderReference;

  /// Reference shown to people. Actions stay keyed by ids.
  String get displayReference => orderReference ?? orderId;
  final String deliveryStatus;
  final String orderStatus;
  final String fulfillmentStatus;
  final String assignmentStatus;
  final List<String> allowedActions;
  final String? pickedUpAt;
  final String? arrivedCustomerAt;
  final String? deliveredAt;

  /// Authoritative COD due amount as integer minor units (decimal string).
  /// Null when payment is not COD or the field is omitted.
  final String? expectedCodAmountMinor;
  final String? dropoffAddressText;
  final String? dropoffBuilding;
  final String? dropoffFloor;
  final String? dropoffEntrance;
  final String? dropoffLandmark;
  final String? dropoffInstructions;
  final double? pickupLatitude;
  final double? pickupLongitude;
  final double? dropoffLatitude;
  final double? dropoffLongitude;

  /// CU036: server signals a pending delivery proof is required.
  /// True → Driver must enter the 4-digit code from the Customer before completing.
  final bool deliveryProofRequired;

  /// Destination for in-app route: pickup until picked up, then dropoff.
  ({double latitude, double longitude})? get routeDestination {
    if (isPickedUp) {
      final lat = dropoffLatitude;
      final lng = dropoffLongitude;
      if (lat == null || lng == null) return null;
      return (latitude: lat, longitude: lng);
    }
    final lat = pickupLatitude;
    final lng = pickupLongitude;
    if (lat == null || lng == null) return null;
    return (latitude: lat, longitude: lng);
  }

  List<({String label, String value})> visibleDropoffDetails({
    required String buildingLabel,
    required String floorLabel,
    required String entranceLabel,
    required String landmarkLabel,
  }) {
    return [
      if (_hasText(dropoffBuilding))
        (label: buildingLabel, value: dropoffBuilding!.trim()),
      if (_hasText(dropoffFloor))
        (label: floorLabel, value: dropoffFloor!.trim()),
      if (_hasText(dropoffEntrance))
        (label: entranceLabel, value: dropoffEntrance!.trim()),
      if (_hasText(dropoffLandmark))
        (label: landmarkLabel, value: dropoffLandmark!.trim()),
    ];
  }

  static bool _hasText(String? value) =>
      value != null && value.trim().isNotEmpty;

  bool get canStartToPickup =>
      allowedActions.contains(DeliveryActions.startToPickup);
  bool get canArrivePickup =>
      allowedActions.contains(DeliveryActions.arrivePickup);
  bool get canConfirmPickup =>
      allowedActions.contains(DeliveryActions.confirmPickup);

  /// Still travelling to the merchant: the pickup code exists only once the
  /// delivery is AT_PICKUP, so arrival is confirmed before the code.
  bool get needsPickupArrival => canStartToPickup || canArrivePickup;
  bool get canStartDelivery =>
      allowedActions.contains(DeliveryActions.startDelivery);
  bool get canArriveCustomer =>
      allowedActions.contains(DeliveryActions.arriveCustomer);
  bool get canCompleteDelivery =>
      allowedActions.contains(DeliveryActions.completeDelivery);

  /// COD is offered at customer arrival; the server validates payment method.
  bool get canCollectCod => deliveryStatus == 'ARRIVED_CUSTOMER';

  bool get isAtPickup => deliveryStatus == 'AT_PICKUP';

  bool get isArrivedCustomer => deliveryStatus == 'ARRIVED_CUSTOMER';

  bool get isDelivered => deliveryStatus == 'DELIVERED';

  bool get isPickedUp =>
      deliveryStatus == 'PICKED_UP' ||
      deliveryStatus == 'IN_TRANSIT' ||
      deliveryStatus == 'ARRIVED_CUSTOMER' ||
      deliveryStatus == 'DELIVERED';

  /// First server-allowed action in workflow order, if any.
  String? get primaryAction {
    for (final action in DeliveryActions.ordered) {
      if (allowedActions.contains(action)) return action;
    }
    return null;
  }

  /// Simplified UX stage (not a server enum).
  /// Offer accept+depart is handled on the home offer card.
  DriverDeliveryStage? get simplifiedStage {
    if (isDelivered) return null;
    if (!isPickedUp) return DriverDeliveryStage.confirmPickup;
    return DriverDeliveryStage.completeCustomer;
  }

  bool get needsCod =>
      expectedCodAmountMinor != null && expectedCodAmountMinor!.isNotEmpty;

  factory DriverCurrentDelivery.fromJson(Map<String, dynamic> json) {
    final actions = json['allowedActions'];
    return DriverCurrentDelivery(
      assignmentId: json['assignmentId']?.toString() ?? '',
      assignmentVersion: json['assignmentVersion'] is int
          ? json['assignmentVersion'] as int
          : int.tryParse('${json['assignmentVersion']}') ?? 1,
      deliveryId: json['deliveryId']?.toString() ?? '',
      orderId: json['orderId']?.toString() ?? '',
      orderReference: optOrderReference(json),
      deliveryStatus: json['deliveryStatus']?.toString() ?? '',
      orderStatus: json['orderStatus']?.toString() ?? '',
      fulfillmentStatus: json['fulfillmentStatus']?.toString() ?? '',
      assignmentStatus: json['assignmentStatus']?.toString() ?? '',
      allowedActions: actions is List
          ? actions.map((e) => e.toString()).toList(growable: false)
          : const <String>[],
      pickedUpAt: json['pickedUpAt']?.toString(),
      arrivedCustomerAt: json['arrivedCustomerAt']?.toString(),
      deliveredAt: json['deliveredAt']?.toString(),
      expectedCodAmountMinor: json['expectedCodAmountMinor']?.toString(),
      dropoffAddressText: _optionalJsonText(json['dropoffAddressText']),
      dropoffBuilding: _optionalJsonText(json['dropoffBuilding']),
      dropoffFloor: _optionalJsonText(json['dropoffFloor']),
      dropoffEntrance: _optionalJsonText(json['dropoffEntrance']),
      dropoffLandmark: _optionalJsonText(json['dropoffLandmark']),
      dropoffInstructions: _optionalJsonText(json['dropoffInstructions']),
      pickupLatitude: _optionalJsonDouble(json['pickupLatitude']),
      pickupLongitude: _optionalJsonDouble(json['pickupLongitude']),
      dropoffLatitude: _optionalJsonDouble(json['dropoffLatitude']),
      dropoffLongitude: _optionalJsonDouble(json['dropoffLongitude']),
      deliveryProofRequired: json['deliveryProofRequired'] == true,
    );
  }
}

/// Client UX stages for the simplified driver journey.
enum DriverDeliveryStage {
  /// Enter merchant pickup code; orchestrate arrive → confirm → start-delivery.
  confirmPickup,

  /// Enter customer delivery code (+ COD when due); orchestrate arrive → collect → complete.
  completeCustomer,
}

double? _optionalJsonDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value);
  }
  return null;
}

String? _optionalJsonText(Object? value) {
  if (value == null) {
    return null;
  }
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

class ConfirmPickupRequest {
  const ConfirmPickupRequest({
    this.pickupCode,
    this.assignmentId,
    this.assignmentVersion,
  });

  final String? pickupCode;
  final String? assignmentId;
  final int? assignmentVersion;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (pickupCode != null && pickupCode!.isNotEmpty) {
      map['pickupCode'] = pickupCode;
    }
    if (assignmentId != null && assignmentId!.isNotEmpty) {
      map['assignmentId'] = assignmentId;
    }
    if (assignmentVersion != null) {
      map['assignmentVersion'] = assignmentVersion;
    }
    return map;
  }
}

/// CU036 — Optional body for complete-delivery.
/// Required when server indicates deliveryProofRequired == true.
class CompleteDeliveryRequest {
  const CompleteDeliveryRequest({
    this.deliveryCode,
    this.assignmentId,
    this.assignmentVersion,
  });

  final String? deliveryCode;
  final String? assignmentId;
  final int? assignmentVersion;

  bool get isEmpty =>
      (deliveryCode == null || deliveryCode!.isEmpty) &&
      assignmentId == null &&
      assignmentVersion == null;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (deliveryCode != null && deliveryCode!.isNotEmpty) {
      map['deliveryCode'] = deliveryCode;
    }
    if (assignmentId != null && assignmentId!.isNotEmpty) {
      map['assignmentId'] = assignmentId;
    }
    if (assignmentVersion != null) {
      map['assignmentVersion'] = assignmentVersion;
    }
    return map;
  }
}
