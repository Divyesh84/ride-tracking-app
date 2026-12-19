import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ride_tracking_app/features/rides/geo.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/tracking/location_service.dart';
import 'package:ride_tracking_app/features/tracking/ride_detector.dart';
import 'package:uuid/uuid.dart';

enum LocationProblem { permissionNeeded, permissionDeniedForever, serviceOff }

class TrackingState extends Equatable {
  const TrackingState({
    this.starting = true,
    this.problem,
    this.preciseLocation = true,
    this.phase = DetectorPhase.waiting,
    this.rideStartedAt,
    this.manualRide = false,
    this.distanceM = 0,
    this.speedKmh,
    this.movingSince,
    this.startAfter = const Duration(seconds: 20),
  });

  final bool starting;

  /// Why location isn't being tracked, if it isn't.
  final LocationProblem? problem;
  final bool preciseLocation;
  final DetectorPhase phase;
  final DateTime? rideStartedAt;
  final bool manualRide;
  final double distanceM;
  final double? speedKmh;

  /// When the current movement began, while a ride is being detected.
  final DateTime? movingSince;

  /// How long movement must last before a ride starts.
  final Duration startAfter;

  bool get riding => phase == DetectorPhase.riding;

  /// Start needs location; Stop is always possible during a ride.
  bool get canPressButton => riding || (!starting && problem == null);

  @override
  List<Object?> get props => [
        starting,
        problem,
        preciseLocation,
        phase,
        rideStartedAt,
        manualRide,
        distanceM,
        speedKmh,
        movingSince,
        startAfter,
      ];
}

/// Runs for as long as the rider is signed in: feeds location fixes and clock
/// ticks to the [RideDetector] and writes what it decides to the [RideStore].
/// The store is written first, the network later (by the sync worker), so
/// tracking works the same online and offline.
class TrackingCubit extends Cubit<TrackingState> {
  TrackingCubit({
    required LocationService location,
    required RideStore store,
    required void Function() onRideChanged,
    RideDetector? detector,
    Uuid uuid = const Uuid(),
  })  : _location = location,
        _store = store,
        _onRideChanged = onRideChanged,
        _detector = detector ?? RideDetector(),
        _uuid = uuid,
        super(const TrackingState());

  static const _tickEvery = Duration(seconds: 5);

  final LocationService _location;
  final RideStore _store;
  final void Function() _onRideChanged;
  final RideDetector _detector;
  final Uuid _uuid;

  StreamSubscription<GpsFix>? _fixes;
  StreamSubscription<bool>? _serviceChanges;
  Timer? _ticker;

  /// Ride writes run one after another, in the order the detector decided them.
  Future<void> _work = Future<void>.value();

  LocationProblem? _problem;
  bool _precise = true;
  bool _starting = true;
  String? _rideId;
  DateTime? _rideStartedAt;
  GpsFix? _lastRecorded;
  double _distanceM = 0;
  double? _speedKmh;
  DateTime? _lastStreamError;

  Future<void> start() async {
    await _recoverActiveRide();
    _ticker = Timer.periodic(_tickEvery, (_) => _apply(_detector.onTick(DateTime.now().toUtc())));
    _serviceChanges = _location.serviceChanges().listen(
          (_) => refreshLocation(),
          onError: (Object error) => debugPrint('Location service status unavailable: $error'),
        );
    await refreshLocation();
  }

  /// Re-checks location services and permission, and starts or stops the stream to match.
  /// Called at start-up, when the app comes back to the front, and after settings change.
  Future<void> refreshLocation() async {
    final readiness = await _location.readiness();
    if (isClosed) return;
    switch (readiness) {
      case LocationReadiness.ready:
        _problem = null;
        _precise = await _location.isPrecise();
        if (isClosed) return;
        _listen();
      case LocationReadiness.serviceOff:
        _problem = LocationProblem.serviceOff;
        await _stopListening();
      case LocationReadiness.permissionNeeded:
        _problem = LocationProblem.permissionNeeded;
        await _stopListening();
      case LocationReadiness.permissionDeniedForever:
        _problem = LocationProblem.permissionDeniedForever;
        await _stopListening();
    }
    _starting = false;
    _emit();
  }

  Future<void> requestPermission() async {
    await _location.requestPermission();
    await refreshLocation();
  }

  Future<void> openSettings() async {
    if (_problem == LocationProblem.serviceOff) {
      await _location.openLocationSettingsPage();
    } else {
      await _location.openAppSettingsPage();
    }
  }

  void startRide() => _apply(_detector.startManually(DateTime.now().toUtc()));

  void stopRide() => _apply(_detector.stopManually(DateTime.now().toUtc()));

