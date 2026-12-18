# PostgreSQL 17 with PostGIS 3, built on the official multi-arch postgres image.
# The official postgis/postgis image is amd64-only, so on Apple Silicon it would
# run under emulation; installing PostGIS from the PostgreSQL apt repository
# (already configured in this image) works natively on arm64 and amd64.
FROM postgres:17

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        "postgresql-${PG_MAJOR}-postgis-3" \
        "postgresql-${PG_MAJOR}-postgis-3-scripts" \
    && rm -rf /var/lib/apt/lists/*
