import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:speedygo_driver_app/core/constants/app_strings.dart';
import 'package:speedygo_driver_app/core/design_system/driver_tokens.dart';
import 'package:speedygo_driver_app/features/auth/application/auth_infrastructure.dart';
import 'package:speedygo_driver_app/features/delivery/data/delivery_models.dart';
import 'package:speedygo_driver_app/features/delivery/data/geo_routing_api.dart';
import 'package:speedygo_driver_app/features/delivery/data/recipient_presence_api.dart';
import 'package:speedygo_driver_app/features/delivery/data/recipient_presence_models.dart';

/// Live street map (OSM tiles for local UAT) + Geoapify route via Nest.
///
/// Route refresh: destination change, origin move ≥55 m, or off-route ≥90 m.
class DeliveryMapCanvas extends ConsumerStatefulWidget {
  const DeliveryMapCanvas({
    super.key,
    required this.delivery,
  });

  final DriverCurrentDelivery delivery;

  @override
  ConsumerState<DeliveryMapCanvas> createState() => _DeliveryMapCanvasState();
}

class _DeliveryMapCanvasState extends ConsumerState<DeliveryMapCanvas> {
  static const _originRefreshMeters = 55.0;
  static const _offRouteMeters = 90.0;
  static const _tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  final _mapController = MapController();
  StreamSubscription<Position>? _gpsSub;
  Timer? _presenceTimer;
  LatLng? _self;
  List<LatLng> _route = const [];
  LatLng? _routeOrigin;
  LatLng? _routeDest;
  bool _routeBusy = false;
  String? _routeError;
  int _generation = 0;
  DriverRecipientPresence? _presence;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrapGps());
    if (widget.delivery.isPickedUp) {
      unawaited(_refreshPresence());
      _presenceTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        unawaited(_refreshPresence());
      });
    }
  }

  @override
  void didUpdateWidget(covariant DeliveryMapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDest = oldWidget.delivery.routeDestination;
    final newDest = widget.delivery.routeDestination;
    if (oldDest?.latitude != newDest?.latitude ||
        oldDest?.longitude != newDest?.longitude) {
      unawaited(_maybeRefreshRoute(force: true));
    }
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    unawaited(_gpsSub?.cancel() ?? Future<void>.value());
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _refreshPresence() async {
    if (!widget.delivery.isPickedUp) {
      if (_presence != null && mounted) {
        setState(() => _presence = null);
      }
      return;
    }
    try {
      final client = RecipientPresenceApi(dio: ref.read(apiClientProvider));
      final next = await client.getCurrent();
      if (!mounted) {
        return;
      }
      setState(() => _presence = next);
    } catch (_) {
      // Keep last good marker briefly; next poll may recover.
    }
  }

  Future<void> _bootstrapGps() async {
    try {
      Position? pos;
      // Retry briefly: UAT grants runtime permission just after install.
      for (var attempt = 0; attempt < 4; attempt++) {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          pos = await Geolocator.getLastKnownPosition();
          if (pos == null) {
            try {
              pos = await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.low,
                  timeLimit: Duration(seconds: 5),
                ),
              );
            } catch (_) {}
          }
          if (pos != null) break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!mounted) return;
      if (pos != null) {
        setState(() {
          _self = LatLng(pos!.latitude, pos.longitude);
        });
      }
      unawaited(_maybeRefreshRoute());
      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 8,
        ),
      ).listen((next) {
        if (!mounted) return;
        setState(() {
          _self = LatLng(next.latitude, next.longitude);
        });
        unawaited(_maybeRefreshRoute());
      });
    } catch (_) {
      // Map still shows destination pin when GPS unavailable.
      unawaited(_maybeRefreshRoute());
    }
  }

  bool _needsRouteRefresh({required bool force}) {
    final dest = widget.delivery.routeDestination;
    final self = _self;
    if (dest == null || self == null) {
      return false;
    }
    final destLl = LatLng(dest.latitude, dest.longitude);
    if (force || _route.isEmpty || _routeOrigin == null || _routeDest == null) {
      return true;
    }
    if (_haversineMeters(_routeDest!, destLl) > 5) {
      return true;
    }
    if (_haversineMeters(_routeOrigin!, self) >= _originRefreshMeters) {
      return true;
    }
    if (_minDistanceToPolylineMeters(self, _route) >= _offRouteMeters) {
      return true;
    }
    return false;
  }

  Future<void> _maybeRefreshRoute({bool force = false}) async {
    if (_routeBusy) return;
    final dest = widget.delivery.routeDestination;
    final self = _self;
    if (dest == null || self == null) return;
    if (!_needsRouteRefresh(force: force)) return;

    final generation = ++_generation;
    setState(() {
      _routeBusy = true;
      _routeError = null;
    });
    try {
      final client = GeoRoutingClient(ref.read(apiClientProvider));
      final result = await client.routeDrive(
        fromLatitude: self.latitude,
        fromLongitude: self.longitude,
        toLatitude: dest.latitude,
        toLongitude: dest.longitude,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _routeBusy = false;
        _route = result.coordinates
            .map((c) => LatLng(c.latitude, c.longitude))
            .toList(growable: false);
        _routeOrigin = self;
        _routeDest = LatLng(dest.latitude, dest.longitude);
        _routeError =
            _route.isEmpty ? AppStrings.deliveryRouteUnavailable : null;
      });
    } on RoutingNotConfiguredException {
      if (!mounted || generation != _generation) return;
      setState(() {
        _routeBusy = false;
        _routeError = AppStrings.deliveryRouteUnavailable;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _routeBusy = false;
        _routeError = AppStrings.deliveryRouteUnavailable;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dest = widget.delivery.routeDestination;
    final center = _self ??
        (dest != null
            ? LatLng(dest.latitude, dest.longitude)
            : const LatLng(35.1939, -0.6417));
    final live = _presence;
    final livePoint = live != null && live.isLive
        ? LatLng(live.latitude!, live.longitude!)
        : null;
    final markers = <Marker>[
      if (_self != null)
        Marker(
          point: _self!,
          width: 40,
          height: 40,
          child: const Icon(Icons.local_shipping, color: DriverTokens.primary),
        ),
      if (dest != null)
        Marker(
          point: LatLng(dest.latitude, dest.longitude),
          width: 44,
          height: 44,
          child: Tooltip(
            message: AppStrings.deliveryMapDropoff,
            child: Icon(
              widget.delivery.isPickedUp
                  ? Icons.place
                  : Icons.storefront_outlined,
              color: DriverTokens.primary,
              key: const Key('delivery_dropoff_marker'),
            ),
          ),
        ),
      if (livePoint != null)
        Marker(
          point: livePoint,
          width: 44,
          height: 44,
          child: Tooltip(
            message: AppStrings.deliveryMapRecipientLive,
            child: Icon(
              Icons.person_pin_circle,
              color: const Color(0xFF0369A1),
              key: const Key('delivery_recipient_live_marker'),
            ),
          ),
        ),
    ];

    return ColoredBox(
      key: const Key('delivery_live_map'),
      color: DriverTokens.surfaceContainer,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: center,
              initialZoom: 14,
            ),
            children: [
              TileLayer(
                urlTemplate: _tileUrl,
                userAgentPackageName: 'com.speedygo.speedygo_driver_app',
                // Avoid BuiltInMapCachingProvider → path_provider in widget tests.
                tileProvider: NetworkTileProvider(
                  cachingProvider: const DisabledMapCachingProvider(),
                ),
              ),
              if (_route.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _route,
                      strokeWidth: 5,
                      color: DriverTokens.primary,
                    ),
                  ],
                ),
              MarkerLayer(markers: markers),
            ],
          ),
          if (_route.length >= 2)
            const SizedBox.shrink(key: Key('delivery_route_ready')),
          if (_self != null)
            const SizedBox.shrink(key: Key('delivery_self_marker_ready')),
          if (_routeBusy)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_routeError != null)
            Positioned(
              left: DriverTokens.edgeMargin,
              right: DriverTokens.edgeMargin,
              bottom: DriverTokens.spaceMd,
              child: Text(
                _routeError!,
                key: const Key('delivery_route_unavailable'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: DriverTokens.textSecondary,
                    ),
              ),
            ),
          if (dest == null)
            Positioned(
              left: DriverTokens.edgeMargin,
              right: DriverTokens.edgeMargin,
              bottom: DriverTokens.spaceMd,
              child: Text(
                AppStrings.navUnavailable,
                key: const Key('map_dest_unavailable'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: DriverTokens.textSecondary,
                    ),
              ),
            ),
          if (livePoint != null && live?.recordedAt != null)
            Positioned(
              left: DriverTokens.edgeMargin,
              right: DriverTokens.edgeMargin,
              top: DriverTokens.spaceMd,
              child: Material(
                color: DriverTokens.card.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Text(
                    '${AppStrings.deliveryRecipientUpdated} · ${live!.recordedAt}',
                    key: const Key('delivery_recipient_updated_at'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: DriverTokens.textSecondary,
                        ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double _haversineMeters(LatLng a, LatLng b) {
  const earth = 6371000.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final lat1 = _rad(a.latitude);
  final lat2 = _rad(b.latitude);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * earth * math.asin(math.min(1.0, math.sqrt(h)));
}

double _rad(double deg) => deg * math.pi / 180.0;

double _minDistanceToPolylineMeters(LatLng point, List<LatLng> line) {
  if (line.isEmpty) return double.infinity;
  var min = double.infinity;
  for (var i = 0; i < line.length - 1; i++) {
    final d = _distancePointToSegmentMeters(point, line[i], line[i + 1]);
    if (d < min) min = d;
  }
  if (line.length == 1) return _haversineMeters(point, line.first);
  return min;
}

double _distancePointToSegmentMeters(LatLng p, LatLng a, LatLng b) {
  final midLat = (a.latitude + b.latitude) / 2;
  final cosLat = math.cos(_rad(midLat));
  final ax = a.longitude * cosLat;
  final ay = a.latitude;
  final bx = b.longitude * cosLat;
  final by = b.latitude;
  final px = p.longitude * cosLat;
  final py = p.latitude;
  final dx = bx - ax;
  final dy = by - ay;
  if (dx == 0 && dy == 0) return _haversineMeters(p, a);
  var t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy);
  t = t.clamp(0.0, 1.0);
  final cx = ax + t * dx;
  final cy = ay + t * dy;
  return _haversineMeters(p, LatLng(cy, cx / cosLat));
}
