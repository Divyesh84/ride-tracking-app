from django.contrib.auth.models import User


class Rider(User):
    """Riders are ordinary users; this proxy gives them their own admin section."""

    class Meta:
        proxy = True
        verbose_name = "rider"
        verbose_name_plural = "riders"
