import 'dart:math' as math;

const double _earthRadiusM = 6371008.8;

/// Great-circle distance in metres between two coordinates (haversine).
double distanceMetres(double lat1, double lng1, double lat2, double lng2) {
  final dLat = _radians(lat2 - lat1);
  final dLng = _radians(lng2 - lng1);
  final sinLat = math.sin(dLat / 2);
  final sinLng = math.sin(dLng / 2);
  final a = sinLat * sinLat + math.cos(_radians(lat1)) * math.cos(_radians(lat2)) * sinLng * sinLng;
  return 2 * _earthRadiusM * math.asin(math.min(1.0, math.sqrt(a)));
}

double _radians(double degrees) => degrees * math.pi / 180;

/// Evenly spaced items, at most [max] of them, always keeping the first and last.
List<T> thinOut<T>(List<T> items, int max) {
  if (items.length <= max || max < 2) return items;
  final step = (items.length - 1) / (max - 1);
  return [for (var i = 0; i < max; i++) items[(i * step).round()]];
}
