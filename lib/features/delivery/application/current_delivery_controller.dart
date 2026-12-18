import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speedygo_driver_app/core/constants/app_constants.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/errors/app_exception.dart';
import 'package:speedygo_driver_app/core/money/dzd_amount.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/auth/application/session_controller.dart';
import 'package:speedygo_driver_app/features/availability/application/availability_providers.dart';
import 'package:speedygo_driver_app/features/availability/application/driver_location_gate.dart';
import 'package:speedygo_driver_app/features/availability/data/availability_api.dart';
import 'package:speedygo_driver_app/features/availability/data/device_location.dart';
import 'package:speedygo_driver_app/features/availability/data/offer_models.dart';
import 'package:speedygo_driver_app/features/delivery/data/delivery_api.dart';
import 'package:speedygo_driver_app/features/delivery/data/delivery_models.dart';

enum DeliveryLoadStatus { idle, loading, ready, empty, error }

class CurrentDeliveryState {
  const CurrentDeliveryState({
    this.loadStatus = DeliveryLoadStatus.idle,
    this.delivery,
    this.errorMessage,
    this.errorCode,
    this.pickupCode = '',
    this.deliveryCode = '',
    this.busyAction,
    this.successMessage,
    this.codAmountInput = '',
    this.codCollected = false,
    this.codBusy = false,
  });

  final DeliveryLoadStatus loadStatus;
  final DriverCurrentDelivery? delivery;
  final String? errorMessage;
  final String? errorCode;
  final String pickupCode;

  /// CU036: 4-digit delivery-proof code entered by Driver (from Customer).
  final String deliveryCode;

  final String? busyAction;
  final String? successMessage;
  final String codAmountInput;
  final bool codCollected;
  final bool codBusy;

  bool get submitting => busyAction != null;

  /// Parsed DZD entry → integer minor units for the existing collect-cod API.
  int? get codAmountMinor => parseDzdInputToMinor(codAmountInput);

  bool get hasInvalidCodAmount =>
      codAmountInput.isNotEmpty && codAmountMinor == null;

  bool get canSubmit {
    if (submitting) return false;
    final d = delivery;
    if (d == null) return false;
    // Stage B: arrival needs no code; pickup needs the 4-digit merchant code.
    if (d.simplifiedStage == DriverDeliveryStage.confirmPickup) {
      if (pickupCode.isEmpty && d.needsPickupArrival) return true;
      return pickupCode.length == 4 && RegExp(r'^\d{4}$').hasMatch(pickupCode);
    }
    if (!d.canConfirmPickup) return false;
    if (pickupCode.isEmpty) return true;
    return pickupCode.length == 4 && RegExp(r'^\d{4}$').hasMatch(pickupCode);
  }

  /// CU036 / Stage C: require customer delivery code (+ COD amount when due).
  bool get canCompleteDelivery {
    if (submitting) return false;
    final d = delivery;
    if (d == null) return false;
    if (d.simplifiedStage == DriverDeliveryStage.completeCustomer) {
      final proofOk =
          deliveryCode.length == 4 && RegExp(r'^\d{4}$').hasMatch(deliveryCode);
      if (!proofOk) return false;
      if (d.needsCod && !codCollected) {
        final amount = codAmountMinor;
        if (amount == null || amount < 0) return false;
      }
      return true;
    }
    if (!d.canCompleteDelivery) return false;
    if (!d.deliveryProofRequired) return true;
    return deliveryCode.length == 4 && RegExp(r'^\d{4}$').hasMatch(deliveryCode);
  }

  bool get canCollectCod {
    if (codBusy || codCollected || submitting) return false;
    final d = delivery;
    if (d == null || !d.canCollectCod) return false;
    final amount = codAmountMinor;
    return amount != null && amount >= 0;
  }

  bool get canRunConfirmPickupStage =>
      !submitting &&
      delivery?.simplifiedStage == DriverDeliveryStage.confirmPickup &&
      canSubmit;

