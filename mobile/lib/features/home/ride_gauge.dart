import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/tracking/ride_detector.dart';
import 'package:ride_tracking_app/features/tracking/tracking_cubit.dart';

/// The speed the gauge's scale reaches while riding.
const double _gaugeMaxKmh = 40;

/// The scale runs 270° clockwise from the 7:30 position, open at the bottom like a speedometer.
const double _startAngle = math.pi * 3 / 4;
const double _sweep = math.pi * 3 / 2;

/// The home screen's centrepiece. One scale, three jobs:
/// waiting – the scale breathes slowly in sign blue, to show tracking is on;
/// detecting – it fills in amber over the 20 s a ride takes to confirm;
/// riding – it shows the current speed in green, with ride time and distance inside.
class RideGauge extends StatefulWidget {
  const RideGauge({super.key, required this.state, required this.diameter});

  final TrackingState state;
  final double diameter;

  @override
  State<RideGauge> createState() => _RideGaugeState();
}

class _RideGaugeState extends State<RideGauge> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
    value: 1,
  );
  late final AnimationController _countdown = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(RideGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.state;
    final now = widget.state;
    if (before.phase != now.phase ||
        before.movingSince != now.movingSince ||
        before.starting != now.starting ||
        before.problem != now.problem) {
      _syncAnimations();
    }
  }

  void _syncAnimations() {
    final state = widget.state;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_isLiveWaiting(state) && !reduceMotion) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse
        ..stop()
        ..value = 1;
    }

    final movingSince = state.movingSince;
    if (state.phase == DetectorPhase.maybeMoving && movingSince != null) {
      final total = state.startAfter;
      final elapsed = DateTime.now().toUtc().difference(movingSince);
      _countdown
        ..duration = total
        ..value = (elapsed.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
        ..forward();
    } else {
      _countdown
        ..stop()
        ..value = 0;
    }
  }

  /// Not tracking yet, or can't: the scale is drawn empty and grey.
  static bool _isInactive(TrackingState state) => !state.riding && (state.starting || state.problem != null);

  static bool _isLiveWaiting(TrackingState state) => !_isInactive(state) && state.phase == DetectorPhase.waiting;

  @override
  void dispose() {
    _pulse.dispose();
    _countdown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final colors = context.rideColors;
    final theme = Theme.of(context);
    final diameter = widget.diameter;
    final color = _isInactive(state)
        ? colors.track
        : switch (state.phase) {
            DetectorPhase.waiting => colors.waiting,
            DetectorPhase.maybeMoving => colors.detecting,
            DetectorPhase.riding => colors.riding,
          };
    final speed = state.speedKmh;
    final speedFraction = ((speed ?? 0) / _gaugeMaxKmh).clamp(0.0, 1.0);

    return SizedBox.square(
      dimension: diameter,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: color),
              duration: const Duration(milliseconds: 450),
              builder: (context, animatedColor, _) => TweenAnimationBuilder<double>(
                tween: Tween<double>(end: state.riding ? speedFraction : 0),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (context, animatedSpeed, _) => AnimatedBuilder(
                  animation: Listenable.merge([_pulse, _countdown]),
                  builder: (context, _) => CustomPaint(
                    painter: _GaugePainter(
                      color: animatedColor ?? color,
                      track: colors.track,
                      tickColor: colors.muted.withValues(alpha: 0.5),
                      fill: state.phase == DetectorPhase.maybeMoving ? _countdown.value : animatedSpeed,
                      pulse: _isLiveWaiting(state) ? _pulse.value : null,
                      ticks: state.riding,
                      strokeWidth: diameter * 0.055,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(diameter * 0.17),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1).animate(animation),
                  child: child,
                ),
              ),
              child: FittedBox(
                key: ValueKey(_contentKey(state)),
                fit: BoxFit.scaleDown,
                child: _content(context, state, color),
              ),
            ),
          ),
          Positioned(
            bottom: diameter * 0.04,
            child: AnimatedOpacity(
              opacity: state.riding ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: Text(
                speed == null ? '– km/h' : formatSpeed(speed),
                style: theme.textTheme.titleMedium?.copyWith(color: colors.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _contentKey(TrackingState state) {
    if (state.riding) return 'riding';
    if (state.starting) return 'starting';
    if (state.problem != null) return 'problem';
    return state.phase.name;
  }

  Widget _content(BuildContext context, TrackingState state, Color color) {
    final theme = Theme.of(context);
    final colors = context.rideColors;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.muted);
    final big = theme.textTheme.displayMedium?.copyWith(fontSize: widget.diameter * 0.2);
    final textWidth = widget.diameter * 0.62;

    if (!state.riding && state.starting) {
      return Text('Getting ready', style: theme.textTheme.titleMedium);
    }
    if (!state.riding && state.problem != null) {
      return SizedBox(
        width: textWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.location_off, size: 40, color: colors.muted),
            const SizedBox(height: 8),
            Text('Location is needed to record rides', textAlign: TextAlign.center, style: muted),
          ],
        ),
      );
    }

    switch (state.phase) {
      case DetectorPhase.waiting:
        return SizedBox(
          width: textWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pedal_bike, size: 48, color: color),
              const SizedBox(height: 10),
              Text('Waiting for a ride', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text('Start riding and recording begins on its own', textAlign: TextAlign.center, style: muted),
            ],
          ),
        );
      case DetectorPhase.maybeMoving:
        return SizedBox(
          width: textWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _countdown,
                builder: (context, _) {
                  // Holds at 1 until the next fix confirms the ride.
                  final remaining = math.max(1, ((1 - _countdown.value) * state.startAfter.inSeconds).ceil());
                  return Text('$remaining', style: big?.copyWith(color: color));
                },
              ),
              const SizedBox(height: 6),
              Text('Movement detected', style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text('Keep going to start recording', textAlign: TextAlign.center, style: muted),
            ],
          ),
        );
      case DetectorPhase.riding:
        final startedAt = state.rideStartedAt;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (startedAt != null) ElapsedText(since: startedAt, style: big) else Text('00:00', style: big),
            const SizedBox(height: 8),
            Text(formatDistance(state.distanceM), style: theme.textTheme.titleLarge),
          ],
        );
    }
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({
    required this.color,
    required this.track,
    required this.tickColor,
    required this.fill,
    required this.pulse,
    required this.ticks,
    required this.strokeWidth,
  });

  final Color color;
  final Color track;
  final Color tickColor;

  /// How much of the scale is filled, 0 to 1.
  final double fill;

  /// The breathing phase while waiting, or null when not waiting.
  final double? pulse;

  /// Marks every 10 km/h while riding.
  final bool ticks;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final arc = Rect.fromCircle(center: center, radius: radius);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final pulse = this.pulse;
    if (pulse != null) {
      canvas.drawArc(arc, _startAngle, _sweep, false, stroke..color = color.withValues(alpha: 0.3 + 0.5 * pulse));
      return;
    }

    canvas.drawArc(arc, _startAngle, _sweep, false, stroke..color = track);
    if (fill > 0.001) {
      canvas.drawArc(arc, _startAngle, _sweep * fill, false, stroke..color = color);
    }
    if (ticks) {
      final tick = Paint()
        ..color = tickColor
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i <= 4; i++) {
        final angle = _startAngle + _sweep * i / 4;
        final direction = Offset(math.cos(angle), math.sin(angle));
        canvas.drawLine(
          center + direction * (radius - strokeWidth * 1.7),
          center + direction * (radius - strokeWidth * 1.1),
          tick,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GaugePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.track != track ||
      oldDelegate.tickColor != tickColor ||
      oldDelegate.fill != fill ||
      oldDelegate.pulse != pulse ||
      oldDelegate.ticks != ticks ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// Time since [since], updated every second.
class ElapsedText extends StatefulWidget {
  const ElapsedText({super.key, required this.since, this.style});

  final DateTime since;
  final TextStyle? style;

  @override
  State<ElapsedText> createState() => _ElapsedTextState();
}

class _ElapsedTextState extends State<ElapsedText> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = DateTime.now().toUtc().difference(widget.since);
    return Text(formatDuration(elapsed.isNegative ? Duration.zero : elapsed), style: widget.style);
  }
}
