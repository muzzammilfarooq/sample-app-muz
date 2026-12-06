# syntax=docker/dockerfile:1

# ---------- Stage 1: builder ----------
# mysqlclient is a C extension, so it needs a compiler and MySQL headers to
# install. We do that here and copy only the finished virtualenv forward, so
# gcc and the -dev headers never reach the final image.
FROM python:3.12-slim AS builder

RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential default-libmysqlclient-dev pkg-config \
 && rm -rf /var/lib/apt/lists/*

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt


# ---------- Stage 2: runtime ----------
FROM python:3.12-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH"

# Runtime needs only the shared MySQL client library, not the headers.
RUN apt-get update \
 && apt-get install -y --no-install-recommends libmariadb3 \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd --system --gid 10001 app \
 && useradd --system --uid 10001 --gid app --no-create-home --shell /usr/sbin/nologin app

COPY --from=builder /opt/venv /opt/venv

WORKDIR /app
# Code is owned by root and read-only for the app user: a compromised process
# cannot rewrite its own code.
COPY . .

USER 10001:10001
EXPOSE 8000

ENTRYPOINT ["./entrypoint.sh"]
