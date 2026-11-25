FROM python:3.11-slim

# Debian security updates. The upstream base tag ships packages behind
# Debian's security archive, and `docker build --pull` does NOT close that --
# it only refreshes a tag that is itself stale. This fixes the image at BUILD
# time, so it is only as fresh as the last rebuild.
RUN apt-get update \
 && apt-get upgrade -y --no-install-recommends \
 && rm -rf /var/lib/apt/lists/*

# The python image's own build tooling is separately stale: `wheel` and
# setuptools' vendored `jaraco.context` each carry a HIGH with a published
# fix. Build-time tools rather than runtime imports, but free to update.
RUN pip install --no-cache-dir --upgrade pip setuptools wheel

WORKDIR /app

# Install curl for healthcheck
RUN apt-get update && apt-get install -y curl && rm -rf /var/lib/apt/lists/*

# Copy requirements first for caching
COPY requirements.txt .

# CACHE BUSTER -- do not remove.
#
# requirements.txt floors the SDK rather than pinning it, which is meant to
# float. But the file never changes, so Docker reuses this layer forever and
# pip never runs again: the floor creates the ILLUSION of floating while the
# layer cache freezes whatever version was current on the day of the last
# source edit.
#
# `--no-cache-dir` below does NOT help: that is pip's download cache, not
# Docker's layer cache.
#
# ADD of a remote URL is re-fetched and compared on every build, so this
# layer -- and the pip install under it -- invalidates exactly when something
# is published to that project, and not otherwise. No build arg to remember,
# no --no-cache: a plain `docker compose build` is enough.
#
# It does mean the build needs PyPI reachable. So does the pip install on the
# next line, so this adds no failure mode that was not already there.
ADD https://pypi.org/pypi/signalwire-sdk/json /tmp/sdk-release.json
RUN pip install --no-cache-dir -r requirements.txt

# Copy application code
COPY . .

# .git is excluded from the build context (see .dockerignore), so the commit is
# passed in and written to a file the app can read. Production sets GIT_REV at
# runtime instead, which takes precedence.
ARG GIT_COMMIT=""
RUN if [ -n "$GIT_COMMIT" ]; then printf '%s' "$GIT_COMMIT" > COMMIT; fi

# Default port
ENV PORT=5000

EXPOSE ${PORT}

RUN useradd -r -m -s /bin/false appuser && chown -R appuser:appuser /app
USER appuser

CMD ["sh", "-c", "gunicorn app:app --bind 0.0.0.0:${PORT} --workers 2 --preload --worker-class uvicorn.workers.UvicornWorker"]
