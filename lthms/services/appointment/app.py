"""appointment-service: books visits. Checks the patient and the doctor by calling their services."""
from datetime import datetime, timedelta, timezone

from flask import abort, jsonify, request

from common.lthms import V2, ServiceUnavailable, body, call, create_app, now
from common.seed import APPOINTMENTS, DOCTORS, doctor_name, patient_name

STATUSES = ('scheduled', 'checked-in', 'completed', 'cancelled')


def schema(db):
    return [f'''CREATE TABLE IF NOT EXISTS appointments (
        id {db.pk}, patient_id INTEGER NOT NULL, patient_name TEXT NOT NULL, doctor_id INTEGER NOT NULL,
        doctor_name TEXT NOT NULL, department TEXT NOT NULL, scheduled_at TEXT NOT NULL, reason TEXT,
        status TEXT NOT NULL, created_at TEXT NOT NULL)''']


def seed(db):
    if db.one('SELECT COUNT(*) AS n FROM appointments')['n']:
        return
    # Clinic-local times without a time zone, like the browser's date-time picker sends them.
    today = datetime.now(timezone.utc).date()
    for patient, doctor, days, hour, reason, status in APPOINTMENTS:
        when = f'{today + timedelta(days=days)}T{hour:02d}:00'
        db.run('INSERT INTO appointments (patient_id, patient_name, doctor_id, doctor_name, department, scheduled_at, '
               'reason, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
               (patient + 1, patient_name(patient), doctor + 1, doctor_name(doctor), DOCTORS[doctor][3], when, reason,
                status, now()))


app, db = create_app('appointment-service', schema, seed)


VISIT_MINUTES = 30


def shape(row):
    """v2 adds the visit length and when it ends. v1 returns the row as it is."""
    if not V2:
        return row
    try:
        ends = datetime.fromisoformat(row['scheduled_at']) + timedelta(minutes=VISIT_MINUTES)
        ends_at = ends.isoformat(timespec='minutes')
    except (TypeError, ValueError):
        ends_at = None
    return dict(row, duration_minutes=VISIT_MINUTES, ends_at=ends_at)


def find(appointment_id):
    row = db.one('SELECT * FROM appointments WHERE id = ?', (appointment_id,))
    if not row:
        abort(404)
    return shape(row)


@app.get('/api/appointments')
def list_appointments():
    status = request.args.get('status')
    patient = request.args.get('patient_id', type=int)
    sql, args = 'SELECT * FROM appointments WHERE 1 = 1', []
    if status:
        sql += ' AND status = ?'
        args.append(status)
    if patient:
        sql += ' AND patient_id = ?'
        args.append(patient)
    return jsonify([shape(r) for r in db.all(sql + ' ORDER BY scheduled_at DESC', tuple(args))])


@app.get('/api/appointments/<int:appointment_id>')
def get_appointment(appointment_id):
    return jsonify(find(appointment_id))


@app.post('/api/appointments')
def book():
    data = body('patient_id', 'doctor_id', 'scheduled_at')
    # Service-to-service calls: patient-service and doctor-service are reached by their Service names.
    status, patient = call('patient-service', f"/api/patients/{int(data['patient_id'])}")
    if status == 404:
        abort(400, description='patient not found')
    if status != 200:
        raise ServiceUnavailable('patient-service', f'(HTTP {status})')
    status, doctor = call('doctor-service', f"/api/doctors/{int(data['doctor_id'])}")
    if status == 404:
        abort(400, description='doctor not found')
    if status != 200:
        raise ServiceUnavailable('doctor-service', f'(HTTP {status})')
    if not doctor.get('available', True):
        abort(400, description=f"{doctor['name']} is not available")
    row = db.run('INSERT INTO appointments (patient_id, patient_name, doctor_id, doctor_name, department, scheduled_at, '
                 'reason, status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id',
                 (patient['id'], f"{patient['first_name']} {patient['last_name']}", doctor['id'], doctor['name'],
                  doctor['department'], str(data['scheduled_at']), str(data.get('reason', '')).strip(), 'scheduled',
                  now()))
    return jsonify(find(row['id'])), 201


@app.patch('/api/appointments/<int:appointment_id>')
def update_status(appointment_id):
    find(appointment_id)
    status = (request.get_json(silent=True) or {}).get('status')
    if status not in STATUSES:
        abort(400, description='status must be one of ' + ', '.join(STATUSES))
    db.run('UPDATE appointments SET status = ? WHERE id = ?', (status, appointment_id))
    return jsonify(find(appointment_id))


@app.get('/api/appointments/stats')
def stats():
    today = request.args.get('date') or datetime.now(timezone.utc).date().isoformat()
    rows = db.all('SELECT status, COUNT(*) AS n FROM appointments GROUP BY status')
    return jsonify(by_status={r['status']: r['n'] for r in rows},
                   today=db.one('SELECT COUNT(*) AS n FROM appointments WHERE scheduled_at LIKE ?', (today + '%',))['n'])
