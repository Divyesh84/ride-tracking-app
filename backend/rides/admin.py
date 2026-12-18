import json

from django.contrib import admin
from django.contrib.auth import get_user_model

from .models import Ride


class StatusFilter(admin.SimpleListFilter):
    """Status filter that shows completed rides unless asked otherwise."""

    title = "status"
    parameter_name = "status"
    default = Ride.Status.COMPLETED

    def lookups(self, request, model_admin):
        return [(Ride.Status.COMPLETED, "Completed"), (Ride.Status.ACTIVE, "Active"), ("all", "All")]

    def choices(self, changelist):
        # Replaces Django's own "All" entry, which would be indistinguishable from the default.
        current = self.value() or self.default
        for lookup, title in self.lookup_choices:
            yield {
                "selected": current == lookup,
                "query_string": changelist.get_query_string({self.parameter_name: lookup}),
                "display": title,
            }

    def queryset(self, request, queryset):
        value = self.value() or self.default
        return queryset if value == "all" else queryset.filter(status=value)


def format_duration(seconds):
    minutes, secs = divmod(int(seconds), 60)
    hours, minutes = divmod(minutes, 60)
    if hours:
        return f"{hours} h {minutes:02d} min"
    if minutes:
        return f"{minutes} min {secs:02d} s"
    return f"{secs} s"


@admin.register(Ride)
class RideAdmin(admin.ModelAdmin):
    list_display = [
        "started_at",
        "rider",
        "duration",
        "distance",
        "average_speed",
        "start_mode",
        "end_mode",
        "point_count",
        "synced_late",
    ]
    list_filter = [StatusFilter, "start_mode", "end_mode"]
    search_fields = ["user__email"]
    date_hierarchy = "started_at"
    list_select_related = ["user"]
    ordering = ["-started_at"]
    fields = [
        "rider",
        "status",
        ("started_at", "ended_at"),
        ("start_mode", "end_mode"),
        ("distance", "duration"),
        ("average_speed", "max_speed"),
        "point_count",
        "upload_delay",
        "id",
    ]
    readonly_fields = [
        "rider",
        "status",
        "started_at",
        "ended_at",
        "start_mode",
        "end_mode",
        "distance",
        "duration",
        "average_speed",
        "max_speed",
        "point_count",
        "upload_delay",
        "id",
    ]

    # Rides come from the app; the admin only reads them (and may delete test rides).
    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def changelist_view(self, request, extra_context=None):
        rider_id = request.GET.get("user__id__exact")
        rider = get_user_model().objects.filter(pk=rider_id).first() if rider_id and rider_id.isdigit() else None
        if rider is not None:
            extra_context = {**(extra_context or {}), "title": f"Rides of {rider.email}"}
        return super().changelist_view(request, extra_context=extra_context)

    def change_view(self, request, object_id, form_url="", extra_context=None):
        ride = self.get_object(request, object_id)
        route = json.loads(ride.path.geojson) if ride is not None and ride.path is not None else None
        extra_context = {**(extra_context or {}), "route": route}
        return super().change_view(request, object_id, form_url, extra_context=extra_context)

    @admin.display(description="rider", ordering="user__email")
    def rider(self, ride):
        return ride.user.email

    @admin.display(description="duration", ordering="duration_s")
    def duration(self, ride):
        return format_duration(ride.duration_s) if ride.status == Ride.Status.COMPLETED else "–"

    @admin.display(description="distance", ordering="distance_m")
    def distance(self, ride):
        return f"{ride.distance_m / 1000:.2f} km"

    @admin.display(description="avg speed", ordering="avg_speed_kmh")
    def average_speed(self, ride):
        return f"{ride.avg_speed_kmh:.1f} km/h"

    @admin.display(description="max speed", ordering="max_speed_kmh")
    def max_speed(self, ride):
        return f"{ride.max_speed_kmh:.1f} km/h"

    @admin.display(description="synced late", boolean=True, ordering="max_upload_delay_s")
    def synced_late(self, ride):
        return ride.synced_late

    @admin.display(description="longest upload delay")
    def upload_delay(self, ride):
        return format_duration(ride.max_upload_delay_s)
