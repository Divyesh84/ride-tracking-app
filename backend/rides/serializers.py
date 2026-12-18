from rest_framework import serializers

from .models import Ride

MAX_POINTS_PER_BATCH = 500


class RideSerializer(serializers.ModelSerializer):
    class Meta:
        model = Ride
        fields = [
            "id",
            "status",
            "started_at",
            "ended_at",
            "start_mode",
            "end_mode",
            "distance_m",
            "duration_s",
            "avg_speed_kmh",
            "max_speed_kmh",
            "point_count",
        ]
        read_only_fields = fields


class RideUpsertSerializer(serializers.Serializer):
    """Body of PUT /api/rides/{id}/: the ride's state as the phone knows it."""

    started_at = serializers.DateTimeField()
    ended_at = serializers.DateTimeField(required=False, allow_null=True)
    status = serializers.ChoiceField(choices=Ride.Status.choices)
    start_mode = serializers.ChoiceField(choices=Ride.StartMode.choices)
    end_mode = serializers.ChoiceField(
        choices=Ride.EndMode.choices, required=False, allow_null=True, allow_blank=True
    )

    def validate(self, attrs):
        if attrs["status"] == Ride.Status.COMPLETED:
            if attrs.get("ended_at") is None:
                raise serializers.ValidationError({"ended_at": "A completed ride needs ended_at."})
            if not attrs.get("end_mode"):
                raise serializers.ValidationError({"end_mode": "A completed ride needs end_mode."})
            if attrs["ended_at"] < attrs["started_at"]:
                raise serializers.ValidationError({"ended_at": "ended_at can't be before started_at."})
        return attrs


class PointSerializer(serializers.Serializer):
    recorded_at = serializers.DateTimeField()
    lat = serializers.FloatField(min_value=-90, max_value=90)
    lng = serializers.FloatField(min_value=-180, max_value=180)
    accuracy_m = serializers.FloatField(required=False, allow_null=True, min_value=0)
    # iOS and Android report -1 for an unknown speed or heading, so negatives are allowed here
    # and stored as unknown by the view.
    speed_mps = serializers.FloatField(required=False, allow_null=True)
    heading_deg = serializers.FloatField(required=False, allow_null=True)
    altitude_m = serializers.FloatField(required=False, allow_null=True)


class PointBatchSerializer(serializers.Serializer):
    points = PointSerializer(many=True, allow_empty=False, max_length=MAX_POINTS_PER_BATCH)
