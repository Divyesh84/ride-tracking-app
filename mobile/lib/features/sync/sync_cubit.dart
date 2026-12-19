import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/sync/sync_worker.dart';

class SyncState extends Equatable {
  const SyncState({
    this.backlog = const SyncBacklog(),
    this.online = true,
    this.syncing = false,
    this.lastSyncedAt,
    this.problem,
  });

  final SyncBacklog backlog;
  final bool online;
  final bool syncing;
  final DateTime? lastSyncedAt;

  /// Why the last upload didn't finish, if it didn't.
  final String? problem;

  SyncState copyWith({
    SyncBacklog? backlog,
    bool? online,
    bool? syncing,
    DateTime? lastSyncedAt,
    String? problem,
    bool clearProblem = false,
  }) {
    return SyncState(
      backlog: backlog ?? this.backlog,
      online: online ?? this.online,
      syncing: syncing ?? this.syncing,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      problem: clearProblem ? null : (problem ?? this.problem),
    );
  }

  @override
  List<Object?> get props => [backlog, online, syncing, lastSyncedAt, problem];
}

/// Runs the [SyncWorker]: every 30 s, when the network comes back, when asked
/// (a ride started or ended, the app came to the front), and after failures
/// with backoff from 5 s up to 5 minutes.
class SyncCubit extends Cubit<SyncState> {
  SyncCubit({
    required SyncWorker worker,
    required RideStore store,
    required Connectivity connectivity,
    required void Function() onUnauthorized,
  })  : _worker = worker,
        _store = store,
        _connectivity = connectivity,
        _onUnauthorized = onUnauthorized,
        super(const SyncState());

  static const _period = Duration(seconds: 30);
  static const _firstRetry = Duration(seconds: 5);
  static const _maxRetry = Duration(minutes: 5);
  static const _maxRoundsPerSync = 5;

  final SyncWorker _worker;
  final RideStore _store;
  final Connectivity _connectivity;
  final void Function() _onUnauthorized;

  StreamSubscription<void>? _storeChanges;
  StreamSubscription<List<ConnectivityResult>>? _connectivityChanges;
  Timer? _periodic;
  Timer? _retry;
  Duration _retryDelay = _firstRetry;
  bool _running = false;
  bool _runAgain = false;

  Future<void> start() async {
    _storeChanges = _store.changes.listen((_) => _refreshBacklog());
    _connectivityChanges = _connectivity.onConnectivityChanged.listen(_onConnectivity);
    _periodic = Timer.periodic(_period, (_) => syncNow());
    await _refreshBacklog();
    _onConnectivity(await _connectivity.checkConnectivity());
    await syncNow();
  }

  /// Uploads whatever is waiting. Calls made while a sync runs are merged into one more pass.
  Future<void> syncNow() async {
    if (isClosed) return;
    if (_running) {
      _runAgain = true;
      return;
    }
    _running = true;
    _retry?.cancel();
    emit(state.copyWith(syncing: true));

    var outcome = SyncOutcome.done;
    var rounds = 0;
    do {
      _runAgain = false;
      outcome = await _runWorker();
      rounds++;
    } while ((_runAgain || outcome == SyncOutcome.runAgain) && rounds < _maxRoundsPerSync && !isClosed);
    _running = false;
    if (isClosed) return;

    final backlog = await _store.backlog();
    if (isClosed) return;
    switch (outcome) {
      case SyncOutcome.done || SyncOutcome.runAgain:
        _retryDelay = _firstRetry;
        emit(state.copyWith(backlog: backlog, syncing: false, lastSyncedAt: DateTime.now(), clearProblem: true));
      case SyncOutcome.offline:
        emit(state.copyWith(backlog: backlog, syncing: false, problem: "Can't reach the server. Retrying soon."));
        _scheduleRetry();
      case SyncOutcome.failed:
        emit(state.copyWith(backlog: backlog, syncing: false, problem: 'Upload failed. Retrying soon.'));
        _scheduleRetry();
      case SyncOutcome.unauthorized:
        emit(state.copyWith(backlog: backlog, syncing: false, problem: 'Sign in again to upload.'));
        _onUnauthorized();
    }
  }

  Future<SyncOutcome> _runWorker() async {
    try {
      return await _worker.runOnce();
    } on Object catch (error, stackTrace) {
      debugPrint('Sync failed: $error\n$stackTrace');
      return SyncOutcome.failed;
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(_retryDelay, syncNow);
    final doubled = _retryDelay * 2;
    _retryDelay = doubled > _maxRetry ? _maxRetry : doubled;
  }

  void _onConnectivity(List<ConnectivityResult> results) {
    if (isClosed) return;
    // A network interface being up doesn't prove the server is reachable;
    // it's only a hint to try now. The HTTP result decides.
    final online = results.any((result) => result != ConnectivityResult.none);
    emit(state.copyWith(online: online));
    if (online) syncNow();
  }

  Future<void> _refreshBacklog() async {
    final backlog = await _store.backlog();
    if (!isClosed) emit(state.copyWith(backlog: backlog));
  }

  @override
  Future<void> close() async {
    _periodic?.cancel();
    _retry?.cancel();
    await _storeChanges?.cancel();
    await _connectivityChanges?.cancel();
    return super.close();
  }
}
