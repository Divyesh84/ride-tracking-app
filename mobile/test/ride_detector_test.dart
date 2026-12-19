import 'package:flutter_test/flutter_test.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/tracking/ride_detector.dart';

final DateTime t0 = DateTime.utc(2026, 12, 19, 8);
const double metresPerDegreeLat = 111320;

/// Latitude after riding north at [kmh] for [second] seconds.
double latAt(int second, {double kmh = 15}) => 23 + second * (kmh / 3.6) / metresPerDegreeLat;

GpsFix fixAt(int second, {required double lat, double? speedMps, double accuracy = 5}) => GpsFix(
      time: t0.add(Duration(seconds: second)),
      latitude: lat,
      longitude: 72.5,
      accuracyM: accuracy,
      speedMps: speedMps,
    );

/// Fixes riding north at 15 km/h, one every 5 seconds, from [from] to [to] seconds.
List<GpsFix> riding({required int from, required int to}) => [
      for (var second = from; second <= to; second += 5) fixAt(second, lat: latAt(second), speedMps: 15 / 3.6),
    ];

/// A fix at [second] that has barely moved since riding stopped at [stoppedAt].
GpsFix standingStill(int second, {required int stoppedAt}) =>
    fixAt(second, lat: latAt(stoppedAt) + 2 / metresPerDegreeLat, speedMps: 0.2);

List<RideEvent> feed(RideDetector detector, List<GpsFix> fixes) => [
      for (final fix in fixes) ...detector.onFix(fix),
    ];

