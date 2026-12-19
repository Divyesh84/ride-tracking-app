import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ride_tracking_app/core/api/api_exception.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/sync/sync_worker.dart';

final DateTime t0 = DateTime.utc(2026, 12, 19, 8);

GpsFix fix(int second) => GpsFix(
      time: t0.add(Duration(seconds: second)),
      latitude: 23 + second / 100000,
      longitude: 72.5,
      accuracyM: 5,
      speedMps: 4,
    );

LocalRide ride(String id, {RideStatus status = RideStatus.completed}) => LocalRide(
      id: id,
      startedAt: t0,
      endedAt: status == RideStatus.completed ? t0.add(const Duration(minutes: 5)) : null,
      status: status,
      startMode: RideStartMode.auto,
      endMode: status == RideStatus.completed ? RideEndMode.auto : null,
    );

void main() {
  late FakeRideStore store;
  late FakeApi api;
  late SyncWorker worker;

  setUp(() {
    store = FakeRideStore();
    api = FakeApi();
    worker = SyncWorker(store: store, api: api, batchSize: 2);
  });

  Future<void> addRide(LocalRide localRide, {int points = 0}) async {
    await store.createRide(localRide);
    if (points > 0) {
      await store.addPoints(localRide.id, [for (var i = 0; i < points; i++) fix(i * 5)], distanceM: 100);
    }
  }

  test('uploads a ride, then its points in batches, then its completion', () async {
    await addRide(ride('r1'), points: 5);

    final outcome = await worker.runOnce();

    expect(outcome, SyncOutcome.done);
    expect(api.calls, [
      'ride r1 completed',
      'points r1 2',
      'points r1 2',
      'points r1 1',
      'ride r1 completed',
    ]);
    expect(await store.backlog(), const SyncBacklog());
    expect(store.rides['r1']!.completionSynced, isTrue);
  });

  test('an active ride is created and its points uploaded, but it is not completed', () async {
    await addRide(ride('r1', status: RideStatus.active), points: 3);

    await worker.runOnce();

    expect(api.calls, ['ride r1 active', 'points r1 2', 'points r1 1']);
    expect(await store.backlog(), const SyncBacklog());
  });

  test('offline mid-upload: stops, and the next run sends only what is left', () async {
    await addRide(ride('r1'), points: 5);
    var uploads = 0;
    api.failWith = (call) => call.startsWith('points') && ++uploads == 2
        ? const ApiException(ApiFailureKind.network, 'offline')
        : null;

    final first = await worker.runOnce();
    api.failWith = null;
    api.calls.clear();
    final second = await worker.runOnce();

    expect(first, SyncOutcome.offline);
    expect(second, SyncOutcome.done);
    expect(api.calls, ['points r1 2', 'points r1 1', 'ride r1 completed']);
    expect(store.points.where((point) => point.state == 1), hasLength(5));
  });

  test('recreates a ride the server no longer has, then uploads its points', () async {
    await addRide(ride('r1', status: RideStatus.active), points: 1);
    await store.markCreatedOnServer('r1');
    var firstAttempt = true;
    api.failWith = (call) {
      if (call.startsWith('points') && firstAttempt) {
        firstAttempt = false;
        return const ApiException(ApiFailureKind.notFound, 'Not found.');
      }
      return null;
    };

    final first = await worker.runOnce();
    final second = await worker.runOnce();

    expect(first, SyncOutcome.runAgain);
    expect(second, SyncOutcome.done);
    expect(api.calls, ['points r1 1 -> notFound', 'ride r1 active', 'points r1 1']);
  });

  test('sets aside a batch the server refuses and carries on', () async {
    await addRide(ride('r1'), points: 3);
    api.failWith = (call) =>
        call == 'points r1 2' ? const ApiException(ApiFailureKind.rejected, 'Bad point') : null;

    final outcome = await worker.runOnce();

    expect(outcome, SyncOutcome.done);
    expect(api.calls.last, 'ride r1 completed');
    expect(store.points.where((point) => point.state == 2), hasLength(2));
    expect(await store.backlog(), const SyncBacklog());
  });

  test('reports an expired session and uploads nothing more', () async {
    await addRide(ride('r1'), points: 2);
    api.failWith = (_) => const ApiException(ApiFailureKind.unauthorized, 'Invalid token.');

    final outcome = await worker.runOnce();

    expect(outcome, SyncOutcome.unauthorized);
    expect(store.points.where((point) => point.state == 1), isEmpty);
  });
}

class FakeApi implements RideApi {
  final List<String> calls = [];

  /// Returns an error to throw for a call, or null to let it succeed.
  ApiException? Function(String call)? failWith;

  @override
  Future<void> upsertRide(LocalRide ride) async => _call('ride ${ride.id} ${ride.status.name}');

