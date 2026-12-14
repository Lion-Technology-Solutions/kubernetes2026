"""Demo data shared by the services, so names line up across patient, doctor, appointment and billing."""

PATIENTS = [
    # mrn, first, last, date_of_birth, gender, phone, email, blood_type, allergies
    ('LT-100001', 'Amara', 'Okafor', '1988-04-12', 'Female', '+234 803 555 0101', 'amara.okafor@example.com', 'O+', 'Penicillin'),
    ('LT-100002', 'Daniel', 'Mensah', '1975-09-30', 'Male', '+233 24 555 0102', 'daniel.mensah@example.com', 'A+', ''),
    ('LT-100003', 'Sophie', 'Tremblay', '1992-01-22', 'Female', '+1 416 555 0103', 'sophie.tremblay@example.com', 'B-', 'Latex'),
    ('LT-100004', 'Ngozi', 'Eze', '2001-07-08', 'Female', '+234 806 555 0104', 'ngozi.eze@example.com', 'AB+', ''),
    ('LT-100005', 'Marcus', 'Johnson', '1965-11-17', 'Male', '+1 647 555 0105', 'marcus.johnson@example.com', 'O-', 'Sulfa drugs'),
    ('LT-100006', 'Fatima', 'Bello', '1999-03-03', 'Female', '+237 6 7555 0106', 'fatima.bello@example.com', 'A-', ''),
    ('LT-100007', 'Kwame', 'Asante', '1983-12-25', 'Male', '+233 20 555 0107', 'kwame.asante@example.com', 'B+', 'Peanuts'),
    ('LT-100008', 'Emily', 'Chen', '2010-05-14', 'Female', '+1 905 555 0108', 'emily.chen@example.com', 'O+', ''),
]

DOCTORS = [
    # first, last, specialty, department, phone, email
    ('Grace', 'Adeyemi', 'Cardiologist', 'Cardiology', '+1 416 555 0201', 'g.adeyemi@liontech-health.example'),
    ('Samuel', 'Nkemelu', 'Pediatrician', 'Pediatrics', '+1 416 555 0202', 's.nkemelu@liontech-health.example'),
    ('Laura', 'Martin', 'General Practitioner', 'General Medicine', '+1 416 555 0203', 'l.martin@liontech-health.example'),
    ('Ibrahim', 'Diallo', 'Orthopedic Surgeon', 'Orthopedics', '+1 416 555 0204', 'i.diallo@liontech-health.example'),
    ('Chiamaka', 'Obi', 'Obstetrician', 'Maternity', '+1 416 555 0205', 'c.obi@liontech-health.example'),
    ('Robert', 'Fischer', 'Neurologist', 'Neurology', '+1 416 555 0206', 'r.fischer@liontech-health.example'),
    ('Aisha', 'Kamara', 'Emergency Physician', 'Emergency', '+1 416 555 0207', 'a.kamara@liontech-health.example'),
    ('Paul', 'Fotso', 'Dermatologist', 'Dermatology', '+1 416 555 0208', 'p.fotso@liontech-health.example'),
]

# patient index, doctor index, day offset, hour, reason, status
APPOINTMENTS = [
    (0, 0, 0, 9, 'Chest pain follow-up', 'checked-in'),
    (1, 2, 0, 10, 'Annual physical', 'scheduled'),
    (7, 1, 0, 11, 'Vaccination', 'scheduled'),
    (2, 5, 0, 14, 'Migraine review', 'scheduled'),
    (4, 3, -1, 13, 'Knee pain', 'completed'),
    (3, 4, 1, 9, 'Prenatal check', 'scheduled'),
    (6, 6, -2, 20, 'Sprained ankle', 'completed'),
    (5, 7, 2, 15, 'Skin rash', 'scheduled'),
]

# appointment number (1-based), description, amount in cents, status
INVOICES = [
    (5, 'Orthopedic consultation and X-ray', 18500, 'paid'),
    (7, 'Emergency visit', 32000, 'unpaid'),
    (1, 'Cardiology consultation and ECG', 24000, 'unpaid'),
]

MEDICINES = [
    # name, form, strength, stock, unit price cents, reorder level
    ('Amoxicillin', 'Capsule', '500 mg', 420, 35, 100),
    ('Paracetamol', 'Tablet', '500 mg', 1200, 8, 300),
    ('Ibuprofen', 'Tablet', '400 mg', 640, 12, 200),
    ('Metformin', 'Tablet', '850 mg', 85, 20, 100),
    ('Amlodipine', 'Tablet', '5 mg', 300, 25, 100),
    ('Salbutamol inhaler', 'Inhaler', '100 mcg', 24, 950, 30),
    ('Artemether/Lumefantrine', 'Tablet', '20/120 mg', 180, 110, 60),
    ('Omeprazole', 'Capsule', '20 mg', 260, 30, 80),
    ('Cetirizine', 'Tablet', '10 mg', 40, 15, 50),
    ('Insulin glargine', 'Injection', '100 IU/ml', 12, 4500, 20),
]

PRESCRIPTIONS = [
    # patient index, medicine index, dosage, quantity, status
    (0, 4, '1 tablet daily', 30, 'dispensed'),
    (4, 2, '1 tablet every 8 hours after food', 21, 'dispensed'),
    (2, 1, '2 tablets as needed, max 8 a day', 16, 'pending'),
]


def patient_name(index):
    return f'{PATIENTS[index][1]} {PATIENTS[index][2]}'


def doctor_name(index):
    return f'Dr. {DOCTORS[index][0]} {DOCTORS[index][1]}'
