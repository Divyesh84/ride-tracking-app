from django.urls import path

from .views import RideDetailView, RideListView, RidePointsView

urlpatterns = [
    path("rides/", RideListView.as_view(), name="ride-list"),
    path("rides/<uuid:ride_id>/", RideDetailView.as_view(), name="ride-detail"),
    path("rides/<uuid:ride_id>/points/", RidePointsView.as_view(), name="ride-points"),
]