  bool get canRunCompleteCustomerStage =>
      !submitting &&
      delivery?.simplifiedStage == DriverDeliveryStage.completeCustomer &&
      canCompleteDelivery;

  CurrentDeliveryState copyWith({
    DeliveryLoadStatus? loadStatus,
    DriverCurrentDelivery? delivery,
    bool clearDelivery = false,
    String? errorMessage,
    String? errorCode,
    bool clearError = false,
    String? pickupCode,
    String? deliveryCode,
    bool clearDeliveryCode = false,
    String? busyAction,
    bool clearBusy = false,
    String? successMessage,
    bool clearSuccess = false,
    String? codAmountInput,
    bool? codCollected,
    bool? codBusy,
  }) {
    return CurrentDeliveryState(
      loadStatus: loadStatus ?? this.loadStatus,
      delivery: clearDelivery ? null : (delivery ?? this.delivery),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      pickupCode: pickupCode ?? this.pickupCode,
      deliveryCode: clearDeliveryCode ? '' : (deliveryCode ?? this.deliveryCode),
      busyAction: clearBusy ? null : (busyAction ?? this.busyAction),
      successMessage: clearSuccess
          ? null
          : (successMessage ?? this.successMessage),
      codAmountInput: codAmountInput ?? this.codAmountInput,
      codCollected: codCollected ?? this.codCollected,
      codBusy: codBusy ?? this.codBusy,
    );
  }
}

final deliveryClientProvider = Provider<DeliveryClient>((ref) {
  return DeliveryApi(dio: ref.watch(apiClientProvider));
});

final currentDeliveryControllerProvider =
    NotifierProvider<CurrentDeliveryController, CurrentDeliveryState>(
      CurrentDeliveryController.new,
    );

class CurrentDeliveryController extends Notifier<CurrentDeliveryState> {
  @override
  CurrentDeliveryState build() {
    ref.listen<SessionState>(sessionControllerProvider, (previous, next) {
      if (!next.canRunDriverOps) {
        state = const CurrentDeliveryState();
      }
    });
    return const CurrentDeliveryState();
  }

  DeliveryClient get _api => ref.read(deliveryClientProvider);
  AvailabilityClient get _availability => ref.read(availabilityClientProvider);
  DeviceLocationSource get _location => ref.read(deviceLocationSourceProvider);
  DriverLocationGate get _locationGate => ref.read(driverLocationGateProvider);

  static String? pathForAction(String action) {
    switch (action) {
      case DeliveryActions.startToPickup:
        return ApiEndpoints.driverStartToPickupPath;
      case DeliveryActions.arrivePickup:
        return ApiEndpoints.driverArrivePickupPath;
      case DeliveryActions.startDelivery:
        return ApiEndpoints.driverStartDeliveryPath;
      case DeliveryActions.arriveCustomer:
        return ApiEndpoints.driverArriveCustomerPath;
      case DeliveryActions.completeDelivery:
        return ApiEndpoints.driverCompleteDeliveryPath;
      default:
        return null;
    }
  }

  Future<void> load() async {
    final previous = state.delivery;
    state = state.copyWith(
      loadStatus: DeliveryLoadStatus.loading,
      clearError: true,
      clearSuccess: true,
    );
    try {
      final delivery = await _api.getCurrent();
      if (delivery == null) {
        // Keep a completed DELIVERED view until the driver acknowledges it.
        if (previous?.isDelivered == true) {
          state = state.copyWith(
            loadStatus: DeliveryLoadStatus.ready,
            delivery: previous,
            clearError: true,
          );
          return;
        }
        state = state.copyWith(
          loadStatus: DeliveryLoadStatus.empty,
          clearDelivery: true,
        );
        return;
      }
      final clearCode = delivery.isPickedUp;
      final resetCod = delivery.deliveryStatus != previous?.deliveryStatus;
      final expectedCod = delivery.expectedCodAmountMinor;
      final prefill = _codInputFromExpected(expectedCod);
      final prefillsCod = prefill != null &&
          (resetCod || state.codAmountInput.isEmpty);
      state = state.copyWith(
        loadStatus: DeliveryLoadStatus.ready,
        delivery: delivery,
        pickupCode: clearCode ? '' : state.pickupCode,
        codAmountInput: prefillsCod
            ? prefill
            : (resetCod ? '' : state.codAmountInput),
        // Keep local collected flag across reload of same arrival status.
        codCollected: resetCod ? false : state.codCollected,
        clearError: true,
      );
    } on AppException catch (error) {
      state = state.copyWith(
        loadStatus: DeliveryLoadStatus.error,
        errorMessage: error.message,
        errorCode: error.code,
      );
    }
  }

