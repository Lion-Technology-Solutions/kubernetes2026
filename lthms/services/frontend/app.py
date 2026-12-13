"""frontend: serves the LTHMS web app and forwards /api calls to the right backend Service.

The browser only talks to the frontend. The frontend reaches each backend by its Service name
(http://patient-service:8080 ...), so it starts even when a backend is not running yet: that
page simply shows the service as unavailable.
"""
import json
import os
import socket
import time
import urllib.error
import urllib.request

from flask import Response, jsonify, request, send_from_directory

from common.lthms import VERSION, create_app, service_url

ROUTES = {
    'patients': 'patient-service',
    'doctors': 'doctor-service',
    'departments': 'doctor-service',
    'appointments': 'appointment-service',
    'invoices': 'billing-service',
    'billing': 'billing-service',
    'medicines': 'pharmacy-service',
    'prescriptions': 'pharmacy-service',
}
BACKENDS = ('patient-service', 'doctor-service', 'appointment-service', 'billing-service', 'pharmacy-service')
STATIC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'static')

app, _db = create_app('frontend', lambda db: [])


@app.get('/')
def index():
    return send_from_directory(STATIC, 'index.html')


@app.get('/assets/<path:name>')
def assets(name):
    return send_from_directory(STATIC, name)


@app.get('/config.json')
def config():
    # These come from environment variables, so a ConfigMap can change them without rebuilding the image.
    return jsonify(
        hospital_name=os.environ.get('HOSPITAL_NAME', 'LionTech Health'),
        environment=os.environ.get('ENVIRONMENT', 'lab'),
        banner=os.environ.get('BANNER_MESSAGE', ''),
        version=VERSION, pod=socket.gethostname())


@app.route('/api/<resource>', methods=['GET', 'POST'])
@app.route('/api/<resource>/<path:rest>', methods=['GET', 'POST', 'PUT', 'PATCH', 'DELETE'])
def proxy(resource, rest=''):
    service = ROUTES.get(resource)
    if not service:
        return jsonify(error='unknown API'), 404
    url = f"{service_url(service)}/api/{resource}{'/' + rest if rest else ''}"
    if request.query_string:
        url += '?' + request.query_string.decode()
    req = urllib.request.Request(url, data=request.get_data() or None, method=request.method,
                                 headers={'Content-Type': 'application/json', 'Accept': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            return Response(resp.read(), status=resp.status, content_type='application/json',
                            headers={'X-Backend-Pod': resp.headers.get('X-Served-By', '')})
    except urllib.error.HTTPError as exc:
        return Response(exc.read(), status=exc.code, content_type='application/json')
    except (urllib.error.URLError, OSError) as exc:
        return jsonify(error=f'{service} is unavailable', service=service, detail=str(getattr(exc, 'reason', exc))), 503


@app.get('/api/system')
def system():
    """Health of every service and the Pod that answered: handy for watching Services load-balance."""
    result = []
    for service in ('frontend',) + BACKENDS:
        started = time.perf_counter()
        if service == 'frontend':
            entry = dict(json.loads(app.view_functions['info']().get_data()), status='up')
        else:
            try:
                with urllib.request.urlopen(service_url(service) + '/info', timeout=2) as resp:
                    entry = dict(json.loads(resp.read()), status='up')
            except (urllib.error.URLError, OSError, ValueError) as exc:
                entry = dict(service=service, status='down', error=str(getattr(exc, 'reason', exc)))
        entry['url'] = 'this Pod' if service == 'frontend' else service_url(service)
        entry['ms'] = round((time.perf_counter() - started) * 1000, 1)
        result.append(entry)
    return jsonify(result)
