import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

import '../lib/src/database.dart';
import '../lib/src/security.dart';
import '../lib/src/server.dart';

void main() {
  late Directory temp;
  late FoodAidDatabase database;
  late FoodAidServer server;
  final tokens = <String, String>{};
  const donorId = 'donor-1';

  setUp(() {
    temp = Directory.systemTemp.createTempSync('food_aid_matching_test_');
    database = FoodAidDatabase.open(
      filePath: p.join(temp.path, 'food_aid.sqlite'),
    );
    server = FoodAidServer(database);
    tokens.clear();
    _addUser(database, tokens, id: donorId, role: 'donor', name: 'Donor');
  });

  tearDown(() {
    database.close();
    temp.deleteSync(recursive: true);
  });

  test('system choice prefers a compatible open emergency request', () async {
    _addNgo(database, tokens, id: 'near-ngo', latitude: 30.045);
    _addNgo(database, tokens, id: 'emergency-ngo', latitude: 30.07);
    _addEmergency(database, id: 'emergency-1', ngoId: 'emergency-ngo');

    final donation = await _createDonation(
      server,
      tokens[donorId]!,
      selectionMode: 'system',
    );

    expect(donation['status'], 'pending');
    expect(donation['selectionMode'], 'system');
    expect(donation['ngoId'], 'emergency-ngo');
    expect(donation['emergencyRequestId'], 'emergency-1');
    expect(
      database.first('SELECT status FROM emergency_requests WHERE id = ?', [
        'emergency-1',
      ])!['status'],
      'assigned',
    );
  });

  test('system choice selects the nearest approved NGO within 50 km', () async {
    _addNgo(database, tokens, id: 'near-ngo', latitude: 30.046);
    _addNgo(database, tokens, id: 'far-ngo', latitude: 30.20);

    final donation = await _createDonation(
      server,
      tokens[donorId]!,
      selectionMode: 'system',
    );

    expect(donation['status'], 'pending');
    expect(donation['ngoId'], 'near-ngo');
    expect(donation['emergencyRequestId'], isNull);
  });

  test('system choice remains pending without an NGO within 50 km', () async {
    _addNgo(database, tokens, id: 'far-ngo', latitude: 31.0);

    final donation = await _createDonation(
      server,
      tokens[donorId]!,
      selectionMode: 'system',
    );

    expect(donation['status'], 'pending');
    expect(donation['ngoId'], isNull);
    expect(donation['selectionMode'], 'system');
  });

  test(
    'system rejection records the NGO and assigns the next suitable NGO',
    () async {
      _addNgo(database, tokens, id: 'first-ngo', latitude: 30.045);
      _addNgo(database, tokens, id: 'second-ngo', latitude: 30.06);
      final created = await _createDonation(
        server,
        tokens[donorId]!,
        selectionMode: 'system',
      );
      final donationId = created['id'].toString();
      expect(created['ngoId'], 'first-ngo');

      final rejection = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/reject',
        token: tokens['first-ngo']!,
        body: {'reason': 'Capacity is full'},
      );
      expect(rejection.statusCode, 200);

      final current = await _getDonation(server, tokens[donorId]!, donationId);
      expect(current['selectionMode'], 'system');
      expect(current['status'], 'pending');
      expect(current['ngoId'], 'second-ngo');
      expect(current['rejectedNgoIds'], contains('first-ngo'));
      expect(
        database.first(
          'SELECT COUNT(*) AS count FROM notifications WHERE user_id = ? AND type = ?',
          [donorId, 'donation_rejected'],
        )!['count'],
        1,
      );
    },
  );

  test(
    'system rejection stays pending and emergency rematch skips rejector',
    () async {
      _addNgo(database, tokens, id: 'rejecting-ngo', latitude: 30.045);
      final created = await _createDonation(
        server,
        tokens[donorId]!,
        selectionMode: 'system',
      );
      final donationId = created['id'].toString();

      await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/reject',
        token: tokens['rejecting-ngo']!,
        body: {'reason': 'No capacity'},
      );
      final afterReject = await _getDonation(
        server,
        tokens[donorId]!,
        donationId,
      );
      expect(afterReject['status'], 'pending');
      expect(afterReject['ngoId'], isNull);
      expect(afterReject['rejectedNgoIds'], contains('rejecting-ngo'));

      final emergency = await _request(
        server,
        'POST',
        '/api/emergencies',
        token: tokens['rejecting-ngo']!,
        body: {
          'quantity': 10,
          'mealType': 'veg',
          'foodType': 'cookedMeal',
          'ngoLocation': {'latitude': 30.045, 'longitude': 31.2357},
          'radiusKm': 20,
          'expiryDate': DateTime.now()
              .toUtc()
              .add(const Duration(hours: 2))
              .toIso8601String(),
        },
      );
      expect(emergency.statusCode, 201);

      final afterEmergency = await _getDonation(
        server,
        tokens[donorId]!,
        donationId,
      );
      expect(afterEmergency['status'], 'pending');
      expect(afterEmergency['ngoId'], isNull);
    },
  );

  test(
    'donor-selected rejection permits reassigning the same donation',
    () async {
      _addNgo(database, tokens, id: 'first-ngo', latitude: 30.045);
      _addNgo(database, tokens, id: 'second-ngo', latitude: 30.06);
      final created = await _createDonation(
        server,
        tokens[donorId]!,
        selectionMode: 'donor',
        ngoId: 'first-ngo',
      );
      final donationId = created['id'].toString();

      final rejection = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/reject',
        token: tokens['first-ngo']!,
        body: {'reason': 'Food type not needed'},
      );
      expect(rejection.statusCode, 200);
      final waiting = await _getDonation(server, tokens[donorId]!, donationId);
      expect(waiting['status'], 'pending');
      expect(waiting['ngoId'], isNull);
      expect(waiting['selectionMode'], 'donor');
      expect(waiting['rejectedNgoIds'], contains('first-ngo'));

      final repeated = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/reassign',
        token: tokens[donorId]!,
        body: {'ngoId': 'first-ngo'},
      );
      expect(repeated.statusCode, 409);

      final reassigned = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/reassign',
        token: tokens[donorId]!,
        body: {'ngoId': 'second-ngo'},
      );
      expect(reassigned.statusCode, 200);
      final result = jsonDecode(await reassigned.readAsString()) as Map;
      final donation = result['donation'] as Map;
      expect(donation['id'], donationId);
      expect(donation['status'], 'pending');
      expect(donation['ngoId'], 'second-ngo');
    },
  );

  test(
    'closing a matched emergency rematches system donation for approval',
    () async {
      _addNgo(database, tokens, id: 'closed-ngo', latitude: 30.07);
      _addNgo(database, tokens, id: 'next-ngo', latitude: 30.05);
      _addEmergency(database, id: 'emergency-close', ngoId: 'closed-ngo');
      final created = await _createDonation(
        server,
        tokens[donorId]!,
        selectionMode: 'system',
      );
      final donationId = created['id'].toString();
      expect(created['ngoId'], 'closed-ngo');
      expect(created['status'], 'pending');

      final closed = await _request(
        server,
        'POST',
        '/api/emergencies/emergency-close/close',
        token: tokens['closed-ngo']!,
      );
      expect(closed.statusCode, 200);

      final current = await _getDonation(server, tokens[donorId]!, donationId);
      expect(current['status'], 'pending');
      expect(current['ngoId'], 'next-ngo');
      expect(current['emergencyRequestId'], isNull);
      expect(current['rejectedNgoIds'], contains('closed-ngo'));
    },
  );

  test(
    'transfer resets acceptance and removes old delivery code and SMS',
    () async {
      _addNgo(database, tokens, id: 'old-ngo', latitude: 30.045);
      _addNgo(database, tokens, id: 'new-ngo', latitude: 30.06);
      _addEmergency(database, id: 'emergency-transfer', ngoId: 'old-ngo');
      final created = await _createDonation(
        server,
        tokens[donorId]!,
        selectionMode: 'donor',
        ngoId: 'old-ngo',
        emergencyRequestId: 'emergency-transfer',
      );
      final donationId = created['id'].toString();

      final approval = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/approve',
        token: tokens['old-ngo']!,
      );
      expect(approval.statusCode, 200);
      final code = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/delivery-code',
        token: tokens[donorId]!,
        body: {'forceNew': false},
      );
      expect(code.statusCode, 200);
      expect(
        database.first(
          'SELECT COUNT(*) AS count FROM sms_outbox WHERE donation_id = ?',
          [donationId],
        )!['count'],
        1,
      );

      final transfer = await _request(
        server,
        'POST',
        '/api/emergencies/emergency-transfer/transfer',
        token: tokens['old-ngo']!,
        body: {'targetNgoId': 'new-ngo'},
      );
      expect(transfer.statusCode, 200);
      final current = await _getDonation(server, tokens[donorId]!, donationId);
      expect(current['status'], 'pending');
      expect(current['ngoId'], 'new-ngo');
      expect(
        database.first(
          'SELECT COUNT(*) AS count FROM delivery_challenges WHERE donation_id = ?',
          [donationId],
        )!['count'],
        0,
      );
      expect(
        database.first(
          'SELECT COUNT(*) AS count FROM sms_outbox WHERE donation_id = ?',
          [donationId],
        )!['count'],
        0,
      );

      final newNgoApproval = await _request(
        server,
        'POST',
        '/api/donations/' + donationId + '/approve',
        token: tokens['new-ngo']!,
      );
      expect(newNgoApproval.statusCode, 200);
    },
  );

  test(
    'migration adds selection mode and rejection table without losing donations',
    () {
      var projectRoot = Directory.current;
      if (!File(
        p.join(projectRoot.path, 'database', 'schema.sql'),
      ).existsSync()) {
        projectRoot = projectRoot.parent;
      }
      final schema = File(p.join(projectRoot.path, 'database', 'schema.sql'));
      final legacyPath = p.join(temp.path, 'legacy.sqlite');
      final legacySchema = schema
          .readAsStringSync()
          .replaceFirst(
            RegExp(
              r"    selection_mode TEXT NOT NULL DEFAULT 'donor'\s+CHECK \(selection_mode IN \('donor', 'system'\)\),\s+",
            ),
            '',
          )
          .replaceFirst(
            RegExp(
              r'CREATE TABLE IF NOT EXISTS donation_ngo_rejections \([\s\S]*?\);\s*',
            ),
            '',
          );
      final legacy = sqlite.sqlite3.open(legacyPath);
      legacy.execute(legacySchema);
      final now = DateTime.now().toUtc().toIso8601String();
      legacy.execute(
        '''INSERT INTO users (id, name, email, password_hash, role, created_at, updated_at)
         VALUES ('legacy-donor', 'Legacy Donor', 'legacy@example.test', 'x', 'donor', ?, ?)''',
        [now, now],
      );
      legacy.execute(
        '''INSERT INTO donations (
        id, donor_id, donor_name, title, description, food_type, meal_type,
        quantity, unit, status, pickup_address, expiry_date, created_at, updated_at
      ) VALUES ('legacy-donation', 'legacy-donor', 'Legacy Donor', 'Food',
        '', 'cookedMeal', 'veg', 2, 'servings', 'pending', 'Address', ?, ?, ?)''',
        [
          DateTime.now().toUtc().add(const Duration(days: 1)).toIso8601String(),
          now,
          now,
        ],
      );
      legacy.close();

      final migrated = FoodAidDatabase.open(filePath: legacyPath);
      addTearDown(migrated.close);
      expect(
        migrated.first('SELECT selection_mode FROM donations WHERE id = ?', [
          'legacy-donation',
        ])!['selection_mode'],
        'donor',
      );
      expect(
        migrated.first(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
          ['donation_ngo_rejections'],
        )!['name'],
        'donation_ngo_rejections',
      );
    },
  );
}

