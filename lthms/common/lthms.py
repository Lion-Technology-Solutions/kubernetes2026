"""Shared code for every LionTech Health Management System (LTHMS) service.

Each microservice is a small Flask app. This module gives all of them the same:
  * /healthz  liveness: the process is up
  * /readyz   readiness: the database answers
  * /info     which Pod, node, namespace and version served the request
  * JSON request logs on stdout (read them with `kubectl logs`)
  * a tiny database layer: SQLite file by default, PostgreSQL when DATABASE_URL is set
  * a helper to call another service over HTTP (Kubernetes Service DNS names)
"""
import json
import logging
import os
import socket
import sqlite3
import sys
import threading
import time
import urllib.error
import urllib.request
from contextlib import contextmanager
from datetime import datetime, timezone

from flask import Flask, g, jsonify, request

VERSION = os.environ.get('APP_VERSION', '1.0.0')
# Lesson 3: one codebase, two releases. The image tag decides which features are on:
#   ./build-push.sh -t 1.0.0  → version 1        ./build-push.sh -t 2.0.0  → version 2
# Version 2 only ADDS fields to the API, so v1 and v2 Pods can serve side by side during a rolling update.
MAJOR = int(VERSION.split('.')[0]) if VERSION.split('.')[0].isdigit() else 1
V2 = MAJOR >= 2
RELEASE_NOTES = {
    'frontend': ['Green theme, version badge and banner; shows the v2 fields'],
    'patient-service': ['Patients now include their age'],
    'doctor-service': ['Departments show their staff coverage (%)'],
    'appointment-service': ['Appointments show their end time (30-minute visits)'],
    'billing-service': ['Invoices show 13% tax (HST) and the total due'],
    'pharmacy-service': ['Low-stock medicines suggest a reorder quantity'],
}


def release_notes(service):
    """What this version adds, shown on /info and on the System page."""
    return RELEASE_NOTES.get(service, []) if V2 else []
STARTED = time.time()

logging.basicConfig(stream=sys.stdout, level=logging.INFO, format='%(message)s')
log = logging.getLogger('lthms')


def now():
    return datetime.now(timezone.utc).isoformat(timespec='seconds')


def service_url(name):
    """Base URL of another service, e.g. PATIENT_SERVICE_URL -> http://patient-service:8080."""
    key = name.upper().replace('-', '_') + '_URL'
    return os.environ.get(key, f'http://{name}:8080').rstrip('/')


class ServiceUnavailable(Exception):
    def __init__(self, service, detail=''):
        super().__init__(f'{service} is unavailable {detail}'.strip())
        self.service = service