  void updatePickupCode(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final clipped = digits.length > 4 ? digits.substring(0, 4) : digits;
    state = state.copyWith(
      pickupCode: clipped,
      clearError: true,
      clearSuccess: true,
    );
  }

  void clearPickupCode() {
    state = state.copyWith(pickupCode: '');
  }

  // CU036 ———————————————————————————————————————————————
  void updateDeliveryCode(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final clipped = digits.length > 4 ? digits.substring(0, 4) : digits;
    state = state.copyWith(
      deliveryCode: clipped,
      clearError: true,
      clearSuccess: true,
    );
  }

  Future<void> completeDelivery() async {
    final delivery = state.delivery;
    if (delivery == null || state.submitting) return;
    if (!delivery.allowedActions.contains(DeliveryActions.completeDelivery)) {
      return;
    }

    state = state.copyWith(
      busyAction: DeliveryActions.completeDelivery,
      clearError: true,
      clearSuccess: true,
    );

    try {
      if (DeliveryActions.locationGated
          .contains(DeliveryActions.completeDelivery)) {
        await _publishFreshLocation();
      }
      final CompleteDeliveryRequest? body;
      final code = state.deliveryCode;
      if (code.length == 4) {
        body = CompleteDeliveryRequest(
          deliveryCode: code,
          assignmentId: delivery.assignmentId,
          assignmentVersion: delivery.assignmentVersion,
        );
      } else {
        body = null; // legacy: no proof needed
      }
      final updated = await _api.completeDelivery(body);
      state = state.copyWith(
        clearBusy: true,
        delivery: updated,
        loadStatus: DeliveryLoadStatus.ready,
        successMessage: updated.isDelivered ? AppStrings.deliveredSuccess : null,
        clearError: true,
        clearDeliveryCode: true,
        codAmountInput: '',
        codCollected: false,
      );
    } on DeviceLocationException catch (error) {
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.locationErrorFor(error.failure.name),
        errorCode: error.failure.name,
      );
    } on AppException catch (error) {
      final code = error.code;
      // Server says proof is required but we didn't send one → refresh delivery
      // so the UI can show the proof-code input.
      final needsProof = code == 'DELIVERY_PROOF_REQUIRED';
      final clearCode =
          code == 'DELIVERY_PROOF_CODE_INVALID' ||
          code == 'DELIVERY_PROOF_EXPIRED' ||
          code == 'DELIVERY_PROOF_ASSIGNMENT_CONFLICT';
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.errorForCode(code),
        errorCode: code,
        clearDeliveryCode: clearCode,
      );
      if (needsProof) {
        // Reload so delivery.deliveryProofRequired flips to true.
        await load();
        state = state.copyWith(
          errorMessage: AppStrings.errorForCode(code),
          errorCode: code,
        );
      }
    }
  }
  // end CU036 ——————————————————————————————————————————

  void updateCodAmount(String value) {
    state = state.copyWith(
      codAmountInput: sanitizeDzdInput(value),
      clearError: true,
      clearSuccess: true,
    );
  }

  void reset() {
    state = const CurrentDeliveryState();
  }

  Future<void> performAction(String action) async {
    final delivery = state.delivery;
    if (delivery == null || state.submitting) return;
    if (!delivery.allowedActions.contains(action)) return;

    if (action == DeliveryActions.confirmPickup) {
      await confirmPickup();
      return;
    }

    // CU036: route complete-delivery through dedicated method (may carry proof code).
    if (action == DeliveryActions.completeDelivery) {
      await completeDelivery();
      return;
    }

    final path = pathForAction(action);
    if (path == null) return;

    state = state.copyWith(
      busyAction: action,
      clearError: true,
      clearSuccess: true,
    );
    try {
      if (DeliveryActions.locationGated.contains(action)) {
        await _publishFreshLocation();
      }
      final updated = await _api.postAction(path);
      state = state.copyWith(
        clearBusy: true,
        delivery: updated,
        loadStatus: DeliveryLoadStatus.ready,
        successMessage: updated.isDelivered
            ? AppStrings.deliveredSuccess
            : null,
        clearError: true,
        codAmountInput: updated.isArrivedCustomer ? state.codAmountInput : '',
        codCollected: updated.isArrivedCustomer ? state.codCollected : false,
      );
    } on DeviceLocationException catch (error) {
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.locationErrorFor(error.failure.name),
        errorCode: error.failure.name,
      );
    } on AppException catch (error) {
      final code = error.code;
      final isProximity =
          code == 'DRIVER_DELIVERY_NOT_NEAR_PICKUP' ||
          code == 'DRIVER_DELIVERY_NOT_NEAR_DROPOFF';
      final isLocationApi =
          code == 'NETWORK' ||
          code == 'DRIVER_DELIVERY_LOCATION_REQUIRED' ||
          code == 'DRIVER_DELIVERY_LOCATION_STALE' ||
          (code != null && code.startsWith('DRIVER_LOCATION'));
      state = state.copyWith(
        clearBusy: true,
        errorMessage: isProximity
            ? AppStrings.errorForCode(code)
            : isLocationApi
            ? AppStrings.locationApiErrorFor(code, fallback: error.message)
            : error.message,
        errorCode: code,
      );
    }
  }

  Future<void> confirmPickup() async {
    final delivery = state.delivery;
    if (delivery == null || !state.canSubmit || state.submitting) return;

    state = state.copyWith(
      busyAction: DeliveryActions.confirmPickup,
      clearError: true,
      clearSuccess: true,
    );
    try {
      final code = state.pickupCode;
      final ConfirmPickupRequest body;
      if (code.length == 4) {
        body = ConfirmPickupRequest(
          pickupCode: code,
          assignmentId: delivery.assignmentId,
          assignmentVersion: delivery.assignmentVersion,
        );
      } else {
        body = const ConfirmPickupRequest();
      }
      final updated = await _api.confirmPickup(body);
      state = state.copyWith(
        clearBusy: true,
        delivery: updated,
        loadStatus: DeliveryLoadStatus.ready,
        pickupCode: '',
        successMessage: AppStrings.pickedUpSuccess,
        clearError: true,
      );
    } on AppException catch (error) {
      final code = error.code;
      final shouldRefresh =
          code == 'PICKUP_HANDOFF_ASSIGNMENT_CONFLICT' ||
          code == 'DRIVER_DELIVERY_ASSIGNMENT_NOT_ACTIVE' ||
          code == 'DRIVER_DELIVERY_INVALID_STATE' ||
          code == 'PICKUP_HANDOFF_INVALID_STATE';
      final clearCode =
          code == 'PICKUP_HANDOFF_ASSIGNMENT_CONFLICT' ||
          code == 'DRIVER_DELIVERY_ASSIGNMENT_NOT_ACTIVE';
      final preservedCode = clearCode ? '' : state.pickupCode;
      state = state.copyWith(
        clearBusy: true,
        errorMessage: error.message,
        errorCode: code,
        pickupCode: preservedCode,
      );
      if (shouldRefresh) {
        await load();
        state = state.copyWith(
          errorMessage: error.message,
          errorCode: code,
          pickupCode: clearCode ? '' : preservedCode,
        );
      }
    }
  }

  Future<void> collectCod(int amountMinor) async {
    final delivery = state.delivery;
    if (delivery == null || !delivery.canCollectCod) return;
    if (state.codBusy || state.codCollected || state.submitting) return;

    state = state.copyWith(codBusy: true, clearError: true, clearSuccess: true);
    try {
      await _api.collectCod(amountMinor);
      state = state.copyWith(
        codBusy: false,
        codCollected: true,
        successMessage: AppStrings.codCollectedSuccess,
        clearError: true,
      );
    } on AppException catch (error) {
      state = state.copyWith(
        codBusy: false,
        errorMessage: error.message,
        errorCode: error.code,
      );
    }
  }

  Future<void> _publishFreshLocation() async {
    final outcome = await _locationGate.ensureAccess(allowAutoRequest: true);
    switch (outcome) {
      case LocationAccessOutcome.servicesDisabled:
        throw const DeviceLocationException(
          DeviceLocationFailure.servicesDisabled,
        );
      case LocationAccessOutcome.permissionDeniedForever:
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDeniedForever,
        );
      case LocationAccessOutcome.permissionDenied:
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDenied,
        );
      case LocationAccessOutcome.unableToDetermine:
        throw const DeviceLocationException(DeviceLocationFailure.unavailable);
      case LocationAccessOutcome.ready:
        break;
    }
    final position = await _location.getCurrentPosition();
    // Nest stamps server receive time as recordedAt. Same freshness window
    // as matching/tracking / home publisher: never republish a stale
    // last-known fix (would renew LIVE without a real observation).
    final measuredAt = position.measuredAt;
    if (position.fromLastKnown && measuredAt != null) {
      final age = DateTime.now().difference(measuredAt);
      if (age > GeolocatorLocationSource.maxLastKnownAge) {
        throw const DeviceLocationException(DeviceLocationFailure.timeout);
      }
    }
    await _availability.publishLocation(
      DriverLocationUpdate(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyMeters: position.accuracyMeters,
      ),
    );
  }

  /// Stage A follow-through after offer accept: start travel when allowed.
  Future<void> startTravelToPickupIfNeeded() async {
    if (state.submitting) return;
    var delivery = state.delivery;
    if (delivery == null) {
      await load();
      delivery = state.delivery;
    }
    if (delivery == null || !delivery.canStartToPickup) return;

    state = state.copyWith(
      busyAction: DeliveryActions.startToPickup,
      clearError: true,
      clearSuccess: true,
    );
    try {
      final updated = await _api.postAction(
        ApiEndpoints.driverStartToPickupPath,
      );
      state = state.copyWith(
        clearBusy: true,
        delivery: updated,
        loadStatus: DeliveryLoadStatus.ready,
        clearError: true,
      );
    } on AppException catch (error) {
      await _handleTransitionConflict(
        error,
        busyClear: true,
        fallbackMessage: AppStrings.departToPickupFailed,
      );
    }
  }

  /// Stage B: arrive-pickup (if needed) → confirm-pickup → start-delivery.
  /// With no code entered before arrival, only arrival runs: the merchant can
  /// show the pickup code once the delivery is AT_PICKUP.
  /// Opening the code UI alone never consumes a proof; only this call does.
  Future<void> confirmPickupStage() async {
    if (!state.canRunConfirmPickupStage) return;
    final code = state.pickupCode;
    final arriveOnly =
        code.isEmpty && (state.delivery?.needsPickupArrival ?? false);
    if (!arriveOnly && code.length != 4) return;

    state = state.copyWith(
      busyAction: DeliveryActions.confirmPickup,
      clearError: true,
      clearSuccess: true,
    );

    try {
      // Travel start recovery if Stage A only partially completed.
      await _runAllowedAction(DeliveryActions.startToPickup);
      // Proximity-gated arrival before coded pickup.
      await _runAllowedAction(
        DeliveryActions.arrivePickup,
        publishLocation: true,
      );

      var delivery = state.delivery;
      if (delivery == null) return;
      if (arriveOnly) {
        state = state.copyWith(
          clearBusy: true,
          successMessage: AppStrings.pickupArrivedAskCode,
        );
        return;
      }
      if (!delivery.canConfirmPickup) {
        // Already past pickup — reconcile without claiming success falsely.
        await load();
        state = state.copyWith(clearBusy: true);
        return;
      }

      final body = ConfirmPickupRequest(
        pickupCode: code,
        assignmentId: delivery.assignmentId,
        assignmentVersion: delivery.assignmentVersion,
      );
      final picked = await _api.confirmPickup(body);
      state = state.copyWith(
        delivery: picked,
        loadStatus: DeliveryLoadStatus.ready,
        pickupCode: '',
        clearError: true,
      );

      try {
        await _runAllowedAction(DeliveryActions.startDelivery);
        final after = state.delivery;
        final travelStarted = after != null &&
            (after.deliveryStatus == 'IN_TRANSIT' ||
                after.deliveryStatus == 'ARRIVED_CUSTOMER' ||
                after.deliveryStatus == 'DELIVERED');
        state = state.copyWith(
          clearBusy: true,
          successMessage: AppStrings.pickedUpSuccess,
          clearError: travelStarted,
          errorMessage: travelStarted
              ? null
              : AppStrings.pickupConfirmedTravelFailed,
          errorCode: travelStarted ? null : 'START_DELIVERY_PENDING',
        );
      } on AppException catch (error) {
        // Pickup already confirmed — preserve that; do not reverse.
        state = state.copyWith(
          clearBusy: true,
          errorMessage: AppStrings.pickupConfirmedTravelFailed,
          errorCode: error.code,
          successMessage: AppStrings.pickedUpSuccess,
        );
      }
    } on DeviceLocationException catch (error) {
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.locationErrorFor(error.failure.name),
        errorCode: error.failure.name,
      );
    } on AppException catch (error) {
      final codeErr = error.code;
      // Keep entered code for invalid/expired retries; clear only on conflict.
      final clearCode = codeErr == 'PICKUP_HANDOFF_ASSIGNMENT_CONFLICT';
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.errorForCode(codeErr),
        errorCode: codeErr,
        pickupCode: clearCode ? '' : state.pickupCode,
      );
      final refresh =
          codeErr == 'PICKUP_HANDOFF_ASSIGNMENT_CONFLICT' ||
          codeErr == 'DRIVER_DELIVERY_ASSIGNMENT_NOT_ACTIVE' ||
          codeErr == 'DRIVER_DELIVERY_INVALID_STATE' ||
          codeErr == 'PICKUP_HANDOFF_INVALID_STATE';
      if (refresh) {
        await load();
        state = state.copyWith(
          errorMessage: AppStrings.errorForCode(codeErr),
          errorCode: codeErr,
        );
      }
    }
  }

  /// Stage C: arrive-customer → COD (if due) → complete-delivery with proof.
  Future<void> completeCustomerStage() async {
    if (!state.canRunCompleteCustomerStage) return;

    state = state.copyWith(
      busyAction: DeliveryActions.completeDelivery,
      clearError: true,
      clearSuccess: true,
    );

    try {
      await _runAllowedAction(
        DeliveryActions.arriveCustomer,
        publishLocation: true,
      );

      final delivery = state.delivery;
      if (delivery == null) {
        state = state.copyWith(clearBusy: true);
        return;
      }

      if (delivery.needsCod && !state.codCollected) {
        final amount = state.codAmountMinor;
        if (amount == null) {
          state = state.copyWith(
            clearBusy: true,
            errorMessage: AppStrings.codInvalidAmount,
          );
          return;
        }
        try {
          // Same-amount replay is server-idempotent (returns success).
          // Conflicting amount → DRIVER_COD_COLLECTION_ALREADY_EXISTS (hard fail).
          await _api.collectCod(amount);
          state = state.copyWith(codCollected: true, clearError: true);
        } on AppException catch (error) {
          state = state.copyWith(
            clearBusy: true,
            errorMessage: error.message,
            errorCode: error.code,
          );
          return;
        }
      }

      var current = state.delivery;
      if (current == null) {
        state = state.copyWith(clearBusy: true);
        return;
      }
      if (!current.canCompleteDelivery) {
        await load();
        current = state.delivery;
        if (current == null || !current.canCompleteDelivery) {
          state = state.copyWith(
            clearBusy: true,
            errorMessage: state.codCollected
                ? AppStrings.codAlreadyCollectedHint
                : state.errorMessage,
          );
          return;
        }
      }

      final proof = state.deliveryCode;
      final CompleteDeliveryRequest? body;
      if (proof.length == 4) {
        body = CompleteDeliveryRequest(
          deliveryCode: proof,
          assignmentId: current.assignmentId,
          assignmentVersion: current.assignmentVersion,
        );
      } else if (current.deliveryProofRequired) {
        state = state.copyWith(clearBusy: true);
        return;
      } else {
        body = null;
      }

      final updated = await _api.completeDelivery(body);
      state = state.copyWith(
        clearBusy: true,
        delivery: updated,
        loadStatus: DeliveryLoadStatus.ready,
        successMessage:
            updated.isDelivered ? AppStrings.deliveredSuccess : null,
        clearError: true,
        clearDeliveryCode: true,
      );
    } on DeviceLocationException catch (error) {
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.locationErrorFor(error.failure.name),
        errorCode: error.failure.name,
      );
    } on AppException catch (error) {
      final code = error.code;
      final clearCode =
          code == 'DELIVERY_PROOF_CODE_INVALID' ||
          code == 'DELIVERY_PROOF_EXPIRED' ||
          code == 'DELIVERY_PROOF_ASSIGNMENT_CONFLICT';
      // COD already committed must not be reversed on complete failure.
      state = state.copyWith(
        clearBusy: true,
        errorMessage: AppStrings.errorForCode(code),
        errorCode: code,
        clearDeliveryCode: clearCode,
        successMessage: state.codCollected
            ? AppStrings.codAlreadyCollectedHint
            : null,
      );
      if (code == 'DELIVERY_PROOF_REQUIRED') {
        await load();
        state = state.copyWith(
          errorMessage: AppStrings.errorForCode(code),
          errorCode: code,
          codCollected: state.codCollected,
        );
      }
    }
  }

  Future<void> _runAllowedAction(
    String action, {
    bool publishLocation = false,
  }) async {
    final delivery = state.delivery;
    if (delivery == null || !delivery.allowedActions.contains(action)) {
      return;
    }
    final path = pathForAction(action);
    if (path == null) return;
    if (publishLocation || DeliveryActions.locationGated.contains(action)) {
      await _publishFreshLocation();
    }
    final updated = await _api.postAction(path);
    state = state.copyWith(
      delivery: updated,
      loadStatus: DeliveryLoadStatus.ready,
      clearError: true,
    );
  }

  Future<void> _handleTransitionConflict(
    AppException error, {
    required bool busyClear,
    String? fallbackMessage,
  }) async {
    final code = error.code;
    // 409 is not automatically success — reconcile then decide.
    await load();
    final after = state.delivery;
    final progressed = after != null &&
        after.deliveryStatus != 'DRIVER_ASSIGNED';
    state = state.copyWith(
      clearBusy: busyClear,
      errorMessage: progressed
          ? null
          : (fallbackMessage ?? error.message),
      errorCode: progressed ? null : code,
      clearError: progressed,
    );
  }

  static String? _codInputFromExpected(String? expected) {
    if (expected == null || expected.isEmpty) return null;
    if (expected.contains('.')) {
      return sanitizeDzdInput(expected);
    }
    final cents = int.tryParse(expected);
    if (cents == null) return null;
    return sanitizeDzdInput(formatCentimesAsDzdV2(cents));
  }
}
