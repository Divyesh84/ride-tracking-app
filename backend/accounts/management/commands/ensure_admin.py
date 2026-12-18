import os

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand


class Command(BaseCommand):
    help = "Create the staff admin from DJANGO_ADMIN_EMAIL and DJANGO_ADMIN_PASSWORD if it doesn't exist."

    def handle(self, *args, **options):
        email = os.environ.get("DJANGO_ADMIN_EMAIL", "").strip().lower()
        password = os.environ.get("DJANGO_ADMIN_PASSWORD", "")
        if not email or not password:
            self.stdout.write("DJANGO_ADMIN_EMAIL or DJANGO_ADMIN_PASSWORD is not set; no admin created.")
            return

        User = get_user_model()
        if User.objects.filter(username=email).exists():
            self.stdout.write(f"Admin {email} already exists.")
            return

        User.objects.create_superuser(username=email, email=email, password=password)
        self.stdout.write(self.style.SUCCESS(f"Created admin {email}."))
