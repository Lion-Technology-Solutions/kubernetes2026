"""patient-service: patient records (registration, search, update, discharge)."""
import random
from datetime import date

from flask import abort, jsonify, request

from common.lthms import V2, body, create_app, now
from common.seed import PATIENTS

FIELDS = ('first_name', 'last_name', 'date_of_birth', 'gender', 'phone', 'email', 'blood_type', 'allergies')


def schema(db):
    return [f'''CREATE TABLE IF NOT EXISTS patients (
        id {db.pk}, mrn TEXT UNIQUE NOT NULL, first_name TEXT NOT NULL, last_name TEXT NOT NULL,
        date_of_birth TEXT, gender TEXT, phone TEXT, email TEXT, blood_type TEXT, allergies TEXT,
        created_at TEXT NOT NULL)''']


def seed(db):
    if db.one('SELECT COUNT(*) AS n FROM patients')['n']:
        return
    for row in PATIENTS:
        db.run('INSERT INTO patients (mrn, first_name, last_name, date_of_birth, gender, phone, email, blood_type, '
               'allergies, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)', (*row, now()))


app, db = create_app('patient-service', schema, seed)


def age(date_of_birth):
    try:
        born = date.fromisoformat(date_of_birth)
    except (TypeError, ValueError):
        return None
    today = date.today()
    return today.year - born.year - ((today.month, today.day) < (born.month, born.day))


def shape(patient):
    """v2 adds the patient's age. v1 returns the row as it is."""
    return dict(patient, age=age(patient['date_of_birth'])) if V2 else patient


def find(patient_id):
    patient = db.one('SELECT * FROM patients WHERE id = ?', (patient_id,))
    if not patient:
        abort(404)
    return shape(patient)


@app.get('/api/patients')
def list_patients():
    q = request.args.get('q', '').strip().lower()
    if q:
        like = f'%{q}%'
        rows = db.all('SELECT * FROM patients WHERE LOWER(first_name) LIKE ? OR LOWER(last_name) LIKE ? '
                      'OR LOWER(mrn) LIKE ? ORDER BY id DESC', (like, like, like))
    else:
        rows = db.all('SELECT * FROM patients ORDER BY id DESC')
    return jsonify([shape(r) for r in rows])


@app.get('/api/patients/<int:patient_id>')
def get_patient(patient_id):
    return jsonify(find(patient_id))


@app.post('/api/patients')
def add_patient():
    data = body('first_name', 'last_name')
    mrn = f'LT-{random.randint(200000, 999999)}'
    row = db.run('INSERT INTO patients (mrn, first_name, last_name, date_of_birth, gender, phone, email, blood_type, '
                 'allergies, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING id',
                 (mrn, *(str(data.get(f, '')).strip() for f in FIELDS), now()))
    return jsonify(find(row['id'])), 201


@app.put('/api/patients/<int:patient_id>')
def update_patient(patient_id):
    current = find(patient_id)
    data = request.get_json(silent=True) or {}
    values = [str(data.get(f, current[f]) or '').strip() for f in FIELDS]
    db.run('UPDATE patients SET ' + ', '.join(f'{f} = ?' for f in FIELDS) + ' WHERE id = ?', (*values, patient_id))
    return jsonify(find(patient_id))


@app.delete('/api/patients/<int:patient_id>')
def delete_patient(patient_id):
    find(patient_id)
    db.run('DELETE FROM patients WHERE id = ?', (patient_id,))
    return '', 204


@app.get('/api/patients/stats')
def stats():
    return jsonify(total=db.one('SELECT COUNT(*) AS n FROM patients')['n'])