void _addUser(
  FoodAidDatabase db,
  Map<String, String> tokens, {
  required String id,
  required String role,
  required String name,
  String? organizationName,
  double? latitude,
  String? phone,
}) {
  final now = DateTime.now().toUtc().toIso8601String();
  db.execute(
    '''INSERT INTO users (
      id, name, email, password_hash, role, phone, organization_name,
      address, latitude, longitude, is_verified, verification_status,
      is_active, created_at, updated_at
    ) VALUES (?, ?, ?, 'unused', ?, ?, ?, 'Test address', ?, 31.2357,
              1, 'approved', 1, ?, ?)''',
    [
      id,
      name,
      id + '@example.test',
      role,
      phone ?? '01000000000',
      organizationName,
      latitude,
      now,
      now,
    ],
  );
  tokens[id] = PasswordSecurity.createSession(db, id);
}

void _addNgo(
  FoodAidDatabase db,
  Map<String, String> tokens, {
  required String id,
  required double latitude,
}) {
  _addUser(
    db,
    tokens,
    id: id,
    role: 'ngo',
    name: id,
    organizationName: id,
    latitude: latitude,
    phone: '01011111111',
  );
}

void _addEmergency(
  FoodAidDatabase db, {
  required String id,
  required String ngoId,
}) {
  final ngo = db.first('SELECT * FROM users WHERE id = ?', [ngoId])!;
  final now = DateTime.now().toUtc();
  db.execute(
    '''INSERT INTO emergency_requests (
      id, ngo_id, ngo_name, meal_type, food_type, quantity,
      ngo_address, ngo_latitude, ngo_longitude, radius_km, status,
      expiry_date, created_at, updated_at
    ) VALUES (?, ?, ?, 'veg', 'cookedMeal', 10, ?, ?, ?, 30, 'open', ?, ?, ?)''',
    [
      id,
      ngoId,
      ngo['organization_name'],
      ngo['address'],
      ngo['latitude'],
      ngo['longitude'],
      now.add(const Duration(hours: 2)).toIso8601String(),
      now.toIso8601String(),
      now.toIso8601String(),
    ],
  );
}

