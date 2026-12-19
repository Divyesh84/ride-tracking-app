import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/history/history_screen.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/route_view.dart';

/// One ride: its route and the numbers that matter.
class RideDetailScreen extends StatelessWidget {
  const RideDetailScreen({super.key, required this.ride});

  final LocalRide ride;

  @override
  Widget build(BuildContext context) {
    final colors = context.rideColors;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('${formatDay(ride.startedAt)}, ${formatTime(ride.startedAt)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Hero(
            tag: routeHeroTag(ride.id),
            child: AspectRatio(
              aspectRatio: 1,
              child: RouteView(ride: ride, strokeWidth: 4, markerRadius: 6, borderRadius: 20),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Green marks where the ride started, red where it ended.',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.muted),
          ),
          const SizedBox(height: 24),
          _Stats(ride: ride),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.ride});

  final LocalRide ride;

  @override
  Widget build(BuildContext context) {
    final colors = context.rideColors;
    final duration = ride.duration;
    final endedAt = ride.endedAt;
    final hours = duration == null ? 0 : duration.inSeconds / 3600;
    final upload = uploadStatus(ride, colors);
    final stats = <(String, String)>[
      ('Distance', formatDistance(ride.distanceM)),
      ('Duration', duration == null ? 'Still recording' : formatDuration(duration)),
      ('Average speed', hours > 0 ? formatSpeed(ride.distanceM / 1000 / hours) : '–'),
      ('Started', '${formatTime(ride.startedAt)}, ${ride.startMode == RideStartMode.manual ? 'with Start ride' : 'automatically'}'),
      if (endedAt != null) ('Ended', '${formatTime(endedAt)}, ${_endedHow(ride.endMode)}'),
      ('Upload', upload.label),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columnWidth = (constraints.maxWidth - 16) / 2;
        return Wrap(
          spacing: 16,
          runSpacing: 20,
          children: [
            for (final (label, value) in stats)
              SizedBox(width: columnWidth, child: _Stat(label: label, value: value)),
          ],
        );
      },
    );
  }

  static String _endedHow(RideEndMode? mode) => switch (mode) {
        RideEndMode.manual => 'with Stop',
        RideEndMode.auto => 'after 3 minutes stopped',
        RideEndMode.recovered => 'closed when the app reopened',
        null => 'not recorded',
      };
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: context.rideColors.muted)),
        const SizedBox(height: 2),
        Text(value, style: theme.textTheme.titleMedium),
      ],
    );
  }
}
