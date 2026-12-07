import 'package:url_launcher/url_launcher.dart';

/// Builds Google Maps directions URLs for Driver external Itinéraire.
///
/// Keeps in-app Geoapify routing unchanged — this only opens an external
/// Maps app / browser. Not a production routing-provider switch.
class ExternalMapsLauncher {
  const ExternalMapsLauncher();

  /// Universal Maps directions URL (opens app when installed, else browser).
  Uri googleMapsDirectionsUri({
    required double latitude,
    required double longitude,
  }) {
    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': '$latitude,$longitude',
    });
  }

  /// Android Navigation intent URI (preferred when resolvable).
  Uri googleNavigationUri({
    required double latitude,
    required double longitude,
  }) {
    return Uri.parse('google.navigation:q=$latitude,$longitude');
  }

  Future<bool> openDirections({
    required double latitude,
    required double longitude,
  }) async {
    final nav = googleNavigationUri(
      latitude: latitude,
      longitude: longitude,
    );
    if (await canLaunchUrl(nav)) {
      final ok = await launchUrl(nav, mode: LaunchMode.externalApplication);
      if (ok) return true;
    }
    final https = googleMapsDirectionsUri(
      latitude: latitude,
      longitude: longitude,
    );
    if (await canLaunchUrl(https)) {
      return launchUrl(https, mode: LaunchMode.externalApplication);
    }
    // Last resort: platform default (may open in-app browser).
    return launchUrl(https, mode: LaunchMode.platformDefault);
  }
}
