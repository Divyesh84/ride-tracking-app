import 'package:ride_tracking_app/features/rides/geo.dart';
import 'package:ride_tracking_app/features/rides/models.dart';

/// Where the detector is in deciding whether the phone is on a ride.
enum DetectorPhase { waiting, maybeMoving, riding }

class DetectorConfig {
  const DetectorConfig({
    this.startSpeedMps = 10 / 3.6,
    this.startAfter = const Duration(seconds: 20),
    this.stopSpeedMps = 3 / 3.6,
    this.stopAfter = const Duration(minutes: 3),
    this.maxAccuracyM = 30,
    this.maxPlausibleSpeedMps = 150 / 3.6,
    this.stillAfterManualStop = const Duration(seconds: 60),
  });

  /// A ride starts after moving at least this fast ...
  final double startSpeedMps;

  /// ... for this long.
  final Duration startAfter;

  /// Slower than this counts as stopped.
  final double stopSpeedMps;

  /// A ride ends after being stopped this long (long enough for a traffic signal).
  final Duration stopAfter;

  /// Fixes less accurate than this are ignored.
  final double maxAccuracyM;

  /// A fix implying a faster jump than this is a GPS glitch.
  final double maxPlausibleSpeedMps;

  /// After a manual stop, auto-start waits until the phone has been still this long.
  final Duration stillAfterManualStop;
}

/// Something the app has to act on.
sealed class RideEvent {
  const RideEvent();
}

/// A ride began. [firstFixes] were seen before the start was certain and belong to the ride.
final class RideStarted extends RideEvent {
  const RideStarted({required this.startedAt, required this.manual, required this.firstFixes});

  final DateTime startedAt;
  final bool manual;
  final List<GpsFix> firstFixes;
}

/// A fix that belongs to the current ride.
final class FixRecorded extends RideEvent {
  const FixRecorded(this.fix);

  final GpsFix fix;
}

/// The current ride ended at [endedAt].
final class RideEnded extends RideEvent {
  const RideEnded({required this.endedAt, required this.manual});

  final DateTime endedAt;
  final bool manual;
}

/// Decides when rides start and stop from GPS fixes, clock ticks and the
/// Start/Stop button. It has no I/O, so every rule is unit-tested.
class RideDetector {
  RideDetector({this.config = const DetectorConfig()});

  final DetectorConfig config;

  DetectorPhase _phase = DetectorPhase.waiting;
  bool _manualRide = false;
  GpsFix? _lastGoodFix;
  final List<GpsFix> _candidateFixes = [];

  /// Slow fixes during a ride, held until we know whether the ride goes on.
  final List<GpsFix> _heldFixes = [];

  /// Time of the last moving fix in a ride. Null means auto-stop isn't armed yet.
  DateTime? _lastMovingAt;

  bool _autoStartSuppressed = false;
  DateTime? _lastMovementSeenAt;

  DetectorPhase get phase => _phase;

  bool get isManualRide => _phase == DetectorPhase.riding && _manualRide;

  /// When the movement that may become a ride began; null unless [phase] is maybeMoving.
  DateTime? get movingSince =>
      _phase == DetectorPhase.maybeMoving && _candidateFixes.isNotEmpty ? _candidateFixes.first.time : null;

  /// Handles a fix from the location stream.
  List<RideEvent> onFix(GpsFix fix) {
    final speed = _acceptedSpeed(fix);
    if (speed == null) return const [];
    switch (_phase) {
      case DetectorPhase.waiting:
        return _whileWaiting(fix, speed);
      case DetectorPhase.maybeMoving:
        return _whileMaybeMoving(fix, speed);
      case DetectorPhase.riding:
        return _whileRiding(fix, speed);
    }
  }

  /// Handles the passage of time; call every few seconds.
  List<RideEvent> onTick(DateTime now) {
    switch (_phase) {
      case DetectorPhase.waiting:
        final lastMovement = _lastMovementSeenAt;
        if (_autoStartSuppressed &&
            (lastMovement == null || now.difference(lastMovement) >= config.stillAfterManualStop)) {
          _autoStartSuppressed = false;
        }
        return const [];
      case DetectorPhase.maybeMoving:
        // No fast fix for a while: the movement didn't last.
        if (now.difference(_candidateFixes.last.time) > config.startAfter) {
          _phase = DetectorPhase.waiting;
          _candidateFixes.clear();
        }
        return const [];
      case DetectorPhase.riding:
        final lastMovingAt = _lastMovingAt;
        if (lastMovingAt != null && now.difference(lastMovingAt) >= config.stopAfter) {
          _heldFixes.clear(); // fixes after the last movement aren't part of the ride
          return _endRide(endedAt: lastMovingAt, manual: false);
        }
        return const [];
    }
  }

