import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/dependencies.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/features/auth/auth_cubit.dart';
import 'package:ride_tracking_app/features/history/history_screen.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/sync/sync_cubit.dart';
import 'package:ride_tracking_app/features/tracking/ride_detector.dart';
import 'package:ride_tracking_app/features/tracking/tracking_cubit.dart';

enum _MenuAction { uploadNow, signOut }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The rider may have changed location settings while away.
      context.read<TrackingCubit>().refreshLocation();
      context.read<SyncCubit>().syncNow();
    }
  }

  Future<void> _signOut() async {
    final sync = context.read<SyncCubit>();
    final tracking = context.read<TrackingCubit>();
    final auth = context.read<AuthCubit>();

    if (!sync.state.backlog.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Rides not uploaded yet'),
          content: const Text(
            'Some ride data is still only on this phone. Connect to the internet and wait for the upload '
            'to finish before signing out, or it will be lost.',
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Ride tracking stops until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Sign out')),
        ],
      ),
    );
    if (confirmed != true) return;
    await tracking.shutdown();
    await getIt<RideStore>().clear();
    await auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ride Tracker'),
        actions: [
          IconButton(
            tooltip: 'Ride history',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
            ),
          ),
          PopupMenuButton<_MenuAction>(
            onSelected: (action) {
              switch (action) {
                case _MenuAction.uploadNow:
                  context.read<SyncCubit>().syncNow();
                case _MenuAction.signOut:
                  _signOut();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: _MenuAction.uploadNow, child: Text('Upload now')),
              PopupMenuItem(value: _MenuAction.signOut, child: Text('Sign out')),
            ],
          ),
        ],
      ),
      body: BlocBuilder<TrackingCubit, TrackingState>(
        builder: (context, tracking) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (tracking.problem != null) ...[
              _LocationProblemCard(problem: tracking.problem!),
              const SizedBox(height: 12),
            ] else if (!tracking.starting && !tracking.preciseLocation) ...[
              const _NoticeCard(
                icon: Icons.gps_not_fixed,
                text: 'Precise location is off, so rides may be recorded inaccurately. '
                    'Turn on Precise Location for this app in Settings.',
              ),
              const SizedBox(height: 12),
            ],
            _RideCard(state: tracking),
            const SizedBox(height: 16),
            _RideButton(state: tracking),
            const SizedBox(height: 16),
            const _SyncCard(),
          ],
        ),
      ),
    );
  }
}

class _RideCard extends StatelessWidget {
  const _RideCard({required this.state});

  final TrackingState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (IconData icon, String title, String detail) = switch (state.phase) {
      _ when state.starting => (Icons.hourglass_empty, 'Getting ready', 'Checking location access.'),
      DetectorPhase.waiting => (
          Icons.pedal_bike,
          'Waiting for a ride',
          'Start riding and the ride is recorded on its own, or tap Start ride.',
        ),
      DetectorPhase.maybeMoving => (
          Icons.directions_bike,
          'Movement detected',
          'A ride starts after 20 seconds of riding.',
        ),
      DetectorPhase.riding => (
          Icons.directions_bike,
          'Riding',
          state.manualRide
              ? 'Started with the button. Tap Stop ride when you finish.'
              : 'Started automatically. It stops after 3 minutes without moving.',
        ),
    };
    final startedAt = state.rideStartedAt;
    final speed = state.speedKmh;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 32, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: theme.textTheme.headlineSmall)),
              ],
            ),
            const SizedBox(height: 8),
            Text(detail, style: theme.textTheme.bodyMedium),
            if (state.riding && startedAt != null) ...[
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(child: _Stat(label: 'Time', child: _ElapsedText(since: startedAt))),
                  Expanded(child: _Stat(label: 'Distance', child: Text(formatDistance(state.distanceM)))),
                  Expanded(
                    child: _Stat(
                      label: 'Speed',
                      child: Text(speed == null ? '–' : '${speed.toStringAsFixed(1)} km/h'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        DefaultTextStyle.merge(style: theme.textTheme.titleLarge, child: child),
      ],
    );
  }
}

/// Time since [since], updated every second.
class _ElapsedText extends StatefulWidget {
  const _ElapsedText({required this.since});

  final DateTime since;

  @override
  State<_ElapsedText> createState() => _ElapsedTextState();
}

class _ElapsedTextState extends State<_ElapsedText> {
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
    return Text(formatDuration(elapsed.isNegative ? Duration.zero : elapsed));
  }
}

class _RideButton extends StatelessWidget {
  const _RideButton({required this.state});

  final TrackingState state;

  @override
  Widget build(BuildContext context) {
    final tracking = context.read<TrackingCubit>();
    final colors = Theme.of(context).colorScheme;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        backgroundColor: state.riding ? colors.error : null,
        foregroundColor: state.riding ? colors.onError : null,
      ),
      onPressed: state.canPressButton ? (state.riding ? tracking.stopRide : tracking.startRide) : null,
      icon: Icon(state.riding ? Icons.stop : Icons.play_arrow),
      label: Text(state.riding ? 'Stop ride' : 'Start ride'),
    );
  }
}

class _LocationProblemCard extends StatelessWidget {
  const _LocationProblemCard({required this.problem});

  final LocationProblem problem;

  @override
  Widget build(BuildContext context) {
    final tracking = context.read<TrackingCubit>();
    final (String text, String action, VoidCallback onPressed) = switch (problem) {
      LocationProblem.permissionNeeded => (
          'Ride Tracker needs your location to detect and record rides, including when the phone is in your pocket.',
          'Allow location',
          tracking.requestPermission,
        ),
      LocationProblem.permissionDeniedForever => (
          'Location access is turned off for Ride Tracker. Turn it on in Settings to record rides.',
          'Open Settings',
          tracking.openSettings,
        ),
      LocationProblem.serviceOff => (
          'Location services are off. Turn them on to record rides.',
          'Turn on location',
          tracking.openSettings,
        ),
    };
    return _NoticeCard(
      icon: Icons.location_off,
      text: text,
      action: FilledButton.tonal(onPressed: onPressed, child: Text(action)),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: colors.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: TextStyle(color: colors.onSecondaryContainer))),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: action),
            ],
          ],
        ),
      ),
    );
  }
}

class _SyncCard extends StatelessWidget {
  const _SyncCard();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SyncCubit, SyncState>(
      builder: (context, sync) {
        final backlog = sync.backlog;
        final String title;
        if (backlog.isEmpty) {
          title = 'All rides uploaded';
        } else if (backlog.points > 0) {
          title = '${backlog.points} ${backlog.points == 1 ? 'point' : 'points'} waiting to upload';
        } else {
          title = '${backlog.rides} ${backlog.rides == 1 ? 'ride' : 'rides'} waiting to upload';
        }
        final lastSyncedAt = sync.lastSyncedAt;
        final String? subtitle = !sync.online
            ? "You're offline. Rides are saved on this phone and upload when you're back online."
            : sync.problem ?? (lastSyncedAt == null ? null : 'Last upload ${formatDateTime(lastSyncedAt)}');

        return Card(
          child: ListTile(
            leading: Icon(
              !sync.online
                  ? Icons.cloud_off
                  : backlog.isEmpty
                      ? Icons.cloud_done
                      : Icons.cloud_upload,
            ),
            title: Text(title),
            subtitle: subtitle == null ? null : Text(subtitle),
            trailing: sync.syncing
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : IconButton(
                    tooltip: 'Upload now',
                    icon: const Icon(Icons.sync),
                    onPressed: context.read<SyncCubit>().syncNow,
                  ),
          ),
        );
      },
    );
  }
}
