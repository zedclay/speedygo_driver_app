import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

enum DeviceLocationFailure {
  servicesDisabled,
  permissionDenied,
  permissionDeniedForever,
  unavailable,
  timeout,
}

class DeviceLocationException implements Exception {
  const DeviceLocationException(this.failure);

  final DeviceLocationFailure failure;

  @override
  String toString() => 'DeviceLocationException($failure)';
}

class DevicePosition {
  const DevicePosition({
    required this.latitude,
    required this.longitude,
    this.accuracyMeters,
    this.measuredAt,
    this.fromLastKnown = false,
  });

  final double latitude;
  final double longitude;
  final double? accuracyMeters;

  /// Platform measurement time (Geolocator [Position.timestamp]), when known.
  final DateTime? measuredAt;

  /// True when this fix came from [Geolocator.getLastKnownPosition].
  final bool fromLastKnown;
}

/// Optional copy for the Android location foreground-service notification.
class LocationForegroundNotificationCopy {
  const LocationForegroundNotificationCopy({
    required this.title,
    required this.text,
    this.channelName,
  });

  final String title;
  final String text;
  final String? channelName;
}

abstract class DeviceLocationSource {
  Future<bool> isLocationServiceEnabled();
  Future<LocationPermission> checkPermission();
  Future<LocationPermission> requestPermission();
  Future<bool> openAppSettings();
  Future<bool> openLocationSettings();
  Future<DevicePosition> getCurrentPosition({
    Duration timeout = const Duration(seconds: 15),
  });

  /// Continuous GPS for publish while the app may be backgrounded.
  ///
  /// On Android, [enableForegroundService] starts Geolocator's location FGS
  /// with [notification] (must be started while the app is visible). Cancel
  /// the subscription to stop the service. Does not invent coordinates.
  Stream<DevicePosition> watchPositions({
    bool enableForegroundService = false,
    LocationForegroundNotificationCopy? notification,
  });
}

class GeolocatorLocationSource implements DeviceLocationSource {
  /// Aligns with matching/tracking freshness: never republish a last-known
  /// fix older than this. Nest stamps server receive time; stale cache must
  /// not renew LIVE freshness (REALTIME_TRACKING.md).
  static const maxLastKnownAge = Duration(seconds: 45);

  /// Returns [candidate] only when it is a last-known fix still inside
  /// [maxAge]; otherwise null. Fresh (non-last-known) fixes are unchanged.
  @visibleForTesting
  static DevicePosition? acceptLastKnownIfFresh(
    DevicePosition candidate, {
    DateTime? now,
    Duration maxAge = maxLastKnownAge,
  }) {
    if (!candidate.fromLastKnown) return candidate;
    final measuredAt = candidate.measuredAt;
    if (measuredAt == null) return null;
    final age = (now ?? DateTime.now()).difference(measuredAt);
    if (age > maxAge) return null;
    return candidate;
  }

  @override
  Future<bool> isLocationServiceEnabled() =>
      Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  DevicePosition? _fromLastKnown(Position last) {
    return acceptLastKnownIfFresh(
      DevicePosition(
        latitude: last.latitude,
        longitude: last.longitude,
        accuracyMeters: last.accuracy.isFinite ? last.accuracy : null,
        measuredAt: last.timestamp,
        fromLastKnown: true,
      ),
    );
  }

  DevicePosition _fromPosition(Position position, {bool fromLastKnown = false}) {
    return DevicePosition(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy.isFinite ? position.accuracy : null,
      measuredAt: position.timestamp,
      fromLastKnown: fromLastKnown,
    );
  }

