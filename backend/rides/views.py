from django.contrib.gis.geos import Point
from django.db import transaction
from django.shortcuts import get_object_or_404
from rest_framework import generics, status
from rest_framework.response import Response
from rest_framework.views import APIView

from .models import Ride, RidePoint
from .serializers import PointBatchSerializer, RideSerializer, RideUpsertSerializer
from .stats import recompute_ride_stats

NOT_FOUND = {"detail": "Not found."}


def known_or_none(value):
    """The OS reports -1 for an unknown speed or heading; store that as unknown."""
    return None if value is None or value < 0 else value


class RideListView(generics.ListAPIView):
    """GET /api/rides/: the signed-in rider's own rides, newest first."""

    serializer_class = RideSerializer

    def get_queryset(self):
        return Ride.objects.filter(user=self.request.user)


class RideDetailView(APIView):
    """GET a ride, or PUT its state to create or update it.

    PUT is an idempotent upsert keyed on the UUID the phone generated, so the
    sync worker can resend it after any failure.
    """

    def get(self, request, ride_id):
        ride = get_object_or_404(Ride, pk=ride_id, user=request.user)
        return Response(RideSerializer(ride).data)

    def put(self, request, ride_id):
        serializer = RideUpsertSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        completing = data["status"] == Ride.Status.COMPLETED

        with transaction.atomic():
            ride, created = Ride.objects.get_or_create(
                id=ride_id,
                defaults={
                    "user": request.user,
                    "started_at": data["started_at"],
                    "start_mode": data["start_mode"],
                },
            )
            if ride.user_id != request.user.id:
                # Don't reveal that another rider's ride exists.
                return Response(NOT_FOUND, status=status.HTTP_404_NOT_FOUND)

            ride = Ride.objects.select_for_update().get(pk=ride.pk)
            if completing:
                ride.status = Ride.Status.COMPLETED
                ride.ended_at = data["ended_at"]
                ride.end_mode = data["end_mode"]
                ride.save()
                recompute_ride_stats(ride.pk)
                ride.refresh_from_db()
            # Otherwise the ride is active, or already completed and this is a stale
            # "ride started" retry: either way nothing changes, so a finished ride is
            # never reopened.

        response_status = status.HTTP_201_CREATED if created else status.HTTP_200_OK
        return Response(RideSerializer(ride).data, status=response_status)


class RidePointsView(APIView):
    """POST /api/rides/{id}/points/: store a batch of up to 500 points exactly once."""

    def post(self, request, ride_id):
        serializer = PointBatchSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        points = serializer.validated_data["points"]

        with transaction.atomic():
            # Locking the ride serialises batches for the same ride, so the counts
            # and stats below stay exact even if two uploads overlap.
            ride = get_object_or_404(Ride.objects.select_for_update(), pk=ride_id, user=request.user)
            before = ride.points.count()
            RidePoint.objects.bulk_create(
                [
                    RidePoint(
                        ride=ride,
                        recorded_at=point["recorded_at"],
                        location=Point(point["lng"], point["lat"], srid=4326),
                        accuracy_m=point.get("accuracy_m"),
                        speed_mps=known_or_none(point.get("speed_mps")),
                        heading_deg=known_or_none(point.get("heading_deg")),
                        altitude_m=point.get("altitude_m"),
                    )
                    for point in points
                ],
                ignore_conflicts=True,
            )
            accepted = ride.points.count() - before
            if accepted and ride.status == Ride.Status.COMPLETED:
                # Points that arrive after completion (late retries) still count.
                recompute_ride_stats(ride.pk)

        return Response({"accepted": accepted, "duplicates": len(points) - accepted})
