import 'dart:async';

import 'package:ride_tracking_app/features/rides/geo.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:sqflite/sqflite.dart';

/// The phone's record of rides and points: the outbox the sync worker uploads from.
abstract interface class RideStore {
  /// Fires after every write, so screens and the upload badge can refresh.
  Stream<void> get changes;

  Future<void> createRide(LocalRide ride);

  /// Saves fixes for a ride (duplicates are ignored) and its running distance.
  Future<void> addPoints(String rideId, List<GpsFix> fixes, {required double distanceM});

  Future<void> completeRide(String rideId, {required DateTime endedAt, required RideEndMode endMode});

  Future<LocalRide?> activeRide();

  Future<GpsFix?> lastFix(String rideId);

  /// The ride's fixes in time order, thinned to at most [maxPoints] for drawing.
  Future<List<GpsFix>> fixesForRide(String rideId, {int maxPoints = 300});

  /// All rides, newest first.
  Future<List<LocalRide>> allRides();

  Future<SyncBacklog> backlog();

  Future<List<LocalRide>> ridesToCreateOnServer();

  Future<void> markCreatedOnServer(String rideId);

  /// The server no longer has the ride; it will be created again.
  Future<void> markMissingOnServer(String rideId);

  Future<void> markRideRejected(String rideId);

  /// Up to [limit] unsynced points of the ride with the oldest unsynced point.
  Future<PointBatch?> nextPointBatch(int limit);

  Future<void> markPointsSynced(List<int> pointIds);

  Future<void> markPointsRejected(List<int> pointIds);

  /// Completed rides that are on the server with all their points, but whose
  /// completion hasn't been confirmed yet.
  Future<List<LocalRide>> ridesAwaitingCompletionSync();

  Future<void> markCompletionSynced(String rideId);

  Future<void> clear();
}

class LocalDatabase {
  const LocalDatabase._();

  static Future<Database> open() async {
    final directory = await getDatabasesPath();
    return openDatabase(
      '$directory/ride_tracking.db',
      version: 1,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE rides (
            id TEXT PRIMARY KEY,
            started_at INTEGER NOT NULL,
            ended_at INTEGER,
            status TEXT NOT NULL,
            start_mode TEXT NOT NULL,
            end_mode TEXT,
            distance_m REAL NOT NULL DEFAULT 0,
            on_server INTEGER NOT NULL DEFAULT 0,
            completion_synced INTEGER NOT NULL DEFAULT 0,
            rejected INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute('''
          CREATE TABLE points (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ride_id TEXT NOT NULL REFERENCES rides (id) ON DELETE CASCADE,
            recorded_at INTEGER NOT NULL,
            lat REAL NOT NULL,
            lng REAL NOT NULL,
            accuracy_m REAL NOT NULL,
            speed_mps REAL,
            heading_deg REAL,
            altitude_m REAL,
            synced INTEGER NOT NULL DEFAULT 0,
            UNIQUE (ride_id, recorded_at)
          )''');
        await db.execute('CREATE INDEX points_pending ON points (synced, recorded_at)');
      },
    );
  }
}

/// Point upload states.
const int _pending = 0;
const int _synced = 1;
const int _rejected = 2;

class SqfliteRideStore implements RideStore {
  SqfliteRideStore(this._db);

  final Database _db;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  void _changed() => _changes.add(null);

