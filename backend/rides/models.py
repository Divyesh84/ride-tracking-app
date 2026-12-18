import uuid

from django.conf import settings
from django.contrib.gis.db import models
from django.db.models import F, Q

# A point that reached the server more than this long after it was recorded was
# buffered on the phone while it was offline.
SYNCED_LATE_AFTER_S = 5 * 60


class Ride(models.Model):
    class Status(models.TextChoices):
        ACTIVE = "active", "Active"
        COMPLETED = "completed", "Completed"

    class StartMode(models.TextChoices):
        AUTO = "auto", "Automatic"
        MANUAL = "manual", "Manual"

    class EndMode(models.TextChoices):
        AUTO = "auto", "Automatic"
        MANUAL = "manual", "Manual"
        RECOVERED = "recovered", "Recovered after an app restart"

    # Generated on the phone, so a ride can exist offline before the server sees it.
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name="rides", verbose_name="rider"
    )
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.ACTIVE)
    started_at = models.DateTimeField()
    ended_at = models.DateTimeField(null=True, blank=True)
    start_mode = models.CharField(max_length=10, choices=StartMode.choices)
    end_mode = models.CharField(max_length=10, choices=EndMode.choices, blank=True, default="")

    # Computed by the server from the ride's points; see rides/stats.py.
    path = models.LineStringField(geography=True, srid=4326, null=True, blank=True, spatial_index=False)
    distance_m = models.FloatField(default=0)
    duration_s = models.PositiveIntegerField(default=0)
    avg_speed_kmh = models.FloatField(default=0)
    max_speed_kmh = models.FloatField(default=0)
    point_count = models.PositiveIntegerField(default=0)
    max_upload_delay_s = models.FloatField(default=0)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = "rides"
        ordering = ["-started_at"]
        indexes = [
            models.Index(fields=["user", "status", "-started_at"], name="rides_user_status_started"),
        ]
        constraints = [
            models.CheckConstraint(
                condition=Q(ended_at__isnull=True) | Q(ended_at__gte=F("started_at")),
                name="ride_ends_after_it_starts",
            ),
        ]

    def __str__(self):
        return f"{self.started_at:%Y-%m-%d %H:%M} ride ({self.get_status_display().lower()})"

    @property
    def synced_late(self):
        return self.max_upload_delay_s > SYNCED_LATE_AFTER_S


class RidePoint(models.Model):
    ride = models.ForeignKey(Ride, on_delete=models.CASCADE, related_name="points")
    recorded_at = models.DateTimeField(help_text="Device time of the GPS fix, UTC.")
    location = models.PointField(geography=True, srid=4326, spatial_index=False)
    accuracy_m = models.FloatField(null=True, blank=True)
    speed_mps = models.FloatField(null=True, blank=True)
    heading_deg = models.FloatField(null=True, blank=True)
    altitude_m = models.FloatField(null=True, blank=True)
    received_at = models.DateTimeField(auto_now_add=True, help_text="Server time the point arrived.")

    class Meta:
        db_table = "ride_points"
        ordering = ["recorded_at"]
        constraints = [
            # Makes uploads idempotent: a retried batch inserts nothing twice.
            models.UniqueConstraint(fields=["ride", "recorded_at"], name="unique_point_per_ride_time"),
        ]

    def __str__(self):
        return f"{self.recorded_at:%H:%M:%S} ({self.location.y:.5f}, {self.location.x:.5f})"
