"""billing-service: invoices for appointments and payments."""
from flask import abort, jsonify, request

from common.lthms import V2, ServiceUnavailable, body, call, create_app, now
from common.seed import APPOINTMENTS, INVOICES, patient_name


def schema(db):
    return [f'''CREATE TABLE IF NOT EXISTS invoices (
        id {db.pk}, appointment_id INTEGER NOT NULL, patient_id INTEGER NOT NULL, patient_name TEXT NOT NULL,
        description TEXT NOT NULL, amount_cents INTEGER NOT NULL, status TEXT NOT NULL, created_at TEXT NOT NULL,
        paid_at TEXT)''']


def seed(db):
    if db.one('SELECT COUNT(*) AS n FROM invoices')['n']:
        return
    for appointment, description, cents, status in INVOICES:
        patient = APPOINTMENTS[appointment - 1][0]
        db.run('INSERT INTO invoices (appointment_id, patient_id, patient_name, description, amount_cents, status, '
               'created_at, paid_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
               (appointment, patient + 1, patient_name(patient), description, cents, status, now(),
                now() if status == 'paid' else None))


app, db = create_app('billing-service', schema, seed)


TAX_RATE = 0.13   # v2: Ontario HST


def shape(row):
    invoice = dict(row, amount=round(row['amount_cents'] / 100, 2))
    if V2:  # v2 adds the tax and the total due; the stored amount does not change
        invoice['tax'] = round(row['amount_cents'] * TAX_RATE / 100, 2)
        invoice['total'] = round(invoice['amount'] + invoice['tax'], 2)
    return invoice


def find(invoice_id):
    row = db.one('SELECT * FROM invoices WHERE id = ?', (invoice_id,))
    if not row:
        abort(404)
    return shape(row)


@app.get('/api/invoices')
def list_invoices():
    status = request.args.get('status')
    rows = db.all('SELECT * FROM invoices WHERE status = ? ORDER BY id DESC', (status,)) if status else \
        db.all('SELECT * FROM invoices ORDER BY id DESC')
    return jsonify([shape(r) for r in rows])


@app.get('/api/invoices/<int:invoice_id>')
def get_invoice(invoice_id):
    return jsonify(find(invoice_id))


@app.post('/api/invoices')
def create_invoice():
    data = body('appointment_id', 'amount')
    status, appointment = call('appointment-service', f"/api/appointments/{int(data['appointment_id'])}")
    if status == 404:
        abort(400, description='appointment not found')
    if status != 200:
        raise ServiceUnavailable('appointment-service', f'(HTTP {status})')
    try:
        cents = round(float(data['amount']) * 100)
    except (TypeError, ValueError):
        abort(400, description='amount must be a number')
    if cents <= 0:
        abort(400, description='amount must be greater than zero')
    description = str(data.get('description') or f"{appointment['department']} visit: {appointment['reason']}").strip()
    row = db.run('INSERT INTO invoices (appointment_id, patient_id, patient_name, description, amount_cents, status, '
                 'created_at) VALUES (?, ?, ?, ?, ?, ?, ?) RETURNING id',
                 (appointment['id'], appointment['patient_id'], appointment['patient_name'], description, cents,
                  'unpaid', now()))
    return jsonify(find(row['id'])), 201


@app.post('/api/invoices/<int:invoice_id>/pay')
def pay(invoice_id):
    if find(invoice_id)['status'] == 'paid':
        abort(400, description='invoice already paid')
    db.run('UPDATE invoices SET status = ?, paid_at = ? WHERE id = ?', ('paid', now(), invoice_id))
    return jsonify(find(invoice_id))


@app.get('/api/billing/summary')
def summary():
    rows = db.all('SELECT status, COUNT(*) AS n, SUM(amount_cents) AS cents FROM invoices GROUP BY status')
    totals = {r['status']: r for r in rows}
    paid = int((totals.get('paid') or {}).get('cents') or 0)
    unpaid = int((totals.get('unpaid') or {}).get('cents') or 0)
    return jsonify(invoices=sum(r['n'] for r in rows), billed=(paid + unpaid) / 100, paid=paid / 100,
                   outstanding=unpaid / 100)