  /// The Start button.
  List<RideEvent> startManually(DateTime now) {
    if (_phase == DetectorPhase.riding) return const [];
    _candidateFixes.clear();
    _autoStartSuppressed = false;
    return _startRide(startedAt: now, manual: true, firstFixes: const [], lastMovingAt: null);
  }

  /// The Stop button.
  List<RideEvent> stopManually(DateTime now) {
    if (_phase != DetectorPhase.riding) return const [];
    final events = <RideEvent>[for (final fix in _heldFixes) FixRecorded(fix)];
    _heldFixes.clear();
    _autoStartSuppressed = true;
    _lastMovementSeenAt = now;
    return events..addAll(_endRide(endedAt: now, manual: true));
  }

  /// Continues a ride that was in progress when the app was closed.
  void resumeRide({required bool manual, DateTime? lastMovingAt}) {
    _phase = DetectorPhase.riding;
    _manualRide = manual;
    _lastMovingAt = lastMovingAt;
    _heldFixes.clear();
    _candidateFixes.clear();
  }

  /// Returns the speed to judge this fix by, or null to ignore the fix.
  double? _acceptedSpeed(GpsFix fix) {
    if (fix.accuracyM > config.maxAccuracyM) return null;
    final previous = _lastGoodFix;
    double? impliedSpeed;
    if (previous != null) {
      final seconds = fix.time.difference(previous.time).inMilliseconds / 1000;
      if (seconds <= 0) return null; // duplicate or out of order
      final metres = distanceMetres(previous.latitude, previous.longitude, fix.latitude, fix.longitude);
      impliedSpeed = metres / seconds;
      if (impliedSpeed > config.maxPlausibleSpeedMps) return null; // a GPS jump
    }
    _lastGoodFix = fix;
    final reported = fix.speedMps;
    if (reported != null && reported > 0 && reported <= config.maxPlausibleSpeedMps) return reported;
    return impliedSpeed ?? 0;
  }

  List<RideEvent> _whileWaiting(GpsFix fix, double speed) {
    if (speed > config.stopSpeedMps) _lastMovementSeenAt = fix.time;
    if (_autoStartSuppressed) return const [];
    if (speed >= config.startSpeedMps) {
      _phase = DetectorPhase.maybeMoving;
      _candidateFixes
        ..clear()
        ..add(fix);
    }
    return const [];
  }

  List<RideEvent> _whileMaybeMoving(GpsFix fix, double speed) {
    if (speed < config.startSpeedMps) {
      _phase = DetectorPhase.waiting;
      _candidateFixes.clear();
      return const [];
    }
    _candidateFixes.add(fix);
    final first = _candidateFixes.first;
    if (fix.time.difference(first.time) < config.startAfter) return const [];
    final firstFixes = List<GpsFix>.of(_candidateFixes);
    _candidateFixes.clear();
    return _startRide(startedAt: first.time, manual: false, firstFixes: firstFixes, lastMovingAt: fix.time);
  }

  List<RideEvent> _whileRiding(GpsFix fix, double speed) {
    if (speed <= config.stopSpeedMps) {
      _heldFixes.add(fix);
      return const [];
    }
    _lastMovingAt = fix.time;
    final events = <RideEvent>[for (final held in _heldFixes) FixRecorded(held), FixRecorded(fix)];
    _heldFixes.clear();
    return events;
  }

  List<RideEvent> _startRide({
    required DateTime startedAt,
    required bool manual,
    required List<GpsFix> firstFixes,
    required DateTime? lastMovingAt,
  }) {
    _phase = DetectorPhase.riding;
    _manualRide = manual;
    _lastMovingAt = lastMovingAt;
    _heldFixes.clear();
    return [RideStarted(startedAt: startedAt, manual: manual, firstFixes: firstFixes)];
  }

  List<RideEvent> _endRide({required DateTime endedAt, required bool manual}) {
    _phase = DetectorPhase.waiting;
    _manualRide = false;
    _lastMovingAt = null;
    return [RideEnded(endedAt: endedAt, manual: manual)];
  }
}
