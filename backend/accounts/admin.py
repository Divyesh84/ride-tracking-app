from django.contrib import admin
from django.contrib.admin.exceptions import NotRegistered
from django.db.models import Count, Q, Sum
from django.urls import reverse
from django.utils.html import format_html
from rest_framework.authtoken.models import TokenProxy

from .models import Rider

COMPLETED = Q(rides__status="completed")

# API tokens are credentials; there's no reason to show them in the admin.
try:
    admin.site.unregister(TokenProxy)
except NotRegistered:
    pass


@admin.register(Rider)
class RiderAdmin(admin.ModelAdmin):
    list_display = ["email", "name", "completed_rides", "total_km", "view_rides", "date_joined"]
    search_fields = ["email", "first_name"]
    ordering = ["-date_joined"]
    fields = ["email", "first_name", "date_joined", "last_login", "is_active"]
    readonly_fields = ["email", "first_name", "date_joined", "last_login"]

    def get_queryset(self, request):
        return (
            super()
            .get_queryset(request)
            .filter(is_staff=False)
            .annotate(
                completed_ride_count=Count("rides", filter=COMPLETED),
                completed_distance_m=Sum("rides__distance_m", filter=COMPLETED),
            )
        )

    def has_add_permission(self, request):
        return False  # Riders sign up in the app.

    @admin.display(description="name", ordering="first_name")
    def name(self, rider):
        return rider.first_name

    @admin.display(description="completed rides", ordering="completed_ride_count")
    def completed_rides(self, rider):
        return rider.completed_ride_count

    @admin.display(description="total distance", ordering="completed_distance_m")
    def total_km(self, rider):
        return f"{(rider.completed_distance_m or 0) / 1000:.1f} km"

    @admin.display(description="")
    def view_rides(self, rider):
        url = reverse("admin:rides_ride_changelist") + f"?user__id__exact={rider.pk}"
        return format_html('<a href="{}">View rides</a>', url)