  @override
  Future<void> uploadPoints(String rideId, List<StoredPoint> points) async => _call('points $rideId ${points.length}');

  void _call(String call) {
    final error = failWith?.call(call);
    if (error != null) {
      calls.add('$call -> ${error.kind.name}');
      throw error;
    }
    calls.add(call);
  }
}

class FakePoint {
  FakePoint(this.id, this.rideId, this.fix);

  final int id;
  final String rideId;
  final GpsFix fix;

  /// 0 = waiting, 1 = uploaded, 2 = refused by the server.
  int state = 0;
}

/// The same contract as [SqfliteRideStore], in memory.
class FakeRideStore implements RideStore {
  final Map<String, LocalRide> rides = {};
  final List<FakePoint> points = [];
  final StreamController<void> _changes = StreamController<void>.broadcast();
  int _nextPointId = 1;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<void> createRide(LocalRide ride) async {
    rides.putIfAbsent(ride.id, () => ride);
  }

  @override
  Future<void> addPoints(String rideId, List<GpsFix> fixes, {required double distanceM}) async {
    for (final fix in fixes) {
      final duplicate = points.any((point) => point.rideId == rideId && point.fix.time == fix.time);
      if (!duplicate) points.add(FakePoint(_nextPointId++, rideId, fix));
    }
    rides[rideId] = rides[rideId]!.copyWith(distanceM: distanceM);
  }

  @override
  Future<void> completeRide(String rideId, {required DateTime endedAt, required RideEndMode endMode}) async {
    rides[rideId] = rides[rideId]!
        .copyWith(status: RideStatus.completed, endedAt: endedAt, endMode: endMode, completionSynced: false);
  }

  @override
  Future<LocalRide?> activeRide() async => rides.values.where((ride) => ride.isActive).firstOrNull;

  @override
  Future<GpsFix?> lastFix(String rideId) async {
    final fixes = points.where((point) => point.rideId == rideId).map((point) => point.fix).toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    return fixes.lastOrNull;
  }

  @override
  Future<List<GpsFix>> fixesForRide(String rideId, {int maxPoints = 300}) async =>
      [for (final point in points.where((point) => point.rideId == rideId)) point.fix];

  @override
  Future<List<LocalRide>> allRides() async => rides.values.toList();

  @override
  Future<SyncBacklog> backlog() async => SyncBacklog(
        points: points.where((point) => point.state == 0 && !rides[point.rideId]!.rejected).length,
        rides: rides.values
            .where((ride) =>
                !ride.rejected &&
                (!ride.onServer || (ride.status == RideStatus.completed && !ride.completionSynced)))
            .length,
      );

  @override
  Future<List<LocalRide>> ridesToCreateOnServer() async =>
      rides.values.where((ride) => !ride.onServer && !ride.rejected).toList();

  @override
  Future<void> markCreatedOnServer(String rideId) async {
    rides[rideId] = rides[rideId]!.copyWith(onServer: true);
  }

  @override
  Future<void> markMissingOnServer(String rideId) async {
    rides[rideId] = rides[rideId]!.copyWith(onServer: false, completionSynced: false);
  }

  @override
  Future<void> markRideRejected(String rideId) async {
    rides[rideId] = rides[rideId]!.copyWith(rejected: true);
  }

  @override
  Future<PointBatch?> nextPointBatch(int limit) async {
    final waiting = points
        .where((point) => point.state == 0 && rides[point.rideId]!.onServer && !rides[point.rideId]!.rejected)
        .toList()
      ..sort((a, b) => a.fix.time.compareTo(b.fix.time));
    if (waiting.isEmpty) return null;
    final rideId = waiting.first.rideId;
    return PointBatch(
      rideId: rideId,
      points: [
        for (final point in waiting.where((point) => point.rideId == rideId).take(limit))
          StoredPoint(id: point.id, fix: point.fix),
      ],
    );
  }

  @override
  Future<void> markPointsSynced(List<int> pointIds) async => _setState(pointIds, 1);

  @override
  Future<void> markPointsRejected(List<int> pointIds) async => _setState(pointIds, 2);

  @override
  Future<List<LocalRide>> ridesAwaitingCompletionSync() async => rides.values
      .where((ride) =>
          ride.status == RideStatus.completed &&
          ride.onServer &&
          !ride.completionSynced &&
          !ride.rejected &&
          !points.any((point) => point.rideId == ride.id && point.state == 0))
      .toList();

  @override
  Future<void> markCompletionSynced(String rideId) async {
    rides[rideId] = rides[rideId]!.copyWith(completionSynced: true);
  }

  @override
  Future<void> clear() async {
    rides.clear();
    points.clear();
  }

  void _setState(List<int> pointIds, int state) {
    for (final point in points.where((point) => pointIds.contains(point.id))) {
      point.state = state;
    }
  }
}
