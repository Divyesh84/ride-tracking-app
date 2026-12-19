import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/features/rides/geo.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/route_view.dart';

final DateTime t0 = DateTime.utc(2026, 12, 19, 8);

GpsFix fix(int second, double lat, double lng) =>
    GpsFix(time: t0.add(Duration(seconds: second)), latitude: lat, longitude: lng, accuracyM: 5);

void main() {
  group('fitRoute', () {
    test('draws a ride heading north as a centred vertical line, starting at the bottom', () {
      final fixes = [for (var i = 0; i < 5; i++) fix(i, 23 + i * 0.001, 72.5)];

      final points = fitRoute(fixes, const Size(100, 100), padding: 10);

      for (final point in points) {
        expect(point.dx, closeTo(50, 1e-6));
      }
      expect(points.first.dy, closeTo(90, 1e-6));
      expect(points.last.dy, closeTo(10, 1e-6));
    });

    test('keeps the real shape away from the equator', () {
      // At 60° north a degree of longitude is half as long as a degree of latitude,
      // so 0.002° east by 0.001° north is a square on the ground.
      final fixes = [fix(0, 60, 10), fix(1, 60, 10.002), fix(2, 60.001, 10.002)];

      final points = fitRoute(fixes, const Size(200, 100), padding: 0);
      final xs = points.map((point) => point.dx);
      final ys = points.map((point) => point.dy);
      final width = xs.reduce((a, b) => a > b ? a : b) - xs.reduce((a, b) => a < b ? a : b);
      final height = ys.reduce((a, b) => a > b ? a : b) - ys.reduce((a, b) => a < b ? a : b);

      // Within a hundredth of a pixel: the latitude used for the correction is the route's mean.
      expect(width, closeTo(height, 0.01));
      expect(height, closeTo(100, 1e-6));
    });

    test('a single fix becomes one point', () {
      expect(fitRoute([fix(0, 23, 72.5)], const Size(64, 64)), hasLength(1));
      expect(fitRoute(const [], const Size(64, 64)), isEmpty);
    });
  });

  group('thinOut', () {
    test('keeps the first and last items and at most the limit', () {
      final items = List<int>.generate(1000, (i) => i);

      final thinned = thinOut(items, 300);

      expect(thinned, hasLength(300));
      expect(thinned.first, 0);
      expect(thinned.last, 999);
      for (var i = 1; i < thinned.length; i++) {
        expect(thinned[i], greaterThan(thinned[i - 1]));
      }
    });

    test('leaves short lists alone', () {
      expect(thinOut([1, 2, 3], 300), [1, 2, 3]);
    });
  });

  group('formatDay', () {
    final now = DateTime(2026, 12, 19, 10);

    test('names today and yesterday', () {
      expect(formatDay(DateTime(2026, 12, 19, 6), now: now), 'Today');
      expect(formatDay(DateTime(2026, 12, 18, 23, 30), now: now), 'Yesterday');
    });

    test('gives a short date for older days', () {
      expect(formatDay(DateTime(2026, 12, 15, 8), now: now), 'Tue 15 Dec');
    });
  });
}