void main() {
  group('automatic start', () {
    test('starts after 20 s above 10 km/h, keeping the fixes from the start', () {
      final detector = RideDetector();

      final events = feed(detector, riding(from: 0, to: 20));

      final started = events.whereType<RideStarted>().single;
      expect(started.startedAt, t0);
      expect(started.manual, isFalse);
      expect(started.firstFixes, hasLength(5));
      expect(detector.phase, DetectorPhase.riding);
    });

    test('10 seconds of movement followed by walking is not a ride', () {
      final detector = RideDetector();

      final events = [
        ...feed(detector, riding(from: 0, to: 10)),
        ...detector.onFix(fixAt(15, lat: latAt(10) + 5 / metresPerDegreeLat, speedMps: 1)),
      ];

      expect(events, isEmpty);
      expect(detector.phase, DetectorPhase.waiting);
    });

    test('ignores inaccurate fixes and GPS jumps', () {
      final detector = RideDetector();

      final events = [
        ...feed(detector, riding(from: 0, to: 15)),
        ...detector.onFix(fixAt(20, lat: latAt(20), speedMps: 15 / 3.6, accuracy: 80)), // too inaccurate
        ...detector.onFix(fixAt(21, lat: latAt(21) + 0.05, speedMps: 15 / 3.6)), // a 5.5 km jump in 1 s
        ...feed(detector, riding(from: 25, to: 25)),
      ];

      final started = events.whereType<RideStarted>().single;
      expect(started.firstFixes.map((fix) => fix.time.difference(t0).inSeconds), [0, 5, 10, 15, 25]);
    });
  });

  group('automatic stop', () {
    test('a stop shorter than 3 minutes, like a traffic signal, does not end the ride', () {
      final detector = RideDetector();
      feed(detector, riding(from: 0, to: 60));

      final atSignal = detector.onTick(t0.add(const Duration(seconds: 60 + 170)));
      final movingAgain = feed(detector, riding(from: 235, to: 240));

      expect(atSignal, isEmpty);
      expect(movingAgain, everyElement(isA<FixRecorded>()));
      expect(detector.phase, DetectorPhase.riding);
    });

    test('ends 3 minutes after the last moving fix, at that fix', () {
      final detector = RideDetector();
      feed(detector, riding(from: 0, to: 60));

      final events = detector.onTick(t0.add(const Duration(seconds: 60 + 180)));

      final ended = events.whereType<RideEnded>().single;
      expect(ended.endedAt, t0.add(const Duration(seconds: 60)));
      expect(ended.manual, isFalse);
      expect(detector.phase, DetectorPhase.waiting);
    });

    test('fixes while stopped are kept if the ride goes on', () {
      final detector = RideDetector();
      feed(detector, riding(from: 0, to: 60));

      final whileStopped = detector.onFix(standingStill(65, stoppedAt: 60));
      final movingAgain = feed(detector, riding(from: 120, to: 120));

      expect(whileStopped, isEmpty);
      expect(movingAgain.map((event) => (event as FixRecorded).fix.time.difference(t0).inSeconds), [65, 120]);
    });

    test('fixes while stopped are dropped if the ride ends', () {
      final detector = RideDetector();
      feed(detector, riding(from: 0, to: 60));
      detector.onFix(standingStill(65, stoppedAt: 60));

      final events = detector.onTick(t0.add(const Duration(seconds: 60 + 180)));

      expect(events, [isA<RideEnded>()]);
    });
  });

  group('Start and Stop buttons', () {
    test('a manual ride starts at once, and auto-stop waits for the first movement', () {
      final detector = RideDetector();

      final started = detector.startManually(t0).single as RideStarted;
      final atTheGate = detector.onTick(t0.add(const Duration(minutes: 10)));
      feed(detector, riding(from: 600, to: 610));
      final events = detector.onTick(t0.add(const Duration(seconds: 610 + 180)));

      expect(started.manual, isTrue);
      expect(started.firstFixes, isEmpty);
      expect(atTheGate, isEmpty);
      expect(events.whereType<RideEnded>().single.endedAt, t0.add(const Duration(seconds: 610)));
    });

    test('Stop keeps fixes held at a stop and ends the ride at the tap', () {
      final detector = RideDetector()..startManually(t0);
      feed(detector, riding(from: 0, to: 30));
      detector.onFix(standingStill(40, stoppedAt: 30));

      final events = detector.stopManually(t0.add(const Duration(seconds: 50)));

      expect((events.first as FixRecorded).fix.time, t0.add(const Duration(seconds: 40)));
      final ended = events.last as RideEnded;
      expect(ended.endedAt, t0.add(const Duration(seconds: 50)));
      expect(ended.manual, isTrue);
    });

    test('after Stop, auto-start waits until the phone has been still for 60 s', () {
      final detector = RideDetector()..startManually(t0);
      feed(detector, riding(from: 0, to: 30));
      detector.stopManually(t0.add(const Duration(seconds: 30)));

      final stillMoving = feed(detector, riding(from: 35, to: 90));
      detector.onTick(t0.add(const Duration(seconds: 95)));
      final tooSoon = feed(detector, riding(from: 100, to: 125));
      detector.onTick(t0.add(const Duration(seconds: 125 + 61)));
      final later = feed(detector, riding(from: 200, to: 220));

      expect(stillMoving, isEmpty);
      expect(tooSoon, isEmpty);
      expect(later.whereType<RideStarted>(), hasLength(1));
    });

    test('Start during a ride and Stop while waiting do nothing', () {
      final detector = RideDetector();

      expect(detector.stopManually(t0), isEmpty);
      detector.startManually(t0);
      expect(detector.startManually(t0.add(const Duration(seconds: 5))), isEmpty);
    });
  });

  test('a resumed ride still stops automatically', () {
    final detector = RideDetector()..resumeRide(manual: false, lastMovingAt: t0);

    final events = detector.onTick(t0.add(const Duration(minutes: 3)));

    expect(events.whereType<RideEnded>().single.endedAt, t0);
  });

  test('reports when the movement being checked began, for the countdown on screen', () {
    final detector = RideDetector();
    expect(detector.movingSince, isNull);

    feed(detector, riding(from: 0, to: 10));
    expect(detector.phase, DetectorPhase.maybeMoving);
    expect(detector.movingSince, t0);

    feed(detector, riding(from: 15, to: 20));
    expect(detector.phase, DetectorPhase.riding);
    expect(detector.movingSince, isNull);
  });
}
