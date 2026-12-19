import 'package:equatable/equatable.dart';

/// One GPS reading. Times are UTC.
class GpsFix extends Equatable {
  const GpsFix({
    required this.time,
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    this.speedMps,
    this.headingDeg,
    this.altitudeM,
  });

  final DateTime time;
  final double latitude;
  final double longitude;
  final double accuracyM;

  /// Null when the OS doesn't know the speed.
  final double? speedMps;
  final double? headingDeg;
  final double? altitudeM;

  Map<String, Object?> toApiJson() => {
        'recorded_at': time.toUtc().toIso8601String(),
        'lat': latitude,
        'lng': longitude,
        'accuracy_m': accuracyM,
        'speed_mps': speedMps,
        'heading_deg': headingDeg,
        'altitude_m': altitudeM,
      };

  @override
  List<Object?> get props => [time, latitude, longitude, accuracyM, speedMps, headingDeg, altitudeM];
}

// The enum names are the values the API expects.
enum RideStatus { active, completed }

enum RideStartMode { auto, manual }

enum RideEndMode { auto, manual, recovered }

/// A ride as stored on the phone, with its upload state.
class LocalRide extends Equatable {
  const LocalRide({
    required this.id,
    required this.startedAt,
    required this.status,
    required this.startMode,
    this.endedAt,
    this.endMode,
    this.distanceM = 0,
    this.onServer = false,
    this.completionSynced = false,
    this.rejected = false,
  });

  final String id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final RideStatus status;
  final RideStartMode startMode;
  final RideEndMode? endMode;
  final double distanceM;

  /// The server has a record of this ride, so its points can be uploaded.
  final bool onServer;

  /// The server knows the ride is finished and has all of its points.
  final bool completionSynced;

  /// The server refused this ride; it's kept on the phone but not retried.
  final bool rejected;

  bool get isActive => status == RideStatus.active;

  LocalRide copyWith({
    RideStatus? status,
    DateTime? endedAt,
    RideEndMode? endMode,
    double? distanceM,
    bool? onServer,
    bool? completionSynced,
    bool? rejected,
  }) {
    return LocalRide(
      id: id,
      startedAt: startedAt,
      startMode: startMode,
      status: status ?? this.status,
      endedAt: endedAt ?? this.endedAt,
      endMode: endMode ?? this.endMode,
      distanceM: distanceM ?? this.distanceM,
      onServer: onServer ?? this.onServer,
      completionSynced: completionSynced ?? this.completionSynced,
      rejected: rejected ?? this.rejected,
    );
  }

  Duration? get duration => endedAt?.difference(startedAt);

  Map<String, Object?> toApiJson() => {
        'started_at': startedAt.toUtc().toIso8601String(),
        'ended_at': endedAt?.toUtc().toIso8601String(),
        'status': status.name,
        'start_mode': startMode.name,
        'end_mode': endMode?.name,
      };

  @override
  List<Object?> get props =>
      [id, startedAt, endedAt, status, startMode, endMode, distanceM, onServer, completionSynced, rejected];
}

/// A point saved on the phone, with its local row id.
class StoredPoint extends Equatable {
  const StoredPoint({required this.id, required this.fix});

  final int id;
  final GpsFix fix;

  @override
  List<Object?> get props => [id, fix];
}

/// Points of one ride, uploaded together.
class PointBatch {
  const PointBatch({required this.rideId, required this.points});

  final String rideId;
  final List<StoredPoint> points;

  List<int> get ids => [for (final point in points) point.id];
}

/// What still has to reach the server.
class SyncBacklog extends Equatable {
  const SyncBacklog({this.points = 0, this.rides = 0});

  final int points;
  final int rides;

  bool get isEmpty => points == 0 && rides == 0;

  @override
  List<Object?> get props => [points, rides];
}
