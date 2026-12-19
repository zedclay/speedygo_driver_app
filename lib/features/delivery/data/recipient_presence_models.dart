class DriverRecipientPresence {
  const DriverRecipientPresence({
    required this.orderId,
    required this.status,
    this.latitude,
    this.longitude,
    this.recordedAt,
    this.remainingMs,
    this.endReason,
  });

  final String orderId;
  final String status;
  final double? latitude;
  final double? longitude;
  final String? recordedAt;
  final int? remainingMs;
  final String? endReason;

  bool get isLive =>
      status == 'LIVE' && latitude != null && longitude != null;

  factory DriverRecipientPresence.fromJson(Map<String, dynamic> json) {
    final location = json['location'];
    final loc = location is Map ? Map<String, dynamic>.from(location) : null;
    return DriverRecipientPresence(
      orderId: json['orderId'] as String? ?? '',
      status: json['status'] as String? ?? 'IDLE',
      latitude: loc?['latitude'] is num
          ? (loc!['latitude'] as num).toDouble()
          : null,
      longitude: loc?['longitude'] is num
          ? (loc!['longitude'] as num).toDouble()
          : null,
      recordedAt: loc?['recordedAt'] as String?,
      remainingMs: json['remainingMs'] is num
          ? (json['remainingMs'] as num).toInt()
          : null,
      endReason: json['endReason'] as String?,
    );
  }
}