  /// Stops tracking, e.g. before signing out.
  Future<void> shutdown() async {
    _ticker?.cancel();
    _ticker = null;
    await _serviceChanges?.cancel();
    _serviceChanges = null;
    await _stopListening();
    await _work;
  }

  void _listen() {
    if (_fixes != null) return;
    _fixes = _location.fixes().listen(
      (fix) {
        _speedKmh = fix.speedMps == null ? null : fix.speedMps! * 3.6;
        _apply(_detector.onFix(fix));
      },
      onError: (Object error) {
        debugPrint('Location stream error: $error');
        _fixes?.cancel();
        _fixes = null;
        // Retry once straight away (e.g. location was switched off and on);
        // after that, wait for the next app resume or settings change.
        final now = DateTime.now();
        final previous = _lastStreamError;
        _lastStreamError = now;
        if (previous == null || now.difference(previous) > const Duration(seconds: 30)) {
          refreshLocation();
        }
      },
    );
  }

  Future<void> _stopListening() async {
    await _fixes?.cancel();
    _fixes = null;
  }

  void _apply(List<RideEvent> events) {
    _work = _work.then((_) async {
      for (final event in events) {
        switch (event) {
          case RideStarted started:
            await _onRideStarted(started);
          case FixRecorded recorded:
            await _record([recorded.fix]);
          case RideEnded ended:
            await _onRideEnded(ended);
        }
      }
      _emit();
    }).catchError((Object error, StackTrace stackTrace) {
      debugPrint('Could not save ride data: $error\n$stackTrace');
    });
  }

  Future<void> _onRideStarted(RideStarted started) async {
    final id = _uuid.v4();
    _rideId = id;
    _rideStartedAt = started.startedAt;
    _lastRecorded = null;
    _distanceM = 0;
    await _store.createRide(
      LocalRide(
        id: id,
        startedAt: started.startedAt,
        status: RideStatus.active,
        startMode: started.manual ? RideStartMode.manual : RideStartMode.auto,
      ),
    );
    if (started.firstFixes.isNotEmpty) await _record(started.firstFixes);
    _onRideChanged();
  }

  Future<void> _record(List<GpsFix> fixes) async {
    final rideId = _rideId;
    if (rideId == null) return;
    for (final fix in fixes) {
      final previous = _lastRecorded;
      if (previous != null) {
        _distanceM += distanceMetres(previous.latitude, previous.longitude, fix.latitude, fix.longitude);
      }
      _lastRecorded = fix;
    }
    await _store.addPoints(rideId, fixes, distanceM: _distanceM);
  }

  Future<void> _onRideEnded(RideEnded ended) async {
    final rideId = _rideId;
    if (rideId == null) return;
    await _store.completeRide(
      rideId,
      endedAt: ended.endedAt,
      endMode: ended.manual ? RideEndMode.manual : RideEndMode.auto,
    );
    _rideId = null;
    _rideStartedAt = null;
    _lastRecorded = null;
    _distanceM = 0;
    _onRideChanged();
  }

  /// A ride that was active when the app was last closed (or killed) is either
  /// resumed, if it moved in the last few minutes, or closed at its last point.
  Future<void> _recoverActiveRide() async {
    final ride = await _store.activeRide();
    if (ride == null) return;
    final lastFix = await _store.lastFix(ride.id);
    final lastActivity = lastFix?.time ?? ride.startedAt;
    if (DateTime.now().toUtc().difference(lastActivity) >= _detector.config.stopAfter) {
      await _store.completeRide(ride.id, endedAt: lastActivity, endMode: RideEndMode.recovered);
      _onRideChanged();
      return;
    }
    final manual = ride.startMode == RideStartMode.manual;
    _detector.resumeRide(manual: manual, lastMovingAt: manual ? lastFix?.time : lastActivity);
    _rideId = ride.id;
    _rideStartedAt = ride.startedAt;
    _lastRecorded = lastFix;
    _distanceM = ride.distanceM;
  }

  void _emit() {
    if (isClosed) return;
    final riding = _detector.phase == DetectorPhase.riding;
    emit(
      TrackingState(
        starting: _starting,
        problem: _problem,
        preciseLocation: _precise,
        phase: _detector.phase,
        rideStartedAt: riding ? _rideStartedAt : null,
        manualRide: _detector.isManualRide,
        distanceM: riding ? _distanceM : 0,
        speedKmh: _speedKmh,
        movingSince: _detector.movingSince,
        startAfter: _detector.config.startAfter,
      ),
    );
  }

  @override
  Future<void> close() async {
    await shutdown();
    return super.close();
  }
}
