import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/dependencies.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';

/// Rides recorded on this phone, with whether each has reached the server.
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
    final rides = _rides;
    return Scaffold(
      appBar: AppBar(title: const Text('Ride history')),
      body: rides == null
          ? const Center(child: CircularProgressIndicator())
          : rides.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No rides yet. Start riding, or tap Start ride.', textAlign: TextAlign.center),
                  ),
                )
              : ListView.separated(
                  itemCount: rides.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) => _RideTile(ride: rides[index]),
                ),
    );
  }
}

class _RideTile extends StatelessWidget {
  const _RideTile({required this.ride});

  final LocalRide ride;

  @override
  Widget build(BuildContext context) {
    final duration = ride.duration;
    final started = ride.startMode == RideStartMode.manual ? 'Manual' : 'Automatic';
    final details = [
      if (duration != null) formatDuration(duration),
      formatDistance(ride.distanceM),
      started,
    ].join(' · ');
    final (String label, IconData icon) = switch (ride) {
      LocalRide(isActive: true) => ('Recording', Icons.fiber_manual_record),
      LocalRide(rejected: true) => ('Not accepted', Icons.error_outline),
      LocalRide(completionSynced: true) => ('Uploaded', Icons.cloud_done),
      _ => ('Waiting to upload', Icons.cloud_upload),
    };
    return ListTile(
      leading: Icon(ride.startMode == RideStartMode.manual ? Icons.touch_app : Icons.directions_bike),
      title: Text(formatDateTime(ride.startedAt)),
      subtitle: Text(details),
      trailing: Chip(avatar: Icon(icon, size: 16), label: Text(label), visualDensity: VisualDensity.compact),
    );
  }
}
