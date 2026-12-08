import 'package:dio/dio.dart';
import 'package:speedygo_driver_app/core/errors/app_exception.dart';
import 'package:speedygo_driver_app/core/network/api_error_parser.dart';

class RouteCoordinate {
  const RouteCoordinate({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

class RouteGeometry {
  const RouteGeometry({
    required this.configured,
    required this.coordinates,
    this.distanceMeters,
    this.durationSeconds,
  });

  final bool configured;
  final double? distanceMeters;
  final double? durationSeconds;
  final List<RouteCoordinate> coordinates;
}

/// Nest `/geo/routing` — Geoapify key stays on the server.
class GeoRoutingClient {
  GeoRoutingClient(this._dio);

  final Dio _dio;

  Future<RouteGeometry> routeDrive({
    required double fromLatitude,
    required double fromLongitude,
    required double toLatitude,
    required double toLongitude,
  }) async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/geo/routing',
        queryParameters: {
          'fromLatitude': fromLatitude,
          'fromLongitude': fromLongitude,
          'toLatitude': toLatitude,
          'toLongitude': toLongitude,
        },
      );
      final data = response.data;
      final raw = data?['coordinates'];
      final coords = <RouteCoordinate>[];
      if (raw is List) {
        for (final row in raw) {
          if (row is! Map) continue;
          final lat = (row['latitude'] as num?)?.toDouble();
          final lng = (row['longitude'] as num?)?.toDouble();
          if (lat == null || lng == null) continue;
          coords.add(RouteCoordinate(latitude: lat, longitude: lng));
        }
      }
      return RouteGeometry(
        configured: data?['configured'] == true,
        distanceMeters: (data?['distanceMeters'] as num?)?.toDouble(),
        durationSeconds: (data?['durationSeconds'] as num?)?.toDouble(),
        coordinates: coords,
      );
    } on DioException catch (error) {
      final parsed = mapDioError(error);
      if (parsed.code == 'GEO_ROUTING_NOT_CONFIGURED') {
        throw const RoutingNotConfiguredException();
      }
      throw parsed;
    }
  }
}

class RoutingNotConfiguredException extends ApiException {
  const RoutingNotConfiguredException()
      : super(
          'Road routing is not configured',
          code: 'GEO_ROUTING_NOT_CONFIGURED',
        );
}
