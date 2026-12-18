"""Create a demo rider with three completed rides, so the admin has something to show
before the app has recorded a real ride. Running it again replaces the demo rides."""

import math
from datetime import timedelta

from django.contrib.auth import get_user_model
from django.contrib.gis.geos import Point
from django.core.management.base import BaseCommand
from django.db import transaction
from django.db.models import F
from django.utils import timezone

from rides.models import Ride, RidePoint
from rides.stats import recompute_ride_stats

DEMO_EMAIL = "demo.rider@example.com"
DEMO_PASSWORD = "pedal-power-42"
POINT_SPACING_M = 25

DEMO_RIDES = [
    {
        # A bicycle loop, detected and ended automatically.
        "waypoints": [(23.0225, 72.5714), (23.0300, 72.5714), (23.0300, 72.5800), (23.0225, 72.5800), (23.0225, 72.5714)],
        "speed_mps": 5.0,
        "start_mode": Ride.StartMode.AUTO,
        "end_mode": Ride.EndMode.AUTO,
        "days_ago": 2,
        "upload_delay": timedelta(seconds=20),
    },
    {
        # A short ride started and stopped with the button.
        "waypoints": [(23.0225, 72.5714), (23.0240, 72.5850), (23.0262, 72.5950)],
        "speed_mps": 4.0,
        "start_mode": Ride.StartMode.MANUAL,
        "end_mode": Ride.EndMode.MANUAL,
        "days_ago": 1,
        "upload_delay": timedelta(seconds=20),
    },
    {
        # A motorbike ride recorded offline and uploaded 40 minutes later.
        "waypoints": [(23.0225, 72.5714), (23.0400, 72.5714), (23.0400, 72.6000), (23.0225, 72.6000)],
        "speed_mps": 9.0,
        "start_mode": Ride.StartMode.AUTO,
        "end_mode": Ride.EndMode.AUTO,
        "days_ago": 0,
        "upload_delay": timedelta(minutes=40),
    },
]


def interpolate(waypoints, spacing_m):
    """Points about spacing_m apart along straight lines between the waypoints."""
    points = [waypoints[0]]
    for (lat1, lng1), (lat2, lng2) in zip(waypoints, waypoints[1:]):
        north_m = (lat2 - lat1) * 111_320
        east_m = (lng2 - lng1) * 111_320 * math.cos(math.radians((lat1 + lat2) / 2))
        steps = max(1, round(math.hypot(north_m, east_m) / spacing_m))
        points.extend(
            (lat1 + (lat2 - lat1) * step / steps, lng1 + (lng2 - lng1) * step / steps)
            for step in range(1, steps + 1)
        )
    return points


class Command(BaseCommand):
    help = "Create a demo rider with three completed rides (replaces earlier demo rides)."

    @transaction.atomic
    def handle(self, *args, **options):
        rider, created = get_user_model().objects.get_or_create(
            username=DEMO_EMAIL, defaults={"email": DEMO_EMAIL, "first_name": "Demo Rider"}
        )
        if created:
            rider.set_password(DEMO_PASSWORD)
            rider.save()
        rider.rides.all().delete()

        now = timezone.now().replace(microsecond=0)
        for spec in DEMO_RIDES:
            coordinates = interpolate(spec["waypoints"], POINT_SPACING_M)
            seconds_per_point = POINT_SPACING_M / spec["speed_mps"]
            started_at = now - timedelta(days=spec["days_ago"], hours=3)
            ride = Ride.objects.create(
                user=rider,
                status=Ride.Status.COMPLETED,
                started_at=started_at,
                ended_at=started_at + timedelta(seconds=seconds_per_point * (len(coordinates) - 1)),
                start_mode=spec["start_mode"],
                end_mode=spec["end_mode"],
            )
            RidePoint.objects.bulk_create(
                RidePoint(
                    ride=ride,
                    recorded_at=started_at + timedelta(seconds=index * seconds_per_point),
                    location=Point(lng, lat, srid=4326),
                    accuracy_m=5.0,
                    speed_mps=spec["speed_mps"],
                )
                for index, (lat, lng) in enumerate(coordinates)
            )
            ride.points.update(received_at=F("recorded_at") + spec["upload_delay"])
            recompute_ride_stats(ride.pk)

        self.stdout.write(
            self.style.SUCCESS(f"Demo rider {DEMO_EMAIL} now has {len(DEMO_RIDES)} completed rides.")
        )
