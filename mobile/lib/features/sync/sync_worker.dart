import 'package:flutter/foundation.dart';
import 'package:ride_tracking_app/core/api/api_exception.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';

/// The two calls the sync worker needs from the backend.
abstract interface class RideApi {
  /// PUT /api/rides/{id}/ – idempotent create-or-update.
  Future<void> upsertRide(LocalRide ride);

  /// POST /api/rides/{id}/points/ – points already on the server are skipped.
  Future<void> uploadPoints(String rideId, List<StoredPoint> points);
}

enum SyncOutcome {
  /// Everything that could be uploaded was uploaded.
  done,

  /// The store changed in a way that needs another pass straight away.
  runAgain,

  /// The server couldn't be reached; nothing was lost.
  offline,

  /// The token was refused; the rider has to sign in again.
  unauthorized,

  /// The server failed; try again later.
  failed,
}

/// Uploads the outbox in the order the server needs: a ride before its
/// points, and a ride's completion after its last point. Every request is
/// idempotent on the server, so after any failure the next run simply
/// resends whatever isn't marked as uploaded.
class SyncWorker {
  SyncWorker({required this.store, required this.api, this.batchSize = 500});

  final RideStore store;
  final RideApi api;
  final int batchSize;

  Future<SyncOutcome> runOnce() async {
    try {
      // 1. Each ride must exist on the server before its points can be uploaded.
      for (final ride in await store.ridesToCreateOnServer()) {
        try {
          await api.upsertRide(ride);
          await store.markCreatedOnServer(ride.id);
        } on ApiException catch (error) {
          if (!_isPermanent(error)) rethrow;
          debugPrint('Server refused ride ${ride.id}: ${error.message}');
          await store.markRideRejected(ride.id);
        }
      }

      // 2. Points, oldest first, a batch at a time.
      while (true) {
        final batch = await store.nextPointBatch(batchSize);
        if (batch == null) break;
        try {
          await api.uploadPoints(batch.rideId, batch.points);
          await store.markPointsSynced(batch.ids);
        } on ApiException catch (error) {
          if (error.kind == ApiFailureKind.notFound) {
            // The server lost the ride (e.g. its database was reset): create it again.
            await store.markMissingOnServer(batch.rideId);
            return SyncOutcome.runAgain;
          }
          if (error.kind != ApiFailureKind.rejected) rethrow;
          // Set the bad batch aside so it can't block every ride behind it.
          debugPrint('Server refused ${batch.points.length} points of ride ${batch.rideId}: ${error.message}');
          await store.markPointsRejected(batch.ids);
        }
      }

      // 3. Finished rides whose points are all uploaded: confirm the completion.
      for (final ride in await store.ridesAwaitingCompletionSync()) {
        try {
          await api.upsertRide(ride);
          await store.markCompletionSynced(ride.id);
        } on ApiException catch (error) {
          if (error.kind == ApiFailureKind.notFound) {
            await store.markMissingOnServer(ride.id);
            return SyncOutcome.runAgain;
          }
          if (error.kind != ApiFailureKind.rejected) rethrow;
          debugPrint('Server refused the end of ride ${ride.id}: ${error.message}');
          await store.markRideRejected(ride.id);
        }
      }
      return SyncOutcome.done;
    } on ApiException catch (error) {
      return switch (error.kind) {
        ApiFailureKind.network => SyncOutcome.offline,
        ApiFailureKind.unauthorized => SyncOutcome.unauthorized,
        _ => SyncOutcome.failed,
      };
    }
  }

  static bool _isPermanent(ApiException error) =>
      error.kind == ApiFailureKind.rejected || error.kind == ApiFailureKind.notFound;
}
