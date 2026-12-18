from datetime import datetime, timedelta, timezone

import pytest
from django.contrib.auth import get_user_model
from rest_framework.authtoken.models import Token
from rest_framework.test import APIClient

START = datetime(2026, 12, 19, 4, 0, tzinfo=timezone.utc)


def iso(moment):
    return moment.isoformat().replace("+00:00", "Z")


def start_payload(**overrides):
    payload = {"started_at": iso(START), "status": "active", "start_mode": "auto"}
    payload.update(overrides)
    return payload


def complete_payload(minutes=10, **overrides):
    payload = {
        "started_at": iso(START),
        "ended_at": iso(START + timedelta(minutes=minutes)),
        "status": "completed",
        "start_mode": "auto",
        "end_mode": "auto",
    }
    payload.update(overrides)
    return payload


def points_north(count, first=0, step_deg=0.001, every_s=5, speed_mps=4.0):
    """Points heading due north along the prime meridian from the equator."""
    return [
        {
            "recorded_at": iso(START + timedelta(seconds=index * every_s)),
            "lat": index * step_deg,
            "lng": 0.0,
            "accuracy_m": 5.0,
            "speed_mps": speed_mps,
        }
        for index in range(first, first + count)
    ]


@pytest.fixture
def api_client():
    return APIClient()


@pytest.fixture
def make_rider(db):
    """Create a rider and return (user, API client signed in as them)."""

    def _make(email="rider@example.com"):
        user = get_user_model().objects.create_user(
            username=email, email=email, password="pedal-power-42", first_name="Rider"
        )
        token = Token.objects.create(user=user)
        client = APIClient()
        client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")
        return user, client

    return _make