Future<Map<String, dynamic>> _createDonation(
  FoodAidServer server,
  String donorToken, {
  required String selectionMode,
  String? ngoId,
  String? emergencyRequestId,
}) async {
  final body = <String, dynamic>{
    'title': 'Fresh food',
    'description': 'Test donation',
    'foodType': 'cookedMeal',
    'mealType': 'veg',
    'quantity': 5,
    'unit': 'servings',
    'pickupAddress': 'Donor location',
    'pickupLocation': {'latitude': 30.0444, 'longitude': 31.2357},
    'deliveryAt': DateTime.now()
        .toUtc()
        .add(const Duration(hours: 1))
        .toIso8601String(),
    'expiryDate': DateTime.now()
        .toUtc()
        .add(const Duration(days: 1))
        .toIso8601String(),
    'selectionMode': selectionMode,
    if (ngoId != null) 'ngoId': ngoId,
    if (emergencyRequestId != null) 'emergencyRequestId': emergencyRequestId,
  };
  final response = await _request(
    server,
    'POST',
    '/api/donations',
    token: donorToken,
    body: body,
  );
  expect(response.statusCode, 201);
  final decoded = jsonDecode(await response.readAsString()) as Map;
  return Map<String, dynamic>.from(decoded['donation'] as Map);
}

Future<Map<String, dynamic>> _getDonation(
  FoodAidServer server,
  String donorToken,
  String donationId,
) async {
  final response = await _request(
    server,
    'GET',
    '/api/donations/' + donationId,
    token: donorToken,
  );
  expect(response.statusCode, 200);
  final decoded = jsonDecode(await response.readAsString()) as Map;
  return Map<String, dynamic>.from(decoded['donation'] as Map);
}

Future<Response> _request(
  FoodAidServer server,
  String method,
  String path, {
  required String token,
  Map<String, dynamic>? body,
}) async => await server.handler(
  Request(
    method,
    Uri.parse('http://localhost' + path),
    headers: {
      'authorization': 'Bearer ' + token,
      if (body != null) 'content-type': 'application/json',
    },
    body: body == null ? null : jsonEncode(body),
  ),
);
