FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 MALLOC_ARENA_MAX=2 OMP_NUM_THREADS=1 YOLO_CONFIG_DIR=/app/.config/Ultralytics YOLO_OFFLINE=true

WORKDIR /app

# The OpenCV wheel bundled with Ultralytics links to these runtime libraries.
# Install only shared libraries (no build toolchain) and remove apt metadata to
# keep the Render image small.
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libgl1 \
        libglib2.0-0 \
        libgomp1 \
        libxcb1 \
        libxext6 \
        libxrender1 \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir torch torchvision --index-url https://download.pytorch.org/whl/cpu \
    && pip install --no-cache-dir -r requirements.txt \
    && python -c "from ultralytics.utils.checks import check_font; check_font()"
COPY . .
EXPOSE 8000
CMD ["sh", "-c", "alembic upgrade head && echo '[STARTUP] Alembic complete' && uvicorn main:app --host 0.0.0.0 --port ${PORT:-8000}"]
