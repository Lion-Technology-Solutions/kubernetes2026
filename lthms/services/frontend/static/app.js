'use strict';
// LionTech Health Management System - browser app. Every call goes to /api/... on the frontend,
// which forwards it to the right backend Service.

const $ = selector => document.querySelector(selector);
const money = value => '$' + Number(value || 0).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const when = iso => iso ? new Date(iso).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' }) : '';
const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const localDay = () => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
const pill = text => `<span class="pill ${esc(text)}">${esc(text)}</span>`;
const clock = iso => iso ? new Date(iso).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : '';
// Lesson 3: version 2 of the frontend shows the new fields the v2 services send. A v1 frontend ignores them.
let V2UI = false;
const has = (rows, field) => V2UI && rows.some(row => row[field] !== undefined && row[field] !== null);

async function api(path, options = {}) {
  const response = await fetch('/api/' + path, {
    method: options.method || 'GET',
    headers: { 'Content-Type': 'application/json' },
    body: options.body ? JSON.stringify(options.body) : undefined,
  });
  const data = response.status === 204 ? null : await response.json().catch(() => null);
  if (!response.ok) throw new Error((data && data.error) || `HTTP ${response.status}`);
  return data;
}

function toast(message, bad = false) {
  const box = $('#toast');
  box.textContent = message;
  box.classList.toggle('bad', bad);
  box.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { box.hidden = true; }, 3500);
}

function table(target, columns, rows, emptyText = 'Nothing here yet.') {
  const element = typeof target === 'string' ? $(target) : target;
  if (!rows.length) { element.innerHTML = `<p class="empty">${emptyText}</p>`; return; }
  element.innerHTML = `<table><thead><tr>${columns.map(c => `<th>${c[0]}</th>`).join('')}</tr></thead><tbody>${
    rows.map(row => `<tr>${columns.map(c => `<td${c[2] ? ` class="${c[2]}"` : ''}>${c[1](row)}</td>`).join('')}</tr>`).join('')
  }</tbody></table>`;
}

function failed(target, error) {
  $(target).innerHTML = `<p class="error">${esc(error.message)}</p>`;
}

function card(label, value, note = '', down = false) {
  return `<div class="card${down ? ' down' : ''}"><div class="label">${esc(label)}</div><div class="value">${esc(value)}</div><div class="note">${esc(note)}</div></div>`;
}

