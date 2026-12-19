import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/dependencies.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';

/// Places a route's coordinates inside [size], north up, keeping its shape.
/// A flat projection is accurate enough at the scale of one ride.
List<Offset> fitRoute(List<GpsFix> fixes, Size size, {double padding = 8}) {
  if (fixes.isEmpty) return const [];
  final meanLat = fixes.fold<double>(0, (sum, fix) => sum + fix.latitude) / fixes.length;
  final xScale = math.cos(meanLat * math.pi / 180);
  final xs = [for (final fix in fixes) fix.longitude * xScale];
  final ys = [for (final fix in fixes) -fix.latitude];
  final minX = xs.reduce(math.min);
  final maxX = xs.reduce(math.max);
  final minY = ys.reduce(math.min);
  final maxY = ys.reduce(math.max);
  final width = math.max(size.width - 2 * padding, 1.0);
  final height = math.max(size.height - 2 * padding, 1.0);
  final scale = math.min(width / math.max(maxX - minX, 1e-9), height / math.max(maxY - minY, 1e-9));
  final left = (size.width - (maxX - minX) * scale) / 2;
  final top = (size.height - (maxY - minY) * scale) / 2;
  return [
    for (var i = 0; i < xs.length; i++) Offset(left + (xs[i] - minX) * scale, top + (ys[i] - minY) * scale),
  ];
}

String routeHeroTag(String rideId) => 'route-$rideId';

/// Keeps the points of finished rides, so a route redraws instantly (including
/// during the hero flight from the history list to the ride's page).
abstract final class RouteCache {
  static final Map<String, List<GpsFix>> _finished = {};

  static List<GpsFix>? peek(String rideId) => _finished[rideId];

  static Future<List<GpsFix>> load(LocalRide ride) async {
    final cached = _finished[ride.id];
    if (cached != null) return cached;
    final fixes = await getIt<RideStore>().fixesForRide(ride.id);
    if (!ride.isActive) _finished[ride.id] = fixes;
    return fixes;
  }
}

/// A ride's route drawn as a line, green at the start and red at the end.
class RouteView extends StatefulWidget {
  const RouteView({
    super.key,
    required this.ride,
    this.strokeWidth = 3,
    this.markerRadius = 4,
    this.borderRadius = 12,
  });

  final LocalRide ride;
  final double strokeWidth;
  final double markerRadius;
  final double borderRadius;

  @override
  State<RouteView> createState() => _RouteViewState();
}

class _RouteViewState extends State<RouteView> {
  late Future<List<GpsFix>> _fixes = RouteCache.load(widget.ride);

  @override
  void didUpdateWidget(RouteView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ride != widget.ride) _fixes = RouteCache.load(widget.ride);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.rideColors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: ColoredBox(
        color: colors.track.withValues(alpha: 0.55),
        child: FutureBuilder<List<GpsFix>>(
          future: _fixes,
          initialData: RouteCache.peek(widget.ride.id),
          builder: (context, snapshot) => CustomPaint(
            painter: RoutePainter(
              fixes: snapshot.data ?? const [],
              line: colors.waiting,
              start: colors.riding,
              end: colors.stop,
              halo: Theme.of(context).colorScheme.surface,
              strokeWidth: widget.strokeWidth,
              markerRadius: widget.markerRadius,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class RoutePainter extends CustomPainter {
  const RoutePainter({
    required this.fixes,
    required this.line,
    required this.start,
    required this.end,
    required this.halo,
    required this.strokeWidth,
    required this.markerRadius,
  });

  final List<GpsFix> fixes;
  final Color line;
  final Color start;
  final Color end;

  /// Ring around the markers so they stand out from the line.
  final Color halo;
  final double strokeWidth;
  final double markerRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (fixes.isEmpty) return;
    final points = fitRoute(fixes, size, padding: markerRadius + strokeWidth + 6);
    if (points.length > 1) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = line,
      );
    }
    _marker(canvas, points.first, start);
    if (points.length > 1) _marker(canvas, points.last, end);
  }

  void _marker(Canvas canvas, Offset at, Color color) {
    canvas.drawCircle(at, markerRadius + 2, Paint()..color = halo);
    canvas.drawCircle(at, markerRadius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(RoutePainter oldDelegate) =>
      !identical(oldDelegate.fixes, fixes) ||
      oldDelegate.line != line ||
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.halo != halo ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.markerRadius != markerRadius;
}
