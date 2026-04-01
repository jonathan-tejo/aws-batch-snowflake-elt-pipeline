# ─── Build stage ─────────────────────────────────────────────────────────────
FROM python:3.11-slim AS builder

WORKDIR /build

COPY requirements.txt .
RUN pip install --no-cache-dir --target /build/deps -r requirements.txt

# ─── Runtime stage ────────────────────────────────────────────────────────────
FROM python:3.11-slim

WORKDIR /app

# Copy pre-installed dependencies
COPY --from=builder /build/deps /usr/local/lib/python3.11/site-packages

COPY src/ ./src/

# Create non-root user for security
RUN useradd -m -u 1001 batchuser
USER batchuser

ENV PYTHONPATH=/app/src
ENV PYTHONUNBUFFERED=1

ENTRYPOINT ["python", "src/processor.py"]
