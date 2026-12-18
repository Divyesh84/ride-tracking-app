import uuid

import pytest

from rides.models import Ride, RidePoint
from tests.conftest import complete_payload, points_north, start_payload

pytestmark = pytest.mark.django_db


def test_put_creates_a_ride_and_a_retry_changes_nothing(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()

    first = client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    retry = client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")

    assert first.status_code == 201
    assert retry.status_code == 200
    assert Ride.objects.count() == 1
    assert Ride.objects.get().status == "active"


def test_a_ride_can_be_created_already_completed(make_rider):
    """A ride recorded entirely offline reaches the server for the first time completed."""
    _, client = make_rider()

    response = client.put(f"/api/rides/{uuid.uuid4()}/", complete_payload(), format="json")

    assert response.status_code == 201
    assert response.data["status"] == "completed"


def test_a_stale_start_never_reopens_a_completed_ride(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", complete_payload(), format="json")

    stale = client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")

    assert stale.status_code == 200
    assert stale.data["status"] == "completed"
    assert Ride.objects.get(pk=ride_id).ended_at is not None


def test_completing_needs_an_end_time_and_mode(make_rider):
    _, client = make_rider()

    no_end = client.put(f"/api/rides/{uuid.uuid4()}/", start_payload(status="completed"), format="json")
    no_mode = client.put(f"/api/rides/{uuid.uuid4()}/", complete_payload(end_mode=None), format="json")

    assert no_end.status_code == 400 and "ended_at" in no_end.data
    assert no_mode.status_code == 400 and "end_mode" in no_mode.data


def test_a_ride_cant_end_before_it_starts(make_rider):
    _, client = make_rider()

    response = client.put(f"/api/rides/{uuid.uuid4()}/", complete_payload(minutes=-5), format="json")

    assert response.status_code == 400


def test_the_same_batch_twice_is_stored_once(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    batch = {"points": points_north(20)}

    first = client.post(f"/api/rides/{ride_id}/points/", batch, format="json")
    retry = client.post(f"/api/rides/{ride_id}/points/", batch, format="json")

    assert first.data == {"accepted": 20, "duplicates": 0}
    assert retry.data == {"accepted": 0, "duplicates": 20}
    assert RidePoint.objects.filter(ride_id=ride_id).count() == 20


def test_overlapping_batches_add_only_the_new_points(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    client.post(f"/api/rides/{ride_id}/points/", {"points": points_north(10)}, format="json")

    response = client.post(f"/api/rides/{ride_id}/points/", {"points": points_north(10, first=5)}, format="json")

    assert response.data == {"accepted": 5, "duplicates": 5}
    assert RidePoint.objects.filter(ride_id=ride_id).count() == 15


def test_a_batch_over_500_points_is_rejected(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")

    response = client.post(f"/api/rides/{ride_id}/points/", {"points": points_north(501)}, format="json")

    assert response.status_code == 400
    assert RidePoint.objects.count() == 0


def test_out_of_range_coordinates_are_rejected(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    point = {**points_north(1)[0], "lat": 91}

    response = client.post(f"/api/rides/{ride_id}/points/", {"points": [point]}, format="json")

    assert response.status_code == 400


def test_points_are_stored_longitude_first(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    point = {**points_north(1)[0], "lat": 23.0225, "lng": 72.5714}

    client.post(f"/api/rides/{ride_id}/points/", {"points": [point]}, format="json")

    location = RidePoint.objects.get().location
    assert (location.y, location.x) == pytest.approx((23.0225, 72.5714))


def test_unknown_speed_and_heading_are_stored_as_unknown(make_rider):
    _, client = make_rider()
    ride_id = uuid.uuid4()
    client.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    point = {**points_north(1)[0], "speed_mps": -1, "heading_deg": -1}

    client.post(f"/api/rides/{ride_id}/points/", {"points": [point]}, format="json")

    stored = RidePoint.objects.get()
    assert stored.speed_mps is None
    assert stored.heading_deg is None


def test_points_for_an_unknown_ride_are_not_found(make_rider):
    _, client = make_rider()

    response = client.post(f"/api/rides/{uuid.uuid4()}/points/", {"points": points_north(2)}, format="json")

    assert response.status_code == 404


def test_another_riders_ride_is_not_found_and_not_changed(make_rider):
    _, owner = make_rider("owner@example.com")
    _, other = make_rider("other@example.com")
    ride_id = uuid.uuid4()
    owner.put(f"/api/rides/{ride_id}/", start_payload(), format="json")

    assert other.get(f"/api/rides/{ride_id}/").status_code == 404
    assert other.put(f"/api/rides/{ride_id}/", complete_payload(), format="json").status_code == 404
    assert other.post(f"/api/rides/{ride_id}/points/", {"points": points_north(2)}, format="json").status_code == 404
    assert Ride.objects.get(pk=ride_id).status == "active"
    assert RidePoint.objects.count() == 0


def test_the_ride_list_shows_only_the_riders_own_rides(make_rider):
    _, rider = make_rider("rider@example.com")
    _, other = make_rider("other@example.com")
    mine = uuid.uuid4()
    rider.put(f"/api/rides/{mine}/", start_payload(), format="json")
    other.put(f"/api/rides/{uuid.uuid4()}/", start_payload(), format="json")

    response = rider.get("/api/rides/")

    assert response.status_code == 200
    assert [ride["id"] for ride in response.data["results"]] == [str(mine)]
