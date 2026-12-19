# Ride Tracking App

A Flutter app that starts and stops bike and bicycle rides automatically, logs GPS coordinates to a Django backend, keeps working offline, and an admin panel where staff review each rider's completed rides.

## Repository layout

| Path | Contents |
| --- | --- |
| `mobile/` | Flutter app for Android and iOS (Flutter 3.50.1, pinned with FVM in `mobile/.fvmrc`) |
| `backend/` | Django + Django REST Framework + GeoDjango API and admin panel |
| `docker/db/` | PostgreSQL 17 + PostGIS image (native on Apple Silicon and Intel) |
| `docker-compose.yml` | The database and the backend, started with one command |

## Quick start

### Backend

Needs Docker (Docker Desktop or OrbStack).

```bash
docker compose up --build
```

- API: http://localhost:8000/api/
- Admin panel: http://localhost:8000/admin/ (username `admin@example.com`, password `admin12345`)

The defaults live in `docker-compose.yml`; copy `.env.example` to `.env` to change them.

To see the admin panel before recording a real ride, load a demo rider with three completed rides:

```bash
docker compose exec web python manage.py seed_demo
```

In the admin, **Riders** lists each rider's completed rides and total distance, with a link to their rides. **Rides** shows completed rides by default (filter by status, start and end mode, or date), and each ride's page draws its route on an OpenStreetMap map. Rides are read-only there, since only the app creates them.

Run the backend tests:

```bash
docker compose run --rm web pytest
```

### Mobile app

```bash
cd mobile
fvm flutter pub get   # or plain `flutter` if your Flutter is 3.50.1
fvm flutter test
fvm flutter run
```

On an emulator or simulator the app talks to the backend on your Mac: the Android emulator at `http://10.0.2.2:8000`, the iOS Simulator at `http://localhost:8000`. The login screen shows which address it uses.

On a real phone, expose the backend through a tunnel and pass its address:

```bash
brew install cloudflared
cloudflared tunnel --url http://localhost:8000    # prints https://<name>.trycloudflare.com
fvm flutter run --dart-define=API_BASE_URL=https://<name>.trycloudflare.com
```

To try automatic start and stop without riding, simulate a route: in the iOS Simulator, **Features → Location → City Bicycle Ride**; in the Android emulator, **Extended controls → Location → Routes**. Switch the location back to a fixed point, and the ride ends 3 minutes later.

## API

Every ride endpoint needs the header `Authorization: Token <token>`. Each write is idempotent, so the app can retry any request after a dropped connection.

| Method | Path | Purpose |
| --- | --- | --- |
| `POST` | `/api/auth/register/` | `{email, password, name}` → `{token, rider}` |
| `POST` | `/api/auth/login/` | `{email, password}` → `{token, rider}` |
| `GET` | `/api/auth/me/` | The signed-in rider (checks a saved token) |
| `GET` | `/api/health/` | Reachability check, no token needed |
| `GET` | `/api/rides/` | The rider's own rides, newest first, 50 per page |
| `GET`, `PUT` | `/api/rides/{uuid}/` | Read a ride, or create/update it (upsert on the UUID the phone generated) |
| `POST` | `/api/rides/{uuid}/points/` | Up to 500 points; points already stored are skipped → `{accepted, duplicates}` |

Start or finish a ride:

```json
PUT /api/rides/7f3c9a2e-4b1d-4c8e-9f6a-2d5e8b1c0a47/
{
  "started_at": "2026-12-19T04:12:05.120Z",
  "ended_at": "2026-12-19T04:42:10.000Z",
  "status": "completed",
  "start_mode": "auto",
  "end_mode": "auto"
}
```

Upload points:

```json
POST /api/rides/7f3c9a2e-4b1d-4c8e-9f6a-2d5e8b1c0a47/points/
{
  "points": [
    {"recorded_at": "2026-12-19T04:12:05.120Z", "lat": 23.0225, "lng": 72.5714,
     "accuracy_m": 6.5, "speed_mps": 4.2, "heading_deg": 87.0, "altitude_m": 53.1}
  ]
}
```

When a ride completes, PostGIS builds its route from the points in time order and measures it on the WGS 84 ellipsoid (`backend/rides/stats.py`). Points that arrive after completion update the stats.

## Architecture and decisions

Coming soon.

## Future scope

Coming soon.