// ---------- views ----------
const views = {
  async dashboard() {
    const [patients, appointments, billing, medicines] = await Promise.allSettled([
      api('patients/stats'), api('appointments/stats?date=' + localDay()), api('billing/summary'), api('medicines?low_stock=1')]);
    const value = (result, pick) => result.status === 'fulfilled' ? pick(result.value) : 'unavailable';
    $('#stats').innerHTML = [
      card('Patients', value(patients, v => v.total), 'patient-service', patients.status !== 'fulfilled'),
      card("Today's visits", value(appointments, v => v.today), 'appointment-service', appointments.status !== 'fulfilled'),
      card('Outstanding', value(billing, v => money(v.outstanding)), 'billing-service', billing.status !== 'fulfilled'),
      card('Low-stock items', value(medicines, v => v.length), 'pharmacy-service', medicines.status !== 'fulfilled'),
    ].join('');
    try {
      const today = localDay();
      const rows = (await api('appointments')).filter(a => a.scheduled_at.startsWith(today));
      table('#today', [['Time', a => new Date(a.scheduled_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })],
        ['Patient', a => esc(a.patient_name)], ['Doctor', a => esc(a.doctor_name)], ['Status', a => pill(a.status)]], rows, 'No visits today.');
    } catch (error) { failed('#today', error); }
    if (medicines.status === 'fulfilled') {
      table('#alerts', [['Medicine', m => esc(`${m.name} ${m.strength}`)], ['Stock', m => `${m.stock} ${pill('low')}`]], medicines.value, 'All medicines are above their reorder level.');
    } else failed('#alerts', medicines.reason);
  },

  async patients() {
    try {
      const q = $('#patient-search').value.trim();
      const rows = await api('patients' + (q ? `?q=${encodeURIComponent(q)}` : ''));
      const columns = [['MRN', p => esc(p.mrn), 'mono'], ['Name', p => esc(`${p.first_name} ${p.last_name}`)],
        ['Date of birth', p => esc(p.date_of_birth)], ['Gender', p => esc(p.gender)], ['Blood', p => esc(p.blood_type)],
        ['Allergies', p => esc(p.allergies || '—')], ['Phone', p => esc(p.phone)]];
      if (has(rows, 'age')) columns.splice(3, 0, ['Age', p => esc(p.age ?? '—')]);   // v2
      table('#patients', columns, rows, 'No patients match.');
    } catch (error) { failed('#patients', error); }
  },

  async doctors() {
    try {
      const departments = await api('departments');
      $('#departments').innerHTML = departments.map(d => card(d.department, `${d.available}/${d.doctors}`,
        has([d], 'coverage') ? `available · ${d.coverage}% coverage` : 'available')).join('');   // v2 adds coverage
      const rows = await api('doctors');
      table('#doctors', [['Doctor', d => esc(d.name)], ['Specialty', d => esc(d.specialty)], ['Department', d => esc(d.department)],
        ['Phone', d => esc(d.phone)], ['Available', d => pill(d.available ? 'up' : 'down').replace('>up<', '>yes<').replace('>down<', '>no<')],
        ['', d => `<button class="small" data-doctor="${d.id}" data-available="${d.available ? 0 : 1}">${d.available ? 'Mark away' : 'Mark available'}</button>`]], rows);
    } catch (error) { failed('#doctors', error); $('#departments').innerHTML = ''; }
  },

  async appointments() {
    try {
      const status = $('#appointment-filter').value;
      const rows = await api('appointments' + (status ? `?status=${status}` : ''));
      const next = { scheduled: 'checked-in', 'checked-in': 'completed' };
      table('#appointments', [['When', a => esc(when(a.scheduled_at)) + (has([a], 'ends_at') ? ` – ${esc(clock(a.ends_at))}` : '')], ['Patient', a => esc(a.patient_name)],
        ['Doctor', a => esc(a.doctor_name)], ['Department', a => esc(a.department)], ['Reason', a => esc(a.reason)],
        ['Status', a => pill(a.status)],
        ['', a => next[a.status] ? `<button class="small" data-appointment="${a.id}" data-status="${next[a.status]}">${next[a.status] === 'checked-in' ? 'Check in' : 'Complete'}</button>` : '']], rows);
    } catch (error) { failed('#appointments', error); }
  },

  async billing() {
    try {
      const s = await api('billing/summary');
      $('#billing-summary').innerHTML = card('Invoices', s.invoices) + card('Billed', money(s.billed)) + card('Paid', money(s.paid)) + card('Outstanding', money(s.outstanding));
      const rows = await api('invoices');
      table('#invoices', [['#', i => i.id], ['Patient', i => esc(i.patient_name)], ['Description', i => esc(i.description)],
        ['Amount', i => money(i.amount)],
        ...(has(rows, 'total') ? [['Tax (13%)', i => money(i.tax)], ['Total due', i => `<strong>${money(i.total)}</strong>`]] : []),   // v2
        ['Status', i => pill(i.status)],
        ['', i => i.status === 'unpaid' ? `<button class="small" data-pay="${i.id}">Record payment</button>` : esc(when(i.paid_at))]], rows);
    } catch (error) { failed('#invoices', error); $('#billing-summary').innerHTML = ''; }
  },

  async pharmacy() {
    try {
      table('#prescriptions', [['Patient', p => esc(p.patient_name)], ['Medicine', p => esc(p.medicine_name)], ['Dosage', p => esc(p.dosage)],
        ['Qty', p => p.quantity], ['Status', p => pill(p.status)],
        ['', p => p.status === 'pending' ? `<button class="small" data-dispense="${p.id}">Dispense</button>` : '']], await api('prescriptions'));
      table('#medicines', [['Medicine', m => esc(`${m.name} ${m.strength}`)], ['Form', m => esc(m.form)],
        ['Stock', m => `${m.stock}${m.low_stock ? ' ' + pill('low') : ''}${V2UI && m.reorder_quantity ? ` · order ${m.reorder_quantity}` : ''}`], ['Price', m => money(m.unit_price)],
        ['', m => `<button class="small" data-restock="${m.id}">+100</button>`]], await api('medicines'));
    } catch (error) { failed('#prescriptions', error); $('#medicines').innerHTML = ''; }
  },

  async system() {
    try {
      const rows = await api('system');
      table('#system', [['Service', s => `<strong>${esc(s.service)}</strong>`], ['Status', s => pill(s.status)],
        ['Pod', s => esc(s.pod || '—'), 'mono'], ['Pod IP', s => esc(s.pod_ip || '—'), 'mono'], ['Node', s => esc(s.node || '—'), 'mono'],
        ['Namespace', s => esc(s.namespace || '—'), 'mono'], ['Version', s => esc(s.version || '—')], ['Database', s => esc(s.database || '—')],
        ['Reached at', s => esc(s.url), 'mono'], ['ms', s => s.ms],
        ...(V2UI ? [["What's new", s => (s.release_notes || []).length ? s.release_notes.map(esc).join('<br>') : (s.version ? '—' : '')]] : [])], rows);
    } catch (error) { failed('#system', error); }
  },
};

