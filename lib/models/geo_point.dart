class GeoPoint {
  final double latitude;
  final double longitude;

  const GeoPoint(this.latitude, this.longitude);

  factory GeoPoint.fromJson(dynamic value) {
    if (value is! Map) return const GeoPoint(0, 0);
    final latitude = value['latitude'];
    final longitude = value['longitude'];
    return GeoPoint(
      latitude is num ? latitude.toDouble() : 0,
      longitude is num ? longitude.toDouble() : 0,
    );
  }

  Map<String, double> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
  };
}
