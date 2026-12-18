import uuid

import pytest
from django.contrib.auth import get_user_model
from django.core.management import call_command

from rides.models import Ride
from tests.conftest import complete_payload, points_north, start_payload

pytestmark = pytest.mark.django_db


@pytest.fixture
def staff_client(client):
    admin = get_user_model().objects.create_superuser(
        username="admin@example.com", email="admin@example.com", password="admin12345"
    )
    client.force_login(admin)
    return client


def finished_ride(api, points):
    ride_id = uuid.uuid4()
    api.put(f"/api/rides/{ride_id}/", start_payload(), format="json")
    if points:
        api.post(f"/api/rides/{ride_id}/points/", {"points": points}, format="json")
    api.put(f"/api/rides/{ride_id}/", complete_payload(), format="json")
    return ride_id


def test_riders_list_shows_ride_totals_and_a_link_to_their_rides(staff_client, make_rider):
    rider, api = make_rider("asha@example.com")
    finished_ride(api, points_north(11))

    response = staff_client.get("/admin/accounts/rider/")

    page = response.content.decode()
    assert "1.1 km" in page
    assert f"?user__id__exact={rider.pk}" in page
    # Staff accounts aren't riders, so only Asha is listed.
    assert [listed.email for listed in response.context["cl"].queryset] == ["asha@example.com"]


def test_rides_list_shows_completed_rides_by_default(staff_client, make_rider):
    _, api = make_rider()
    done = finished_ride(api, points_north(3))
    in_progress = uuid.uuid4()
    api.put(f"/api/rides/{in_progress}/", start_payload(), format="json")

    default = staff_client.get("/admin/rides/ride/")
    everything = staff_client.get("/admin/rides/ride/?status=all")

    assert default.status_code == 200
    assert list(default.context["cl"].queryset) == [Ride.objects.get(pk=done)]
    assert {ride.pk for ride in everything.context["cl"].queryset} == {done, in_progress}


def test_rides_list_filters_to_one_rider_from_the_riders_link(staff_client, make_rider):
    asha, asha_api = make_rider("asha@example.com")
    _, ravi_api = make_rider("ravi@example.com")
    ashas_ride = finished_ride(asha_api, points_north(3))
    finished_ride(ravi_api, points_north(3))

    response = staff_client.get(f"/admin/rides/ride/?user__id__exact={asha.pk}")

    assert response.status_code == 200
    assert [ride.pk for ride in response.context["cl"].queryset] == [ashas_ride]
    assert "Rides of asha@example.com" in response.content.decode()


def test_ride_page_draws_the_route_on_a_map(staff_client, make_rider):
    _, api = make_rider()
    ride_id = finished_ride(api, points_north(11))

    response = staff_client.get(f"/admin/rides/ride/{ride_id}/change/")

    page = response.content.decode()
    assert response.status_code == 200
    assert 'id="ride-map"' in page
    assert response.context["route"]["type"] == "LineString"
    assert len(response.context["route"]["coordinates"]) == 11


def test_ride_page_without_a_route_says_so(staff_client, make_rider):
    _, api = make_rider()
    ride_id = finished_ride(api, points_north(1))

    page = staff_client.get(f"/admin/rides/ride/{ride_id}/change/").content.decode()

    assert "No route yet" in page
    assert 'id="ride-map"' not in page


def test_rides_are_read_only_in_the_admin(staff_client, make_rider):
    _, api = make_rider()
    ride_id = finished_ride(api, points_north(3))

    page = staff_client.get(f"/admin/rides/ride/{ride_id}/change/").content.decode()

    assert 'name="_save"' not in page
    assert staff_client.get("/admin/rides/ride/add/").status_code == 403


def test_api_tokens_are_not_shown_in_the_admin(staff_client):
    assert staff_client.get("/admin/authtoken/tokenproxy/").status_code == 404


def test_seed_demo_creates_three_completed_rides_and_can_run_again(staff_client):
    call_command("seed_demo")
    call_command("seed_demo")

    rides = Ride.objects.filter(user__username="demo.rider@example.com")
    assert rides.count() == 3
    assert all(ride.status == "completed" and ride.distance_m > 1000 for ride in rides)
    assert sum(ride.synced_late for ride in rides) == 1
    assert staff_client.get("/admin/rides/ride/").status_code == 200
