import '../lib/src/database.dart';
import '../lib/src/security.dart';

void main() {
  final database = FoodAidDatabase.open();
  final now = DateTime.now().toUtc().toIso8601String();
  _ensureUser(
    database,
    id: 'demo-admin',
    name: 'Food Aid Admin',
    email: 'admin@foodaid.local',
    password: 'demo1234',
    role: 'admin',
    verification: 'approved',
    now: now,
  );
  _ensureUser(
    database,
    id: 'demo-ngo',
    name: 'Cairo Community Kitchen',
    email: 'ngo@foodaid.local',
    password: 'demo1234',
    role: 'ngo',
    verification: 'approved',
    organization: 'Cairo Community Kitchen',
    phone: '01000000000',
    address: 'Dokki, Giza, Egypt',
    latitude: 30.038,
    longitude: 31.212,
    now: now,
  );
  _ensureUser(
    database,
    id: 'demo-donor',
    name: 'Demo Donor',
    email: 'donor@foodaid.local',
    password: 'demo1234',
    role: 'donor',
    verification: 'approved',
    phone: '01000000001',
    address: 'Tahrir Square, Cairo, Egypt',
    latitude: 30.0444,
    longitude: 31.2357,
    now: now,
  );
  database.close();
  print('Demo accounts are ready. Password for all accounts: demo1234');
  print('  admin@foodaid.local');
  print('  ngo@foodaid.local');
  print('  donor@foodaid.local');
}

void _ensureUser(
  FoodAidDatabase database, {
  required String id,
  required String name,
  required String email,
  required String password,
  required String role,
  required String verification,
  required String now,
  String phone = '',
  String? organization,
  String? address,
  double? latitude,
  double? longitude,
}) {
  if (database.first('SELECT id FROM users WHERE email = ?', [email]) != null)
    return;
  database.execute(
    '''INSERT INTO users (
      id, name, email, password_hash, role, phone, organization_name,
      address, latitude, longitude, is_verified, verification_status,
      is_active, created_at, updated_at
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, 1, ?, ?)''',
    [
      id,
      name,
      email,
      PasswordSecurity.hash(password),
      role,
      phone,
      organization,
      address,
      latitude,
      longitude,
      verification,
      now,
      now,
    ],
  );
}
