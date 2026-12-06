#!/bin/sh
# Container start: migrate the DB, then hand PID 1 to gunicorn (exec) so it
# receives SIGTERM from ECS directly and shuts down cleanly.
set -e

# One-off commands (e.g. `aws ecs run-task` with a command override, or
# `docker compose run orders-api python manage.py shell`) run as given,
# without migrating or starting the web server.
if [ "$#" -gt 0 ]; then
  exec "$@"
fi

if [ "${RUN_MIGRATIONS:-true}" = "true" ]; then
  python manage.py migrate_with_lock
fi

exec gunicorn orders_api.wsgi:application \
  --bind "0.0.0.0:${PORT:-8000}" \
  --workers "${GUNICORN_WORKERS:-2}" \
  --access-logfile - \
  --error-logfile -
