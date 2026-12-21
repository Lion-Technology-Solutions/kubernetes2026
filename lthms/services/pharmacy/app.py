"""pharmacy-service: medicine stock and prescriptions (prescribe, dispense, low-stock alerts)."""
from flask import abort, jsonify, request

from common.lthms import V2, ServiceUnavailable, body, call, create_app, now
from common.seed import MEDICINES, PRESCRIPTIONS, patient_name


def schema(db):
    return [
        f'''CREATE TABLE IF NOT EXISTS medicines (
            id {db.pk}, name TEXT NOT NULL, form TEXT, strength TEXT, stock INTEGER NOT NULL,
            unit_price_cents INTEGER NOT NULL, reorder_level INTEGER NOT NULL)''',
        f'''CREATE TABLE IF NOT EXISTS prescriptions (
            id {db.pk}, patient_id INTEGER NOT NULL, patient_name TEXT NOT NULL, medicine_id INTEGER NOT NULL,
            medicine_name TEXT NOT NULL, dosage TEXT NOT NULL, quantity INTEGER NOT NULL, status TEXT NOT NULL,
            created_at TEXT NOT NULL, dispensed_at TEXT)''',
    ]


def seed(db):
    if db.one('SELECT COUNT(*) AS n FROM medicines')['n']:
        return
    for row in MEDICINES:
        db.run('INSERT INTO medicines (name, form, strength, stock, unit_price_cents, reorder_level) '
               'VALUES (?, ?, ?, ?, ?, ?)', row)
    for patient, medicine, dosage, quantity, status in PRESCRIPTIONS:
        db.run('INSERT INTO prescriptions (patient_id, patient_name, medicine_id, medicine_name, dosage, quantity, '
               'status, created_at, dispensed_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
               (patient + 1, patient_name(patient), medicine + 1,
                f'{MEDICINES[medicine][0]} {MEDICINES[medicine][2]}', dosage, quantity, status, now(),
                now() if status == 'dispensed' else None))


app, db = create_app('pharmacy-service', schema, seed)


def medicine(row):
    item = dict(row, unit_price=round(row['unit_price_cents'] / 100, 2), low_stock=row['stock'] <= row['reorder_level'])
    if V2:  # v2: how many to order to get back to twice the reorder level
        item['reorder_quantity'] = max(row['reorder_level'] * 2 - row['stock'], 0) if item['low_stock'] else 0
    return item


@app.get('/api/medicines')
def list_medicines():
    rows = [medicine(r) for r in db.all('SELECT * FROM medicines ORDER BY name')]
    if request.args.get('low_stock') in ('1', 'true'):
        rows = [r for r in rows if r['low_stock']]
    return jsonify(rows)


@app.post('/api/medicines/<int:medicine_id>/restock')
def restock(medicine_id):
    if not db.one('SELECT id FROM medicines WHERE id = ?', (medicine_id,)):
        abort(404)
    amount = int((request.get_json(silent=True) or {}).get('quantity', 100))
    if amount <= 0:
        abort(400, description='quantity must be greater than zero')
    db.run('UPDATE medicines SET stock = stock + ? WHERE id = ?', (amount, medicine_id))
    return jsonify(medicine(db.one('SELECT * FROM medicines WHERE id = ?', (medicine_id,))))


@app.get('/api/prescriptions')
def list_prescriptions():
    status = request.args.get('status')
    rows = db.all('SELECT * FROM prescriptions WHERE status = ? ORDER BY id DESC', (status,)) if status else \
        db.all('SELECT * FROM prescriptions ORDER BY id DESC')
    return jsonify(rows)


@app.post('/api/prescriptions')
def prescribe():
    data = body('patient_id', 'medicine_id', 'dosage', 'quantity')
    status, patient = call('patient-service', f"/api/patients/{int(data['patient_id'])}")
    if status == 404:
        abort(400, description='patient not found')
    if status != 200:
        raise ServiceUnavailable('patient-service', f'(HTTP {status})')
    med = db.one('SELECT * FROM medicines WHERE id = ?', (int(data['medicine_id']),))
    if not med:
        abort(400, description='medicine not found')
    quantity = int(data['quantity'])
    if quantity <= 0:
        abort(400, description='quantity must be greater than zero')
    row = db.run('INSERT INTO prescriptions (patient_id, patient_name, medicine_id, medicine_name, dosage, quantity, '
                 'status, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?) RETURNING id',
                 (patient['id'], f"{patient['first_name']} {patient['last_name']}", med['id'],
                  f"{med['name']} {med['strength']}", str(data['dosage']).strip(), quantity, 'pending', now()))
    return jsonify(db.one('SELECT * FROM prescriptions WHERE id = ?', (row['id'],))), 201


@app.post('/api/prescriptions/<int:prescription_id>/dispense')
def dispense(prescription_id):
    item = db.one('SELECT * FROM prescriptions WHERE id = ?', (prescription_id,))
    if not item:
        abort(404)
    if item['status'] == 'dispensed':
        abort(400, description='already dispensed')
    med = db.one('SELECT * FROM medicines WHERE id = ?', (item['medicine_id'],))
    if med['stock'] < item['quantity']:
        abort(400, description=f"not enough {med['name']} in stock ({med['stock']} left)")
    db.run('UPDATE medicines SET stock = stock - ? WHERE id = ?', (item['quantity'], med['id']))
    db.run('UPDATE prescriptions SET status = ?, dispensed_at = ? WHERE id = ?', ('dispensed', now(), prescription_id))
    return jsonify(db.one('SELECT * FROM prescriptions WHERE id = ?', (prescription_id,)))
