# Ride Tracking App

A Flutter app that starts and stops bike and bicycle rides automatically, logs GPS coordinates to a Django backend, keeps working offline, and an admin panel where staff review each rider's completed rides.

## Repository layout

| Path | Contents |
| --- | --- |
| `mobile/` | Flutter app for Android and iOS (Flutter 3.50.1, pinned with FVM in `mobile/.fvmrc`) |
| `backend/` | Django + Django REST Framework + GeoDjango API and admin panel |
| `docker-compose.yml` | PostgreSQL with PostGIS, and the backend, started with one command |

## Quick start

### Backend

Coming with the backend.

### Mobile app

```bash
cd mobile
fvm flutter pub get   # or plain `flutter` if your Flutter is 3.50.1
fvm flutter run
```

## Architecture and decisions

Coming soon.

## Future scope

Coming soon.
