import pytest

pytestmark = pytest.mark.django_db

ASHA = {"email": "Asha@Example.com", "password": "pedal-power-42", "name": "Asha"}


def test_register_returns_a_working_token(api_client):
    response = api_client.post("/api/auth/register/", ASHA, format="json")

    assert response.status_code == 201
    assert response.data["rider"]["email"] == "asha@example.com"
    assert response.data["rider"]["name"] == "Asha"
    api_client.credentials(HTTP_AUTHORIZATION=f"Token {response.data['token']}")
    assert api_client.get("/api/auth/me/").data["email"] == "asha@example.com"


def test_register_rejects_an_email_already_used_in_any_case(api_client):
    api_client.post("/api/auth/register/", ASHA, format="json")

    response = api_client.post("/api/auth/register/", {**ASHA, "email": "ASHA@example.com"}, format="json")

    assert response.status_code == 400
    assert "email" in response.data


def test_register_rejects_a_weak_password(api_client):
    response = api_client.post("/api/auth/register/", {**ASHA, "password": "12345678"}, format="json")

    assert response.status_code == 400
    assert "password" in response.data


def test_login_returns_the_riders_token(api_client):
    registered = api_client.post("/api/auth/register/", ASHA, format="json")

    response = api_client.post(
        "/api/auth/login/", {"email": "asha@example.com", "password": ASHA["password"]}, format="json"
    )

    assert response.status_code == 200
    assert response.data["token"] == registered.data["token"]


def test_login_rejects_a_wrong_password(api_client):
    api_client.post("/api/auth/register/", ASHA, format="json")

    response = api_client.post(
        "/api/auth/login/", {"email": "asha@example.com", "password": "not-the-password"}, format="json"
    )

    assert response.status_code == 400


def test_ride_endpoints_need_a_token(api_client):
    assert api_client.get("/api/rides/").status_code == 401


def test_health_needs_no_token(api_client):
    response = api_client.get("/api/health/")

    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