// ---------- navigation ----------
let current = 'dashboard';
function show(view) {
  current = view;
  document.querySelectorAll('[data-panel]').forEach(panel => { panel.hidden = panel.dataset.panel !== view; });
  document.querySelectorAll('[data-view]').forEach(button => button.classList.toggle('active', button.dataset.view === view));
  $('#title').textContent = view[0].toUpperCase() + view.slice(1);
  history.replaceState(null, '', '#' + view);
  views[view]();
}
document.querySelectorAll('[data-view]').forEach(button => button.addEventListener('click', () => show(button.dataset.view)));

// ---------- forms ----------
async function fillSelect(form, name, rows, label) {
  form.querySelector(`[name="${name}"]`).innerHTML = rows.map(r => `<option value="${r.id}">${esc(label(r))}</option>`).join('');
}

document.querySelectorAll('[data-open]').forEach(button => button.addEventListener('click', async () => {
  const form = document.getElementById(button.dataset.open);
  try {
    if (form.id === 'appointment-form') {
      await fillSelect(form, 'patient_id', await api('patients'), p => `${p.first_name} ${p.last_name} (${p.mrn})`);
      await fillSelect(form, 'doctor_id', (await api('doctors')).filter(d => d.available), d => `${d.name} · ${d.department}`);
    }
    if (form.id === 'invoice-form') {
      await fillSelect(form, 'appointment_id', await api('appointments'), a => `#${a.id} ${a.patient_name} · ${a.department} · ${when(a.scheduled_at)}`);
    }
    if (form.id === 'prescription-form') {
      await fillSelect(form, 'patient_id', await api('patients'), p => `${p.first_name} ${p.last_name} (${p.mrn})`);
      await fillSelect(form, 'medicine_id', await api('medicines'), m => `${m.name} ${m.strength} (${m.stock} in stock)`);
    }
    form.hidden = false;
    form.querySelector('input, select').focus();
  } catch (error) { toast(error.message, true); }
}));
document.querySelectorAll('[data-close]').forEach(button => button.addEventListener('click', () => { button.closest('form').hidden = true; }));

const submit = (id, path, done) => document.getElementById(id).addEventListener('submit', async event => {
  event.preventDefault();
  const form = event.target;
  const body = Object.fromEntries(new FormData(form));
  try {
    await api(path, { method: 'POST', body });
    form.reset();
    form.hidden = true;
    toast(done);
    views[current]();
  } catch (error) { toast(error.message, true); }
});
submit('patient-form', 'patients', 'Patient registered');
submit('appointment-form', 'appointments', 'Appointment booked');
submit('invoice-form', 'invoices', 'Invoice created');
submit('prescription-form', 'prescriptions', 'Prescription saved');

// ---------- row actions ----------
document.addEventListener('click', async event => {
  const b = event.target.closest('button');
  if (!b) return;
  try {
    if (b.dataset.appointment) await api(`appointments/${b.dataset.appointment}`, { method: 'PATCH', body: { status: b.dataset.status } });
    else if (b.dataset.pay) await api(`invoices/${b.dataset.pay}/pay`, { method: 'POST' });
    else if (b.dataset.dispense) await api(`prescriptions/${b.dataset.dispense}/dispense`, { method: 'POST' });
    else if (b.dataset.restock) await api(`medicines/${b.dataset.restock}/restock`, { method: 'POST', body: { quantity: 100 } });
    else if (b.dataset.doctor) await api(`doctors/${b.dataset.doctor}`, { method: 'PATCH', body: { available: b.dataset.available === '1' } });
    else return;
    toast('Saved');
    views[current]();
  } catch (error) { toast(error.message, true); }
});

$('#patient-search').addEventListener('input', () => { clearTimeout(views.searchTimer); views.searchTimer = setTimeout(views.patients, 250); });
$('#appointment-filter').addEventListener('change', views.appointments);
$('#system-refresh').addEventListener('click', views.system);

// ---------- start ----------
fetch('/config.json').then(r => r.json()).then(config => {
  $('#hospital-name').textContent = config.hospital_name;
  document.title = `${config.hospital_name} · Health Management System`;
  $('#env').textContent = `${config.environment} · v${config.version}`;
  $('#served').textContent = `frontend Pod: ${config.pod}`;
  $('#version').textContent = `v${config.version}`;
  const major = parseInt(String(config.version).split('.')[0], 10) || 1;
  document.body.classList.toggle('v2', major >= 2);
  V2UI = major >= 2;
  if (V2UI) views[current]();   // redraw the open page with the v2 columns
  const banner = config.banner || (major >= 2 ? `New in LTHMS ${config.version}: a fresh look and a live version badge. Served by ${config.pod}.` : '');
  if (banner) { $('#banner').textContent = banner; $('#banner').hidden = false; }
}).catch(() => {});
const fromHash = () => (location.hash.slice(1) in views && location.hash.slice(1) !== 'searchTimer' ? location.hash.slice(1) : 'dashboard');
window.addEventListener('hashchange', () => { if (fromHash() !== current) show(fromHash()); });
show(fromHash());
