# syntax=docker/dockerfile:1
# Prescaling exporter. Built for linux/amd64 and linux/arm64 by
# .github/workflows/prescaling-exporter.yml; tags follow
# prescaling-exporter-vX.Y.Z -> ghcr.io/rrochati/prescaling-exporter:X.Y.Z
FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir --no-compile -r requirements.txt

COPY exporter.py .

# Same uid as the chart's securityContext (nobody); the root filesystem is
# read-only at runtime, which is fine: nothing is written.
USER 65534:65534

EXPOSE 9100

ENTRYPOINT ["python", "/app/exporter.py"]
