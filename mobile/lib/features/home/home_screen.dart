import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/dependencies.dart';
import 'package:ride_tracking_app/core/format.dart';
import 'package:ride_tracking_app/core/haptics.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/auth/auth_cubit.dart';
import 'package:ride_tracking_app/features/history/history_screen.dart';
import 'package:ride_tracking_app/features/home/hold_button.dart';
import 'package:ride_tracking_app/features/home/ride_gauge.dart';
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
  late DetectorPhase _lastPhase;

  /// Set when the rider holds Stop, so the end of that ride doesn't vibrate twice.
  bool _stoppedByRider = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastPhase = context.read<TrackingCubit>().state.phase;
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

  /// Vibrates when the app changes ride state on its own. Changes the rider
  /// caused with a button already vibrated when the button was used.
  void _onPhaseChanged(BuildContext context, TrackingState state) {
    final previous = _lastPhase;
    _lastPhase = state.phase;
    // A ride picked up again at launch isn't news.
    if (state.starting) return;
    if (state.phase == DetectorPhase.riding && previous != DetectorPhase.riding) {
      if (!state.manualRide) RideHaptics.rideDetected();
    } else if (previous == DetectorPhase.riding) {
      if (!_stoppedByRider) RideHaptics.rideEndedAutomatically();
      _stoppedByRider = false;
    } else if (state.phase == DetectorPhase.maybeMoving) {
      RideHaptics.movementSeen();
    }
  }

  void _stopRide() {
    _stoppedByRider = true;
    context.read<TrackingCubit>().stopRide();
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
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Sign out')),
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
    return BlocListener<TrackingCubit, TrackingState>(
      listenWhen: (previous, current) => previous.phase != current.phase,
      listener: _onPhaseChanged,
      child: Scaffold(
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
          builder: (context, tracking) => LayoutBuilder(
            builder: (context, constraints) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _Notice(state: tracking),
                ),
                const SizedBox(height: 8),
                Center(
                  child: RideGauge(state: tracking, diameter: math.min(constraints.maxWidth - 48, 320.0)),
                ),
                _RideCaption(state: tracking),
                const SizedBox(height: 28),
                _RideControl(state: tracking, onStop: _stopRide),
                const SizedBox(height: 20),
                const _SyncStatus(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One line under the gauge, only while riding: how the ride started and how it will end.
class _RideCaption extends StatelessWidget {
  const _RideCaption({required this.state});

  final TrackingState state;

  @override
  Widget build(BuildContext context) {
    final String? text = state.riding
        ? (state.manualRide
            ? 'Started with Start ride. Ends when you stop it, or after 3 minutes without moving.'
            : 'Started automatically. Ends after 3 minutes without moving.')
        : null;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: text == null
          ? const SizedBox(height: 20, width: double.infinity)
          : Text(
              text,
              key: ValueKey(text),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.rideColors.muted),
            ),
    );
  }
}

class _RideControl extends StatelessWidget {
  const _RideControl({required this.state, required this.onStop});

  final TrackingState state;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final tracking = context.read<TrackingCubit>();
    final colors = context.rideColors;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: state.riding
          ? HoldToConfirmButton(
              key: const ValueKey('stop'),
              label: 'Hold to stop ride',
              holdingLabel: 'Keep holding',
              icon: Icons.stop_rounded,
              color: colors.stop,
              onColor: colors.onSignal,
              onConfirmed: onStop,
            )
          : SizedBox(
              key: const ValueKey('start'),
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: colors.riding, foregroundColor: colors.onSignal),
                onPressed: state.canPressButton
                    ? () {
                        RideHaptics.startTapped();
                        tracking.startRide();
                      }
                    : null,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start ride'),
              ),
            ),
    );
  }
}

/// A location problem (with the way to fix it) or the precise-location warning.
class _Notice extends StatelessWidget {
  const _Notice({required this.state});

  final TrackingState state;

  @override
  Widget build(BuildContext context) {
    final tracking = context.read<TrackingCubit>();
    final problem = state.problem;
    if (problem != null) {
      final (String text, String action, VoidCallback onPressed) = switch (problem) {
        LocationProblem.permissionNeeded => (
            'Ride Tracker needs your location to detect and record rides, including with the phone in your pocket.',
            'Allow location',
            tracking.requestPermission,
          ),
        LocationProblem.permissionDeniedForever => (
            'Location access is off for Ride Tracker. Turn it on in Settings to record rides.',
            'Open Settings',
            tracking.openSettings,
          ),
        LocationProblem.serviceOff => (
            'Location services are off. Turn them on to record rides.',
            'Turn on location',
            tracking.openSettings,
          ),
      };
      return _NoticeBox(icon: Icons.location_off, text: text, action: action, onAction: onPressed);
    }
    if (!state.starting && !state.preciseLocation) {
      return const _NoticeBox(
        icon: Icons.gps_not_fixed,
        text: 'Precise location is off, so routes will be rough. Turn on Precise Location for Ride Tracker in Settings.',
      );
    }
    return const SizedBox(width: double.infinity);
  }
}

class _NoticeBox extends StatelessWidget {
  const _NoticeBox({required this.icon, required this.text, this.action, this.onAction});

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.rideColors;
    final theme = Theme.of(context);
    final action = this.action;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: colors.waiting.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: colors.waiting),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
          if (action != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: onAction, child: Text(action)),
            ),
        ],
      ),
    );
  }
}

/// What still has to reach the server, in one quiet line.
class _SyncStatus extends StatelessWidget {
  const _SyncStatus();

  @override
  Widget build(BuildContext context) {
    final colors = context.rideColors;
    final theme = Theme.of(context);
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
            ? "You're offline. Rides are kept on this phone until you're back online."
            : sync.problem ?? (lastSyncedAt == null ? null : 'Last upload at ${formatTime(lastSyncedAt)}');
        final IconData icon = !sync.online
            ? Icons.cloud_off_outlined
            : backlog.isEmpty
                ? Icons.cloud_done_outlined
                : Icons.cloud_upload_outlined;

        return Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
          decoration: BoxDecoration(
            border: Border.all(color: colors.track),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              _SyncIcon(icon: icon, spinning: sync.syncing, color: backlog.isEmpty ? colors.muted : colors.detecting),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      child: Text(title, key: ValueKey(title), style: theme.textTheme.titleSmall),
                    ),
                    if (subtitle != null)
                      Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: colors.muted)),
                  ],
                ),
              ),
              TextButton(
                onPressed: sync.syncing ? null : context.read<SyncCubit>().syncNow,
                child: const Text('Upload now'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The upload icon, turning while an upload runs.
class _SyncIcon extends StatefulWidget {
  const _SyncIcon({required this.icon, required this.spinning, required this.color});

  final IconData icon;
  final bool spinning;
  final Color color;

  @override
  State<_SyncIcon> createState() => _SyncIconState();
}

class _SyncIconState extends State<_SyncIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _turns = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void initState() {
    super.initState();
    if (widget.spinning) _turns.repeat();
  }

  @override
  void didUpdateWidget(_SyncIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_turns.isAnimating) {
      _turns.repeat();
    } else if (!widget.spinning && _turns.isAnimating) {
      _turns
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _turns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _turns,
      child: Icon(widget.spinning ? Icons.sync : widget.icon, color: widget.color),
    );
  }
}
