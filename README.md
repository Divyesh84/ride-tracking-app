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

## How it works

The app is local-first: every GPS fix is saved in SQLite on the phone, and a sync worker uploads whatever is waiting. Being offline just means the queue grows.

```
Phone (Flutter)                                          Backend (Docker Compose)
location stream → ride detector → SQLite outbox → sync worker ──HTTPS──▶ Django REST API → PostgreSQL + PostGIS
                                                                          Django admin ◀── staff in a browser
```

**Automatic start and stop** (`mobile/lib/features/tracking/ride_detector.dart`)

- A ride starts after 20 s above 10 km/h. The fixes from those 20 s become its first points.
- It stops after 3 minutes below 3 km/h, so a traffic signal doesn't split a ride. The end time is the last moving fix.
- Fixes less accurate than 30 m, and jumps implying more than 150 km/h, are ignored.
- Manual rides: auto-stop arms only after the first movement. After Stop, auto-start waits until the phone has been still for 60 s.
- Tracking starts when the app opens and continues with the screen off, through an Android location foreground service and iOS background location updates. Because it starts in the foreground, "while using the app" permission is enough.

**Offline and sync** (`mobile/lib/features/sync/`)

- Rides get a UUID on the phone, so they exist before the server sees them.
- Upload order: the ride (an idempotent PUT), then its points in batches of up to 500 (duplicates skipped by a unique constraint), then its completion. Every request is safe to retry.
- Uploads run every 30 s, when the network comes back, when a ride starts or ends, and when the app returns to the front. Failures back off from 5 s to 5 minutes.
- A ride left active when the app was killed is closed at its last point on the next launch (`end_mode: recovered`).

**Backend** (`backend/`): when a ride completes, PostGIS builds its route and measures it on the WGS 84 ellipsoid; late points trigger a recompute.

## Decisions

| Area | Choice | Why |
| --- | --- | --- |
| Backend | Django + DRF + GeoDjango | Rider auth, the admin panel and geospatial support are part of the framework, so most of the one-day timebox went to the app |
| Database | PostgreSQL + PostGIS | Riders, rides and points are relational; unique constraints make retried uploads exactly-once; PostGIS gives geodesic distance and route lines |
| Admin panel | Django admin with a Leaflet map | Login, lists, filters and search out of the box, where a separate panel would have cost 3–4 hours |
| Ride detection | GPS speed rules | Behaves the same on Android and iOS, and can be tested with simulated routes |
| App state | flutter_bloc + get_it | Ride state changes on events (fixes, timer ticks, buttons); the detector itself is plain Dart and unit-tested |
| Local storage | sqflite | The outbox needs ordered queries, such as "the oldest waiting points of one ride" |

## Tests

- Backend: 36 pytest tests against PostGIS (`docker compose run --rm web pytest`): idempotent uploads, ownership, geodesic distance, late points, admin pages.
- Mobile: `fvm flutter test` covers the ride detector's rules and the sync worker's order, retries and failure handling.

## Known limitations

- Rides are detected while the app is running (opened, not force-closed); a ride can't start while the app is closed.
- GPS stays on while waiting for a ride, which costs battery.
- A car or bus ride counts as a ride: speed alone can't tell vehicles apart.
- Some Android phones (Xiaomi, Oppo, Vivo) stop background apps unless battery optimisation is turned off for the app.
- The auth token is stored with `shared_preferences`, not the Keychain or Keystore.
- The backend address is fixed at build time (`--dart-define=API_BASE_URL=...`).
- `connectivity_plus` is pinned to 7.3.1, because newer versions conflict with geolocator's Linux plugin; `compileSdk` is 37 for `permission_handler` 13.

## Future scope

- **Detection and battery:** activity recognition (Android) and Core Motion (iOS) to keep GPS off until the rider moves; starting rides while the app is closed; adaptive sampling and path smoothing; telling bicycles, motorbikes and cars apart.
- **Reliability:** background uploads after the app is closed (WorkManager, BGTaskScheduler); a prompt to exempt the app from battery optimisation; compressed upload batches.
- **Backend and data:** spatial indexes and queries (rides through an area, heatmaps); route simplification for long rides; partitioning or TimescaleDB as points grow; Celery for post-ride processing; JWT with refresh tokens; data retention and export.
- **Admin and product:** live tracking of active rides; an analytics dashboard; ride history from the server in the app; a server address setting in the app.
- **Security and operations:** token in the Keychain/Keystore; cloud deployment with CI/CD; error reporting and monitoring.
