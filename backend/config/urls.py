from django.contrib import admin
from django.http import JsonResponse
from django.urls import include, path


def health(_request):
    """Unauthenticated check the app uses to see whether the server is reachable."""
    return JsonResponse({"status": "ok"})


admin.site.site_header = "Ride Tracking admin"
admin.site.site_title = "Ride Tracking admin"
admin.site.index_title = "Riders and rides"

urlpatterns = [
    path("admin/", admin.site.urls),
    path("api/health/", health, name="health"),
    path("api/auth/", include("accounts.urls")),
    path("api/", include("rides.urls")),
]
