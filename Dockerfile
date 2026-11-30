# hadolint global ignore=SC1090,SC1091

# Cython builder stage
FROM python:3.12 AS cython-builder

WORKDIR /build

# Copy and install requirements first (better caching)
COPY requirements.txt WebHostLib/requirements.txt

RUN pip install --no-cache-dir -r \
    WebHostLib/requirements.txt \
    "setuptools>=75,<81"

COPY _speedups.pyx .
COPY intset.h .

RUN cythonize -b -i _speedups.pyx

# Archipelago
FROM python:3.12-slim-bookworm AS archipelago
ARG TARGETARCH
ENV VIRTUAL_ENV=/opt/venv
ENV PYTHONUNBUFFERED=1
WORKDIR /app

# Install requirements
# hadolint ignore=DL3008
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    git \
    gcc=4:12.2.0-3 \
    libc6-dev \
    libtk8.6=8.6.13-2 \
    g++=4:12.2.0-3 \
    pkg-config \
    libcairo2 \
    libcairo2-dev \
    curl && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Create and activate venv
RUN python -m venv $VIRTUAL_ENV; \
    . $VIRTUAL_ENV/bin/activate

# Copy and install requirements first (better caching)
COPY WebHostLib/requirements.txt WebHostLib/requirements.txt

RUN pip install --no-cache-dir -r \
    WebHostLib/requirements.txt \
    gunicorn==23.0.0

COPY . .

COPY --from=cython-builder /build/*.so ./

# Duplicate deploy/ to a path outside of /app. The deploy compose file mounts
# a persistent volume over /app, which after its first creation permanently
# shadows that path with whatever was there at the time - later image
# rebuilds change /app/deploy on disk, but the running container never sees
# it. /deploy lives outside the mount, so it always reflects the image that's
# actually running.
COPY deploy /deploy

# Install core requirements explicitly: ModuleUpdate ignores pip failures, which
# would produce an image that builds but can't start.
RUN pip install --no-cache-dir -r requirements.txt

# Run ModuleUpdate
RUN python ModuleUpdate.py -y

# Purge unneeded packages
RUN apt-get purge -y \
    git \
    gcc \
    libc6-dev \
    pkg-config \
    libcairo2-dev \
    g++ && \
    apt-get autoremove -y

# Define health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=40s --retries=3 \
    CMD curl -f http://localhost:${PORT:-80} || exit 1

# Ensure no runtime ModuleUpdate.
ENV SKIP_REQUIREMENTS_UPDATE=true

ENTRYPOINT [ "python", "WebHost.py" ]
