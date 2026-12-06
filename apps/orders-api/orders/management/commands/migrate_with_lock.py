"""
`python manage.py migrate_with_lock`

Every task runs migrations when it starts. During a rolling deploy ECS can
start two new tasks at the same moment, and two `migrate` runs at once can
collide. On MySQL we take a named lock (GET_LOCK) first, so only one task
migrates at a time and the other waits, then finds nothing left to do.
"""

from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandError
from django.db import connection

LOCK_NAME = "orders_api_migrate"
LOCK_TIMEOUT_SECONDS = 120


class Command(BaseCommand):
    help = "Run migrations while holding a MySQL named lock."

    def handle(self, *args, **options):
        if connection.vendor != "mysql":
            call_command("migrate", interactive=False)
            return

        with connection.cursor() as cursor:
            cursor.execute("SELECT GET_LOCK(%s, %s)", [LOCK_NAME, LOCK_TIMEOUT_SECONDS])
            (got_lock,) = cursor.fetchone()
            if got_lock != 1:
                raise CommandError(f"Could not get migration lock in {LOCK_TIMEOUT_SECONDS}s")
            try:
                call_command("migrate", interactive=False)
            finally:
                cursor.execute("SELECT RELEASE_LOCK(%s)", [LOCK_NAME])
