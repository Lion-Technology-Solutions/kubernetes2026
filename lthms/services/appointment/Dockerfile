# appointment-service · LionTech Health Management System
# Build from the lthms/ folder:  docker build -f services/appointment/Dockerfile -t lthms-appointment-service .
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DATA_DIR=/data

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY common/ common/
COPY services/appointment/ .

# Run as a normal user, never root
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin lthms \
 && mkdir -p /data && chown 10001:10001 /data
USER 10001

ARG APP_VERSION=1.0.0
ENV APP_VERSION=${APP_VERSION}
EXPOSE 8080
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "--threads", "4", "--timeout", "30", "app:app"]
