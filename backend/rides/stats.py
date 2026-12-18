"""Ride statistics, computed in PostGIS from a ride's stored points.

The route is built from the points in time order and measured on the WGS 84
ellipsoid, so distances are geodesic metres. Running it again gives the same
result, which is what makes late or retried uploads safe.
"""

from django.db import connection

# Speeds above this (about 250 km/h) are GPS glitches, not riding.
MAX_PLAUSIBLE_SPEED_MPS = 70

RECOMPUTE_SQL = """
WITH agg AS (
    SELECT
        count(*) AS n,
        CASE
            WHEN count(*) >= 2
            THEN ST_MakeLine(location::geometry ORDER BY recorded_at)::geography
        END AS line,
        max(speed_mps) FILTER (WHERE speed_mps <= %(max_speed)s) AS max_speed_mps,
        max(extract(epoch FROM received_at - recorded_at)) AS max_delay_s
    FROM ride_points
    WHERE ride_id = %(ride_id)s
)
UPDATE rides AS r
SET point_count = agg.n,
    path = agg.line,
    distance_m = coalesce(ST_Length(agg.line), 0),
    duration_s = CASE
        WHEN r.ended_at IS NULL THEN 0
        ELSE round(extract(epoch FROM r.ended_at - r.started_at))::int
    END,
    avg_speed_kmh = CASE
        WHEN r.ended_at IS NOT NULL AND r.ended_at > r.started_at
        THEN coalesce(ST_Length(agg.line), 0) / extract(epoch FROM r.ended_at - r.started_at) * 3.6
        ELSE 0
    END,
    max_speed_kmh = coalesce(agg.max_speed_mps, 0) * 3.6,
    max_upload_delay_s = greatest(coalesce(agg.max_delay_s, 0), 0),
    updated_at = now()
FROM agg
WHERE r.id = %(ride_id)s
"""


def recompute_ride_stats(ride_id):
    with connection.cursor() as cursor:
        cursor.execute(RECOMPUTE_SQL, {"ride_id": ride_id, "max_speed": MAX_PLAUSIBLE_SPEED_MPS})