def call(service, path, method='GET', body=None, timeout=3):
    """Call another LTHMS service and return (status, json)."""
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(service_url(service) + path, data=data, method=method,
                                 headers={'Content-Type': 'application/json', 'Accept': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, json.loads(resp.read() or b'null')
    except urllib.error.HTTPError as exc:
        try:
            payload = json.loads(exc.read() or b'null')
        except ValueError:
            payload = None
        return exc.code, payload
    except (urllib.error.URLError, OSError, ValueError) as exc:
        raise ServiceUnavailable(service, f'({exc})') from exc


class Database:
    """SQLite by default (one file per service), PostgreSQL when DATABASE_URL=postgresql://..."""

    def __init__(self, service):
        self.url = os.environ.get('DATABASE_URL', '')
        self.postgres = self.url.startswith(('postgres://', 'postgresql://'))
        data_dir = os.environ.get('DATA_DIR', '/tmp')
        self.path = None if self.postgres else os.path.join(data_dir, f'{service}.db')
        self.kind = 'postgresql' if self.postgres else 'sqlite'
        self.service = service
        self.ready = False
        self.lock = threading.Lock()

    @contextmanager
    def setup_lock(self):
        """With PostgreSQL many Pods share one database: let only one of them create tables and demo data at a time."""
        if not self.postgres:
            yield
            return
        import psycopg
        with psycopg.connect(self.url, autocommit=True, connect_timeout=3) as conn:
            conn.execute('SELECT pg_advisory_lock(hashtext(%s))', (self.service,))
            try:
                yield
            finally:
                conn.execute('SELECT pg_advisory_unlock(hashtext(%s))', (self.service,))

    @property
    def pk(self):
        return 'SERIAL PRIMARY KEY' if self.postgres else 'INTEGER PRIMARY KEY AUTOINCREMENT'

    @contextmanager
    def connect(self):
        if self.postgres:
            import psycopg
            from psycopg.rows import dict_row
            with psycopg.connect(self.url, row_factory=dict_row, connect_timeout=3) as conn:
                yield conn
            return
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        conn = sqlite3.connect(self.path, timeout=5)
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        finally:
            conn.close()

    def _sql(self, sql):
        return sql.replace('?', '%s') if self.postgres else sql

    def all(self, sql, args=()):
        with self.connect() as conn:
            return [dict(row) for row in conn.execute(self._sql(sql), args).fetchall()]

    def one(self, sql, args=()):
        rows = self.all(sql, args)
        return rows[0] if rows else None

    def run(self, sql, args=()):
        """INSERT/UPDATE/DELETE. With RETURNING, the first row is returned."""
        with self.connect() as conn:
            cur = conn.execute(self._sql(sql), args)
            if 'RETURNING' in sql.upper():
                row = cur.fetchone()
                return dict(row) if row else None
            return cur.rowcount

    def ping(self):
        with self.connect() as conn:
            conn.execute('SELECT 1').fetchone()


def create_app(service, schema, seed=None):
    """Build the Flask app for one service. `schema(db)` returns CREATE TABLE statements; `seed(db)` adds demo data."""
    app = Flask(service)
    app.json.sort_keys = False
    db = Database(service)
    app.config['DB'] = db

    def ensure_ready():
        if db.ready:
            return True
        with db.lock:
            if db.ready:
                return True
            with db.setup_lock():
                for statement in schema(db):
                    db.run(statement)
                if seed and os.environ.get('SEED_DEMO_DATA', 'true').lower() != 'false':
                    seed(db)
            db.ready = True
            log.info(json.dumps({'time': now(), 'service': service, 'event': 'database ready', 'database': db.kind}))
        return True

    app.config['ENSURE_READY'] = ensure_ready

    @app.before_request
    def start_timer():
        g.started = time.perf_counter()
        if request.path.startswith('/api/'):
            try:
                ensure_ready()
            except Exception as exc:  # database not reachable yet
                return jsonify(error='database unavailable', detail=str(exc)), 503
        return None

    @app.after_request
    def access_log(response):
        if request.path not in ('/healthz', '/readyz'):
            log.info(json.dumps({
                'time': now(), 'service': service, 'pod': socket.gethostname(), 'method': request.method,
                'path': request.path, 'status': response.status_code,
                'ms': round((time.perf_counter() - g.get('started', time.perf_counter())) * 1000, 1)}))
        response.headers['X-Served-By'] = socket.gethostname()
        response.headers['X-App-Version'] = VERSION
        return response

    @app.get('/healthz')
    def healthz():
        return jsonify(status='ok')

    @app.get('/readyz')
    def readyz():
        try:
            ensure_ready()
            db.ping()
            return jsonify(status='ready', database=db.kind)
        except Exception as exc:
            return jsonify(status='not ready', database=db.kind, error=str(exc)), 503

    @app.get('/info')
    def info():
        return jsonify(
            service=service, version=VERSION, pod=socket.gethostname(),
            pod_ip=os.environ.get('POD_IP') or _local_ip(), node=os.environ.get('NODE_NAME', 'unknown'),
            namespace=os.environ.get('POD_NAMESPACE', 'unknown'), database=db.kind,
            uptime_seconds=int(time.time() - STARTED), release_notes=release_notes(service))

    @app.errorhandler(ServiceUnavailable)
    def unavailable(exc):
        return jsonify(error=str(exc), service=exc.service), 503

    @app.errorhandler(404)
    def not_found(_):
        return jsonify(error='not found'), 404

    @app.errorhandler(400)
    def bad_request(exc):
        return jsonify(error=getattr(exc, 'description', 'bad request')), 400

    return app, db


def _local_ip():
    try:
        return socket.gethostbyname(socket.gethostname())
    except OSError:
        return 'unknown'


def body(*required):
    """JSON body of the request; 400 if a required field is missing or empty."""
    from flask import abort
    data = request.get_json(silent=True) or {}
    missing = [field for field in required if data.get(field) in (None, '')]
    if missing:
        abort(400, description='missing fields: ' + ', '.join(missing))
    return data
