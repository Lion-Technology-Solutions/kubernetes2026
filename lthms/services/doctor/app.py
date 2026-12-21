"""doctor-service: doctors, specialties, departments and availability."""
from flask import abort, jsonify, request

from common.lthms import V2, body, create_app, now
from common.seed import DOCTORS


def schema(db):
    return [f'''CREATE TABLE IF NOT EXISTS doctors (
        id {db.pk}, first_name TEXT NOT NULL, last_name TEXT NOT NULL, specialty TEXT NOT NULL,
        department TEXT NOT NULL, phone TEXT, email TEXT, available INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)''']


def seed(db):
    if db.one('SELECT COUNT(*) AS n FROM doctors')['n']:
        return
    for row in DOCTORS:
        db.run('INSERT INTO doctors (first_name, last_name, specialty, department, phone, email, available, created_at) '
               'VALUES (?, ?, ?, ?, ?, ?, 1, ?)', (*row, now()))


app, db = create_app('doctor-service', schema, seed)


def shape(row):
    row = dict(row)
    row['available'] = bool(row['available'])
    row['name'] = f"Dr. {row['first_name']} {row['last_name']}"
    return row


def find(doctor_id):
    row = db.one('SELECT * FROM doctors WHERE id = ?', (doctor_id,))
    if not row:
        abort(404)
    return shape(row)


@app.get('/api/doctors')
def list_doctors():
    department = request.args.get('department')
    if department:
        rows = db.all('SELECT * FROM doctors WHERE department = ? ORDER BY last_name', (department,))
    else:
        rows = db.all('SELECT * FROM doctors ORDER BY department, last_name')
    return jsonify([shape(r) for r in rows])


@app.get('/api/doctors/<int:doctor_id>')
def get_doctor(doctor_id):
    return jsonify(find(doctor_id))


@app.post('/api/doctors')
def add_doctor():
    data = body('first_name', 'last_name', 'specialty', 'department')
    row = db.run('INSERT INTO doctors (first_name, last_name, specialty, department, phone, email, available, created_at) '
                 'VALUES (?, ?, ?, ?, ?, ?, 1, ?) RETURNING id',
                 (*(str(data.get(f, '')).strip() for f in ('first_name', 'last_name', 'specialty', 'department',
                                                          'phone', 'email')), now()))
    return jsonify(find(row['id'])), 201


@app.patch('/api/doctors/<int:doctor_id>')
def set_availability(doctor_id):
    find(doctor_id)
    data = request.get_json(silent=True) or {}
    db.run('UPDATE doctors SET available = ? WHERE id = ?', (1 if data.get('available', True) else 0, doctor_id))
    return jsonify(find(doctor_id))


@app.get('/api/departments')
def departments():
    rows = db.all('SELECT department, COUNT(*) AS doctors, SUM(available) AS available FROM doctors '
                  'GROUP BY department ORDER BY department')
    result = [dict(r, available=int(r['available'] or 0)) for r in rows]
    if V2:  # v2: share of each department's doctors who are available now
        for r in result:
            r['coverage'] = round(100 * r['available'] / r['doctors']) if r['doctors'] else 0
    return jsonify(result)
