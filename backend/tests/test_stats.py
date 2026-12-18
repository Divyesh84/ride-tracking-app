import uuid
from datetime import timedelta

import pytest

from rides.models import Ride, RidePoint
from rides.stats import recompute_ride_stats
from tests.conftest import complete_payload, points_north, start_payload

pytestmark = pytest.mark.django_db

# 0.01 degrees of latitude from the equator, measured on the WGS 84 ellipsoid.
# (A sphere would give about 1,111.95 m, so this also proves the ellipsoid is used.)
METRES_IN_0_01_DEG_LAT = 1105.74


def ride_with_points(client, points):
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    client.post(f"/api/rides/{ride_id}/points/", {"points": points}, format="json")
    return ride_id


def test_completing_a_ride_computes_its_stats(make_rider):
    _, client = make_rider()
    ride_id = ride_with_points(client, points_north(11))  # 10 steps of 0.001 degrees

    ride = client.put(f"/api/rides/{ride_id}/", complete_payload(minutes=10), format="json").data

    assert ride["distance_m"] == pytest.approx(METRES_IN_0_01_DEG_LAT, abs=0.5)
    assert ride["duration_s"] == 600
    assert ride["avg_speed_kmh"] == pytest.approx(METRES_IN_0_01_DEG_LAT / 600 * 3.6, abs=0.01)
    assert ride["max_speed_kmh"] == pytest.approx(4.0 * 3.6)
    assert ride["point_count"] == 11
    assert Ride.objects.get(pk=ride_id).path.num_points == 11


def test_the_route_follows_time_order_not_upload_order(make_rider):
    _, client = make_rider()
    ride_id = ride_with_points(client, list(reversed(points_north(11))))

    ride = client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json").data

    assert ride["distance_m"] == pytest.approx(METRES_IN_0_01_DEG_LAT, abs=0.5)


def test_points_arriving_after_completion_update_the_stats(make_rider):
    _, client = make_rider()
    ride_id = ride_with_points(client, points_north(6))
    halfway = client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json").data

    client.post(f"/api/rides/{ride_id}/points/", {"points": points_north(5, first=6)}, format="json")

    ride = client.get(f"/api/rides/{ride_id}/").data
    assert halfway["distance_m"] == pytest.approx(METRES_IN_0_01_DEG_LAT / 2, abs=0.5)
    assert ride["distance_m"] == pytest.approx(METRES_IN_0_01_DEG_LAT, abs=0.5)
    assert ride["point_count"] == 11


def test_a_ride_with_one_point_has_no_route_and_no_distance(make_rider):
    _, client = make_rider()
    ride_id = ride_with_points(client, points_north(1))

    ride = client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json").data

    assert ride["distance_m"] == 0
    assert ride["point_count"] == 1
    assert Ride.objects.get(pk=ride_id).path is None


def test_impossible_speeds_are_ignored_for_max_speed(make_rider):
    _, client = make_rider()
    points = points_north(3)
    points[1]["speed_mps"] = 200.0  # a GPS glitch, about 720 km/h
    ride_id = ride_with_points(client, points)

    ride = client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json").data

    assert ride["max_speed_kmh"] == pytest.approx(4.0 * 3.6)


def set_upload_delay(ride_id, delay):
    for point in RidePoint.objects.filter(ride_id=ride_id):
        point.received_at = point.recorded_at + delay
        point.save(update_fields=["received_at"])
    recompute_ride_stats(ride_id)
    return Ride.objects.get(pk=ride_id)


def test_points_uploaded_long_after_recording_mark_the_ride_synced_late(make_rider):
    _, client = make_rider()
    ride_id = ride_with_points(client, points_north(3))
    client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json")

    uploaded_while_riding = set_upload_delay(ride_id, timedelta(seconds=20))
    buffered_offline = set_upload_delay(ride_id, timedelta(hours=1))

    assert uploaded_while_riding.synced_late is False
    assert buffered_offline.synced_late is True
    assert buffered_offline.max_upload_delay_s == pytest.approx(3600)


def test_stats_are_stable_when_recomputed(make_rider):
    _, client = make_rider()
    ride_id = ride_with_points(client, points_north(11))
    client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json")
    before = Ride.objects.get(pk=ride_id)

    recompute_ride_stats(ride_id)

    after = Ride.objects.get(pk=ride_id)
    assert (after.distance_m, after.duration_s, after.point_count) == (
        before.distance_m,
        before.duration_s,
        before.point_count,
    )