  @override
  Future<void> createRide(LocalRide ride) async {
    await _db.insert(
      'rides',
      {
        'id': ride.id,
        'started_at': ride.startedAt.millisecondsSinceEpoch,
        'ended_at': ride.endedAt?.millisecondsSinceEpoch,
        'status': ride.status.name,
        'start_mode': ride.startMode.name,
        'end_mode': ride.endMode?.name,
        'distance_m': ride.distanceM,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    _changed();
  }

  @override
  Future<void> addPoints(String rideId, List<GpsFix> fixes, {required double distanceM}) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final fix in fixes) {
        batch.insert(
          'points',
          {
            'ride_id': rideId,
            'recorded_at': fix.time.millisecondsSinceEpoch,
            'lat': fix.latitude,
            'lng': fix.longitude,
            'accuracy_m': fix.accuracyM,
            'speed_mps': fix.speedMps,
            'heading_deg': fix.headingDeg,
            'altitude_m': fix.altitudeM,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      batch.update('rides', {'distance_m': distanceM}, where: 'id = ?', whereArgs: [rideId]);
      await batch.commit(noResult: true);
    });
    _changed();
  }

  @override
  Future<void> completeRide(String rideId, {required DateTime endedAt, required RideEndMode endMode}) async {
    await _db.update(
      'rides',
      {
        'status': RideStatus.completed.name,
        'ended_at': endedAt.millisecondsSinceEpoch,
        'end_mode': endMode.name,
        'completion_synced': 0,
      },
      where: 'id = ? AND status = ?',
      whereArgs: [rideId, RideStatus.active.name],
    );
    _changed();
  }

  @override
  Future<LocalRide?> activeRide() async {
    final rows = await _db.query(
      'rides',
      where: 'status = ?',
      whereArgs: [RideStatus.active.name],
      orderBy: 'started_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _rideFromRow(rows.first);
  }

  @override
  Future<GpsFix?> lastFix(String rideId) async {
    final rows = await _db.query(
      'points',
      where: 'ride_id = ?',
      whereArgs: [rideId],
      orderBy: 'recorded_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _pointFromRow(rows.first).fix;
  }

  @override
  Future<List<GpsFix>> fixesForRide(String rideId, {int maxPoints = 300}) async {
    final rows = await _db.query(
      'points',
      where: 'ride_id = ?',
      whereArgs: [rideId],
      orderBy: 'recorded_at',
    );
    return thinOut([for (final row in rows) _pointFromRow(row).fix], maxPoints);
  }

  @override
  Future<List<LocalRide>> allRides() async {
    final rows = await _db.query('rides', orderBy: 'started_at DESC');
    return rows.map(_rideFromRow).toList();
  }

  @override
  Future<SyncBacklog> backlog() async {
    final points = await _db.rawQuery('''
      SELECT count(*) AS n FROM points p JOIN rides r ON r.id = p.ride_id
      WHERE p.synced = $_pending AND r.rejected = 0''');
    final rides = await _db.rawQuery('''
      SELECT count(*) AS n FROM rides
      WHERE rejected = 0 AND (on_server = 0 OR (status = 'completed' AND completion_synced = 0))''');
    return SyncBacklog(points: _count(points), rides: _count(rides));
  }

  @override
  Future<List<LocalRide>> ridesToCreateOnServer() async {
    final rows = await _db.query(
      'rides',
      where: 'on_server = 0 AND rejected = 0',
      orderBy: 'started_at',
    );
    return rows.map(_rideFromRow).toList();
  }

  @override
  Future<void> markCreatedOnServer(String rideId) => _updateRide(rideId, {'on_server': 1});

  @override
  Future<void> markMissingOnServer(String rideId) =>
      _updateRide(rideId, {'on_server': 0, 'completion_synced': 0});

  @override
  Future<void> markRideRejected(String rideId) => _updateRide(rideId, {'rejected': 1});

  @override
  Future<PointBatch?> nextPointBatch(int limit) async {
    final oldest = await _db.rawQuery('''
      SELECT p.ride_id FROM points p JOIN rides r ON r.id = p.ride_id
      WHERE p.synced = $_pending AND r.on_server = 1 AND r.rejected = 0
      ORDER BY p.recorded_at
      LIMIT 1''');
    if (oldest.isEmpty) return null;
    final rideId = oldest.first['ride_id']! as String;
    final rows = await _db.query(
      'points',
      where: 'ride_id = ? AND synced = $_pending',
      whereArgs: [rideId],
      orderBy: 'recorded_at',
      limit: limit,
    );
    return PointBatch(rideId: rideId, points: rows.map(_pointFromRow).toList());
  }

  @override
  Future<void> markPointsSynced(List<int> pointIds) => _setPointState(pointIds, _synced);

  @override
  Future<void> markPointsRejected(List<int> pointIds) => _setPointState(pointIds, _rejected);

  @override
  Future<List<LocalRide>> ridesAwaitingCompletionSync() async {
    final rows = await _db.rawQuery('''
      SELECT * FROM rides r
      WHERE r.status = 'completed' AND r.on_server = 1 AND r.completion_synced = 0 AND r.rejected = 0
        AND NOT EXISTS (SELECT 1 FROM points p WHERE p.ride_id = r.id AND p.synced = $_pending)
      ORDER BY r.started_at''');
    return rows.map(_rideFromRow).toList();
  }

  @override
  Future<void> markCompletionSynced(String rideId) => _updateRide(rideId, {'completion_synced': 1});

  @override
  Future<void> clear() async {
    await _db.transaction((txn) async {
      await txn.delete('points');
      await txn.delete('rides');
    });
    _changed();
  }

  Future<void> _updateRide(String rideId, Map<String, Object?> values) async {
    await _db.update('rides', values, where: 'id = ?', whereArgs: [rideId]);
    _changed();
  }

  Future<void> _setPointState(List<int> pointIds, int state) async {
    if (pointIds.isEmpty) return;
    final placeholders = List.filled(pointIds.length, '?').join(', ');
    await _db.rawUpdate('UPDATE points SET synced = $state WHERE id IN ($placeholders)', pointIds);
    _changed();
  }

  static int _count(List<Map<String, Object?>> rows) => (rows.first['n']! as num).toInt();

  static LocalRide _rideFromRow(Map<String, Object?> row) {
    final endedAt = row['ended_at'] as int?;
    final endMode = row['end_mode'] as String?;
    return LocalRide(
      id: row['id']! as String,
      startedAt: DateTime.fromMillisecondsSinceEpoch(row['started_at']! as int, isUtc: true),
      endedAt: endedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(endedAt, isUtc: true),
      status: RideStatus.values.byName(row['status']! as String),
      startMode: RideStartMode.values.byName(row['start_mode']! as String),
      endMode: endMode == null ? null : RideEndMode.values.byName(endMode),
      distanceM: (row['distance_m']! as num).toDouble(),
      onServer: row['on_server'] == 1,
      completionSynced: row['completion_synced'] == 1,
      rejected: row['rejected'] == 1,
    );
  }

  static StoredPoint _pointFromRow(Map<String, Object?> row) {
    return StoredPoint(
      id: row['id']! as int,
      fix: GpsFix(
        time: DateTime.fromMillisecondsSinceEpoch(row['recorded_at']! as int, isUtc: true),
        latitude: (row['lat']! as num).toDouble(),
        longitude: (row['lng']! as num).toDouble(),
        accuracyM: (row['accuracy_m']! as num).toDouble(),
        speedMps: (row['speed_mps'] as num?)?.toDouble(),
        headingDeg: (row['heading_deg'] as num?)?.toDouble(),
        altitudeM: (row['altitude_m'] as num?)?.toDouble(),
      ),
    );
  }
}