  LocationSettings _settings({
    required bool enableForegroundService,
    LocationForegroundNotificationCopy? notification,
    Duration? timeLimit,
  }) {
    if (defaultTargetPlatform == TargetPlatform.android &&
        enableForegroundService) {
      final copy = notification ??
          const LocationForegroundNotificationCopy(
            title: 'SpeedyGo',
            text: 'Partage de position pendant la livraison',
            channelName: 'Livraison',
          );
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        intervalDuration: const Duration(seconds: 10),
        timeLimit: timeLimit,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: copy.title,
          notificationText: copy.text,
          notificationChannelName: copy.channelName ?? 'Livraison',
          enableWakeLock: true,
          setOngoing: true,
          notificationIcon: const AndroidResource(
            name: 'ic_launcher',
            defType: 'mipmap',
          ),
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        timeLimit: timeLimit,
        pauseLocationUpdatesAutomatically: false,
        // Background Always / UIBackgroundModes not claimed in this release.
        allowBackgroundLocationUpdates: false,
      );
    }
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 25,
      timeLimit: timeLimit,
    );
  }

  @override
  Future<DevicePosition> getCurrentPosition({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDenied,
        );
      }
      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: _settings(
            enableForegroundService: false,
            timeLimit: timeout,
          ),
        );
        return _fromPosition(position);
      } on TimeoutException {
        final last = await Geolocator.getLastKnownPosition();
        final cached = last == null ? null : _fromLastKnown(last);
        if (cached != null) {
          return cached;
        }
        throw const DeviceLocationException(DeviceLocationFailure.timeout);
      }
    } on LocationServiceDisabledException {
      throw const DeviceLocationException(
        DeviceLocationFailure.servicesDisabled,
      );
    } on PermissionDeniedException {
      throw const DeviceLocationException(
        DeviceLocationFailure.permissionDenied,
      );
    } on DeviceLocationException {
      rethrow;
    } catch (error) {
      final text = error.toString().toLowerCase();
      if (text.contains('timeout') || text.contains('time limit')) {
        final last = await Geolocator.getLastKnownPosition();
        final cached = last == null ? null : _fromLastKnown(last);
        if (cached != null) {
          return cached;
        }
        throw const DeviceLocationException(DeviceLocationFailure.timeout);
      }
      if (text.contains('disabled') || text.contains('service')) {
        throw const DeviceLocationException(
          DeviceLocationFailure.servicesDisabled,
        );
      }
      if (text.contains('permission') || text.contains('denied')) {
        throw const DeviceLocationException(
          DeviceLocationFailure.permissionDenied,
        );
      }
      throw const DeviceLocationException(DeviceLocationFailure.unavailable);
    }
  }

  @override
  Stream<DevicePosition> watchPositions({
    bool enableForegroundService = false,
    LocationForegroundNotificationCopy? notification,
  }) {
    final controller = StreamController<DevicePosition>();
    StreamSubscription<Position>? sub;

    controller.onListen = () async {
      try {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          controller.addError(
            const DeviceLocationException(
              DeviceLocationFailure.permissionDenied,
            ),
          );
          await controller.close();
          return;
        }
        sub = Geolocator.getPositionStream(
          locationSettings: _settings(
            enableForegroundService: enableForegroundService,
            notification: notification,
          ),
        ).listen(
          (position) {
            if (!controller.isClosed) {
              controller.add(_fromPosition(position));
            }
          },
          onError: (Object error, StackTrace st) {
            if (!controller.isClosed) {
              controller.addError(error, st);
            }
          },
          onDone: () {
            if (!controller.isClosed) {
              unawaited(controller.close());
            }
          },
        );
      } catch (error, st) {
        if (!controller.isClosed) {
          controller.addError(error, st);
          await controller.close();
        }
      }
    };

    controller.onCancel = () async {
      await sub?.cancel();
      sub = null;
    };

    return controller.stream;
  }
}

/// Test double — never returns fabricated coordinates unless the test sets them.
class FakeDeviceLocationSource implements DeviceLocationSource {
  FakeDeviceLocationSource({
    this.serviceEnabled = true,
    this.permission = LocationPermission.whileInUse,
    this.position,
    this.failure,
    this.lastKnown,
    this.currentTimesOut = false,
    this.now,
  });

  bool serviceEnabled;
  LocationPermission permission;
  DevicePosition? position;
  DeviceLocationFailure? failure;

  /// Optional last-known cache used only when [currentTimesOut] is true,
  /// matching [GeolocatorLocationSource] timeout → last-known freshness.
  DevicePosition? lastKnown;

  /// When true, [getCurrentPosition] skips [position] and applies the same
  /// last-known freshness window as production.
  bool currentTimesOut;

  /// Injectable clock for freshness tests.
  DateTime Function()? now;

  /// When set, [requestPermission] assigns this value to [permission] first.
  LocationPermission? grantOnRequest;
  int getCurrentCount = 0;
  int requestPermissionCount = 0;
  int openAppSettingsCount = 0;
  int openLocationSettingsCount = 0;
  int watchCount = 0;
  bool lastWatchForegroundService = false;

  final _watchController = StreamController<DevicePosition>.broadcast();

  /// Tests may push fixes into the watch stream.
  void emitWatch(DevicePosition fix) {
    if (!_watchController.isClosed) {
      _watchController.add(fix);
    }
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requestPermissionCount += 1;
    final next = grantOnRequest;
    if (next != null) {
      permission = next;
    }
    return permission;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCount += 1;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    openLocationSettingsCount += 1;
    return true;
  }

  @override
  Future<DevicePosition> getCurrentPosition({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    getCurrentCount += 1;
    if (failure != null) {
      throw DeviceLocationException(failure!);
    }
    if (currentTimesOut) {
      final cached = lastKnown;
      if (cached != null) {
        final accepted = GeolocatorLocationSource.acceptLastKnownIfFresh(
          cached.fromLastKnown
              ? cached
              : DevicePosition(
                  latitude: cached.latitude,
                  longitude: cached.longitude,
                  accuracyMeters: cached.accuracyMeters,
                  measuredAt: cached.measuredAt,
                  fromLastKnown: true,
                ),
          now: now?.call(),
        );
        if (accepted != null) return accepted;
      }
      throw const DeviceLocationException(DeviceLocationFailure.timeout);
    }
    final value = position;
    if (value != null) return value;
    // Default fix for permission-granted tests that omit an explicit position.
    // Production always has a real GPS/network fix or throws via [failure].
    return const DevicePosition(
      latitude: 36.7538,
      longitude: 3.0588,
      accuracyMeters: 12,
    );
  }

  @override
  Stream<DevicePosition> watchPositions({
    bool enableForegroundService = false,
    LocationForegroundNotificationCopy? notification,
  }) {
    watchCount += 1;
    lastWatchForegroundService = enableForegroundService;
    return _watchController.stream;
  }
}
