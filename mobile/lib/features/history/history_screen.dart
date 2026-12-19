import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/dependencies.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/history/ride_detail_screen.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/rides/route_view.dart';

/// Rides recorded on this phone, by day, with whether each has reached the server.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final RideStore _store = getIt<RideStore>();
  StreamSubscription<void>? _changes;
  List<LocalRide>? _rides;

  @override
  void initState() {
    super.initState();
    _load();
    _changes = _store.changes.listen((_) => _load());
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rides = await _store.allRides();
    if (mounted) setState(() => _rides = rides);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ride history')),
      body: switch (_rides) {
        null => const Center(child: CircularProgressIndicator()),
        [] => const _Empty(),
        final List<LocalRide> rides => _RideList(rides: rides),
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final colors = context.rideColors;
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route, size: 56, color: colors.track),
            const SizedBox(height: 16),
            Text('No rides yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Ride for 20 seconds with the app open and it starts recording on its own, or tap Start ride.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _RideList extends StatelessWidget {
  const _RideList({required this.rides});

  /// Newest first.
  final List<LocalRide> rides;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.rideColors;
    final now = DateTime.now();
    final weekAgo = now.toUtc().subtract(const Duration(days: 7));
    final recent = rides.where((ride) => ride.startedAt.isAfter(weekAgo)).toList();
    final recentKm = recent.fold<double>(0, (sum, ride) => sum + ride.distanceM);

    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Text(
          recent.isEmpty
              ? 'No rides in the last 7 days.'
              : '${recent.length} ${recent.length == 1 ? 'ride' : 'rides'} in the last 7 days, '
                  '${formatDistance(recentKm)} in all.',
          style: theme.textTheme.bodyMedium?.copyWith(color: colors.muted),
        ),
      ),
    ];
    String? day;
    for (final ride in rides) {
      final rideDay = formatDay(ride.startedAt, now: now);
      if (rideDay != day) {
        day = rideDay;
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
            child: Text(rideDay, style: theme.textTheme.headlineSmall),
          ),
        );
      }
      children.add(_RideRow(ride: ride));
    }
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: children);
  }
}

class _RideRow extends StatelessWidget {
  const _RideRow({required this.ride});

  final LocalRide ride;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.rideColors;
    final endedAt = ride.endedAt;
    final duration = ride.duration;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: colors.muted);

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => RideDetailScreen(ride: ride)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Hero(
              tag: routeHeroTag(ride.id),
              child: SizedBox.square(dimension: 64, child: RouteView(ride: ride, strokeWidth: 2, markerRadius: 3)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatTime(ride.startedAt)} – ${endedAt == null ? 'now' : formatTime(endedAt)}',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 14,
                    children: [
                      Text(formatDistance(ride.distanceM), style: muted),
                      if (duration != null) Text(formatDuration(duration), style: muted),
                      if (ride.startMode == RideStartMode.manual) Text('Manual', style: muted),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            UploadBadge(ride: ride),
          ],
        ),
      ),
    );
  }
}

/// Where a ride stands with the server.
({String label, IconData icon, Color color}) uploadStatus(LocalRide ride, RideColors colors) => switch (ride) {
      LocalRide(isActive: true) => (label: 'Recording', icon: Icons.fiber_manual_record, color: colors.riding),
      LocalRide(rejected: true) => (label: 'Not accepted', icon: Icons.error_outline, color: colors.stop),
      LocalRide(completionSynced: true) => (label: 'Uploaded', icon: Icons.cloud_done_outlined, color: colors.muted),
      _ => (label: 'Waiting', icon: Icons.cloud_upload_outlined, color: colors.detecting),
    };

class UploadBadge extends StatelessWidget {
  const UploadBadge({super.key, required this.ride});

  final LocalRide ride;

  @override
  Widget build(BuildContext context) {
    final status = uploadStatus(ride, context.rideColors);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(status.icon, size: 16, color: status.color),
        const SizedBox(width: 4),
        Text(status.label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: status.color)),
      ],
    );
  }
}
