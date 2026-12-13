import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shelf/shelf.dart';
import 'package:shelf_cors_headers/shelf_cors_headers.dart';
import 'package:shelf_router/shelf_router.dart';

import 'database.dart';
import 'security.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.status, this.message);
  final int status;
  final String message;
}

class FoodAidServer {
  FoodAidServer(this.database) {
    _router = Router()
      ..get('/api/health', _health)
      ..post('/api/auth/register', _register)
      ..post('/api/auth/register/verify', _verifyRegistration)
      ..post('/api/auth/register/resend', _resendRegistrationCode)
      ..post('/api/auth/login', _login)
      ..post('/api/auth/logout', _logout)
      ..get('/api/auth/me', _me)
      ..patch('/api/auth/profile', _updateProfile)
      ..get('/api/ngos', _listApprovedNgos)
      ..get('/api/donations', _listDonations)
      ..post('/api/donations', _createDonation)
      ..get('/api/donations/<id>', _getDonation)
      ..post('/api/donations/<id>/approve', _approveDonation)
      ..post('/api/donations/<id>/reject', _rejectDonation)
      ..post('/api/donations/<id>/reassign', _reassignDonation)
      ..post('/api/donations/<id>/delivery-code', _requestDeliveryCode)
      ..post('/api/donations/<id>/verify-delivery', _verifyDeliveryCode)
      ..get('/api/emergencies', _listEmergencies)
      ..post('/api/emergencies', _createEmergency)
      ..get('/api/emergencies/transfer-targets', _transferTargets)
      ..post('/api/emergencies/<id>/close', _closeEmergency)
      ..post('/api/emergencies/<id>/transfer', _transferEmergency)
      ..get('/api/notifications', _listNotifications)
      ..post('/api/notifications/<id>/read', _markNotificationRead)
      ..get('/api/simulated-sms', _listSimulatedSms)
      ..post('/api/simulated-sms/<id>/read', _markSimulatedSmsRead)
      ..get('/api/admin/stats', _adminStats)
      ..get('/api/admin/users', _adminUsers)
      ..post('/api/admin/users', _createAdminUser)
      ..post('/api/admin/users/<id>/approve', _approveNgo)
      ..post('/api/admin/users/<id>/reject', _rejectNgo)
      ..delete('/api/admin/users/<id>', _deactivateUser)
      ..post('/api/admin/reset', _resetData);
  }

  final FoodAidDatabase database;
  final Random _random = Random.secure();
  late final Router _router;

  Handler get handler => const Pipeline()
      .addMiddleware(corsHeaders())
      .addMiddleware(logRequests())
      .addHandler(_handleErrors);

  Future<Response> _handleErrors(Request request) async {
    try {
      return await _router(request);
    } on ApiFailure catch (error) {
      return _jsonResponse(error.status, {'error': error.message});
    } on FormatException {
      return _jsonResponse(400, {
        'error': 'The request body must be valid JSON.',
      });
    } catch (error, stackTrace) {
      print('API error: $error\n$stackTrace');
      return _jsonResponse(500, {
        'error': 'The server could not complete the request.',
      });
    }
  }

  Response _health(Request request) => _jsonResponse(200, {
    'status': 'ok',
    'service': 'Food Aid Dart API',
    'database': 'SQLite',
    'smsMode': 'simulated-local',
    'timestamp': _now(),
  });

  Future<Response> _register(Request request) async {
    final body = await _body(request);
    final name = _string(body['name']).trim();
    final email = _string(body['email']).trim().toLowerCase();
    final password = _string(body['password']);
    final role = _string(body['role']);
    if (name.isEmpty ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ||
        password.length < 8) {
      throw const ApiFailure(
        400,
        'Enter a name, a valid email, and a password of at least 8 characters.',
      );
    }
    if (role != 'donor' && role != 'ngo') {
      throw const ApiFailure(
        400,
        'Only donor and NGO accounts can register here.',
      );
    }
    if (role == 'donor' && _nullableString(body['donorType']) == null) {
      throw const ApiFailure(400, 'Choose a donor category.');
    }
    if (role == 'ngo' && _nullableString(body['organizationName']) == null) {
      throw const ApiFailure(400, 'Enter the association name.');
    }
    if (database.first('SELECT id FROM users WHERE email = ?', [email]) !=
        null) {
      throw const ApiFailure(409, 'An account with this email already exists.');
    }

    final now = DateTime.now().toUtc();
    final pending = database.first(
      'SELECT created_at FROM pending_registrations WHERE email = ?',
      [email],
    );
    if (pending != null &&
        _date(
          pending['created_at'],
        )!.isAfter(now.subtract(const Duration(seconds: 60)))) {
      throw const ApiFailure(
        429,
        'A code was just created. Wait 60 seconds before requesting another.',
      );
    }

    final code = PasswordSecurity.newDeliveryCode();
    final location = _location(body['location']);
    database.execute(
      '''INSERT INTO pending_registrations (
        email, name, password_hash, role, phone, donor_type,
        organization_name, organization_description, address, latitude,
        longitude, code_hash, expires_at, attempts_used, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
      ON CONFLICT(email) DO UPDATE SET
        name = excluded.name, password_hash = excluded.password_hash,
        role = excluded.role, phone = excluded.phone,
        donor_type = excluded.donor_type,
        organization_name = excluded.organization_name,
        organization_description = excluded.organization_description,
        address = excluded.address, latitude = excluded.latitude,
        longitude = excluded.longitude, code_hash = excluded.code_hash,
        expires_at = excluded.expires_at, attempts_used = 0,
        created_at = excluded.created_at''',
      [
        email,
        name,
        PasswordSecurity.hash(password),
        role,
        _string(body['phone']),
        _nullableString(body['donorType']),
        _nullableString(body['organizationName']),
        _nullableString(body['organizationDescription']),
        _nullableString(body['address']),
        location?['latitude'],
        location?['longitude'],
        PasswordSecurity.hashRegistrationCode(email, code),
        now.add(const Duration(minutes: 5)).toIso8601String(),
        now.toIso8601String(),
      ],
    );
    return _jsonResponse(201, {
      'email': email,
      'demoCode': code,
      'expiresInSeconds': 300,
      'resendAfterSeconds': 60,
      'delivery': 'local_demo',
    });
  }

  Future<Response> _resendRegistrationCode(Request request) async {
    final body = await _body(request);
    final email = _string(body['email']).trim().toLowerCase();
    final pending = database.first(
      'SELECT * FROM pending_registrations WHERE email = ?',
      [email],
    );
    if (pending == null) {
      throw const ApiFailure(404, 'No pending registration was found.');
    }
    final now = DateTime.now().toUtc();
    if (_date(
      pending['created_at'],
    )!.isAfter(now.subtract(const Duration(seconds: 60)))) {
      throw const ApiFailure(
        429,
        'Wait 60 seconds before requesting a new code.',
      );
    }

    final code = PasswordSecurity.newDeliveryCode();
    database.execute(
      '''UPDATE pending_registrations SET code_hash = ?, expires_at = ?,
         attempts_used = 0, created_at = ? WHERE email = ?''',
      [
        PasswordSecurity.hashRegistrationCode(email, code),
        now.add(const Duration(minutes: 5)).toIso8601String(),
        now.toIso8601String(),
        email,
      ],
    );
    return _jsonResponse(200, {
      'email': email,
      'demoCode': code,
      'expiresInSeconds': 300,
      'resendAfterSeconds': 60,
      'delivery': 'local_demo',
    });
  }

  Future<Response> _verifyRegistration(Request request) async {
    final body = await _body(request);
    final email = _string(body['email']).trim().toLowerCase();
    final code = _string(body['code']).trim();
    if (email.isEmpty || !RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const ApiFailure(400, 'Enter the six-digit verification code.');
    }
    final pending = database.first(
      'SELECT * FROM pending_registrations WHERE email = ?',
      [email],
    );
    if (pending == null) {
      throw const ApiFailure(404, 'No pending registration was found.');
    }
    if (!_date(pending['expires_at'])!.isAfter(DateTime.now().toUtc())) {
      throw const ApiFailure(410, 'This code expired. Request a new one.');
    }
    final attempts = _integer(pending['attempts_used']) ?? 0;
    if (attempts >= 5) {
      throw const ApiFailure(
        429,
        'Too many incorrect attempts. Wait 60 seconds and request a new code.',
      );
    }
    final expectedHash = PasswordSecurity.hashRegistrationCode(email, code);
    if (!PasswordSecurity.constantTimeStringEquals(
      _string(pending['code_hash']),
      expectedHash,
    )) {
      database.execute(
        'UPDATE pending_registrations SET attempts_used = attempts_used + 1 WHERE email = ?',
        [email],
      );
      throw const ApiFailure(400, 'The verification code is incorrect.');
    }
    if (database.first('SELECT id FROM users WHERE email = ?', [email]) !=
        null) {
      database.execute('DELETE FROM pending_registrations WHERE email = ?', [
        email,
      ]);
      throw const ApiFailure(409, 'An account with this email already exists.');
    }

    final id = _id('usr');
    final now = _now();
    final approved = pending['role'] == 'donor';
    database.transaction(() {
      database.execute(
        '''INSERT INTO users (
          id, name, email, password_hash, role, phone, donor_type,
          organization_name, organization_description, address,
          latitude, longitude, is_verified, verification_status,
          created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)''',
        [
          id,
          pending['name'],
          email,
          pending['password_hash'],
          pending['role'],
          pending['phone'],
          pending['donor_type'],
          pending['organization_name'],
          pending['organization_description'],
          pending['address'],
          pending['latitude'],
          pending['longitude'],
          approved ? 'approved' : 'pending',
          now,
          now,
        ],
      );
      database.execute('DELETE FROM pending_registrations WHERE email = ?', [
        email,
      ]);
    });
    final token = PasswordSecurity.createSession(database, id);
    final user = database.first('SELECT * FROM users WHERE id = ?', [id])!;
    return _jsonResponse(201, {'token': token, 'user': _userJson(user)});
  }

  Future<Response> _login(Request request) async {
    final body = await _body(request);
    final email = _string(body['email']).toLowerCase();
    final user = database.first('SELECT * FROM users WHERE email = ?', [email]);
    if (user == null ||
        user['is_active'] == 0 ||
        !PasswordSecurity.verify(
          _string(body['password']),
          _string(user['password_hash']),
        )) {
      throw const ApiFailure(401, 'Email or password is incorrect.');
    }
    final token = PasswordSecurity.createSession(database, _string(user['id']));
    return _jsonResponse(200, {'token': token, 'user': _userJson(user)});
  }

  Future<Response> _logout(Request request) async {
    final user = _requireUser(request);
    final token = _bearerToken(request);
    database.execute('DELETE FROM sessions WHERE token_hash = ?', [
      PasswordSecurity.hashSessionToken(token),
    ]);
    return _jsonResponse(200, {'ok': true, 'userId': user['id']});
  }

  Response _me(Request request) =>
      _jsonResponse(200, {'user': _userJson(_requireUser(request))});

  Future<Response> _updateProfile(Request request) async {
    final user = _requireUser(request);
    final body = await _body(request);
    final existing = _locationFromRow(user);
    final location = body.containsKey('location')
        ? _location(body['location'])
        : existing;
    final now = _now();
    database.execute(
      '''UPDATE users SET name = ?, phone = ?, address = ?, latitude = ?,
         longitude = ?, avatar_url = ?, updated_at = ? WHERE id = ?''',
      [
        body.containsKey('name') ? _string(body['name']) : user['name'],
        body.containsKey('phone') ? _string(body['phone']) : user['phone'],
        body.containsKey('address')
            ? _nullableString(body['address'])
            : user['address'],
        location?['latitude'],
        location?['longitude'],
        body.containsKey('avatarUrl')
            ? _nullableString(body['avatarUrl'])
            : user['avatar_url'],
        now,
        user['id'],
      ],
    );
    return _jsonResponse(200, {
      'user': _userJson(
        database.first('SELECT * FROM users WHERE id = ?', [user['id']])!,
      ),
    });
  }

  Future<Response> _createDonation(Request request) async {
    final user = _requireRole(request, 'donor');
    final body = await _body(request);
    final quantity = _integer(body['quantity']);
    final expiry = _date(body['expiryDate']);
    final deliveryAt = _date(body['deliveryAt']);
    final now = DateTime.now().toUtc();
    final pickup = _location(body['pickupLocation']);
    final emergencyId = _nullableString(body['emergencyRequestId']);
    final requestedNgoId = _nullableString(body['ngoId']);
    final defaultMode = requestedNgoId != null || emergencyId != null
        ? 'donor'
        : 'system';
    final selectionMode = _string(body['selectionMode'] ?? defaultMode);
    if (!const ['donor', 'system'].contains(selectionMode)) {
      throw const ApiFailure(400, 'Choose a valid NGO selection mode.');
    }
    if (selectionMode == 'system' &&
        (requestedNgoId != null || emergencyId != null)) {
      throw const ApiFailure(
        400,
        'System selection cannot include a manually selected NGO or request.',
      );
    }
    if (selectionMode == 'donor' &&
        requestedNgoId == null &&
        emergencyId == null) {
      throw const ApiFailure(
        400,
        'Choose an NGO before submitting a donation.',
      );
    }
    if (_string(body['title']).isEmpty ||
        _string(body['pickupAddress']).isEmpty ||
        quantity == null ||
        quantity < 1 ||
        pickup == null) {
      throw const ApiFailure(
        400,
        'Title, quantity, address, and pickup coordinates are required.',
      );
    }
    if (!const [
      'cookedMeal',
      'rawGroceries',
      'packedFood',
      'bakeryItems',
      'beverages',
      'fruits',
      'vegetables',
      'other',
    ].contains(body['foodType'])) {
      throw const ApiFailure(400, 'Choose a valid food type.');
    }
    if (!const ['veg', 'nonVeg', 'both'].contains(body['mealType'] ?? 'both')) {
      throw const ApiFailure(400, 'Choose a valid meal type.');
    }
    if (expiry == null ||
        !expiry.isAfter(now) ||
        expiry.isAfter(now.add(const Duration(days: 30)))) {
      throw const ApiFailure(
        400,
        'The donation expiry must be within the next 30 days.',
      );
    }
    if (deliveryAt == null ||
        !deliveryAt.isAfter(now) ||
        !expiry.isAfter(deliveryAt)) {
      throw const ApiFailure(
        400,
        'Choose a delivery time after now and before the food expiry.',
      );
    }

    Map<String, Object?>? targetEmergency;
    Map<String, Object?>? targetNgo;
    String? targetNgoId;
    String? targetNgoName;
    String? targetNgoAddress;
    Map<String, double>? targetNgoLocation;

    if (emergencyId != null) {
      targetEmergency = database.first(
        '''SELECT e.*, u.is_active AS ngo_active,
           u.verification_status AS ngo_verification_status
           FROM emergency_requests e JOIN users u ON u.id = e.ngo_id
           WHERE e.id = ? AND u.role = 'ngo' ''',
        [emergencyId],
      );
      if (targetEmergency == null ||
          targetEmergency['status'] != 'open' ||
          targetEmergency['ngo_active'] != 1 ||
          targetEmergency['ngo_verification_status'] != 'approved' ||
          !_date(targetEmergency['expiry_date'])!.isAfter(now)) {
        throw const ApiFailure(409, 'This NGO request is no longer available.');
      }
      targetNgoId = _string(targetEmergency['ngo_id']);
      if (requestedNgoId != null && requestedNgoId != targetNgoId) {
        throw const ApiFailure(
          400,
          'The selected NGO does not own this emergency request.',
        );
      }
      targetNgo = database.first(
        '''SELECT * FROM users WHERE id = ? AND role = 'ngo'
           AND verification_status = 'approved' AND is_active = 1''',
        [targetNgoId],
      );
      if (targetNgo == null) {
        throw const ApiFailure(409, 'This NGO is no longer available.');
      }
      final remaining =
          (_integer(targetEmergency['quantity']) ?? 0) -
          (_integer(targetEmergency['fulfilled_quantity']) ?? 0);
      final requestedFood = _string(targetEmergency['food_type'] ?? 'any');
      if (quantity > remaining ||
          (requestedFood != 'any' && requestedFood != body['foodType']) ||
          !_mealTypesMatch(
            _string(body['mealType'] ?? 'both'),
            _string(targetEmergency['meal_type']),
          )) {
        throw const ApiFailure(
          400,
          'The donation food, meal type, or quantity does not fit this request.',
        );
      }
      final targetLocation = _locationFromEmergency(targetEmergency);
      if (targetLocation == null ||
          _distanceKm(pickup, targetLocation) >
              (_number(targetEmergency['radius_km']) ?? 30)) {
        throw const ApiFailure(
          400,
          'The pickup location is outside this NGO request radius.',
        );
      }
      targetNgoName = _string(targetEmergency['ngo_name']);
      targetNgoAddress = _string(targetEmergency['ngo_address']);
      targetNgoLocation = targetLocation;
    } else if (requestedNgoId != null) {
      targetNgo = database.first(
        '''SELECT * FROM users WHERE id = ? AND role = 'ngo'
           AND verification_status = 'approved' AND is_active = 1''',
        [requestedNgoId],
      );
      if (targetNgo == null) {
        throw const ApiFailure(409, 'This NGO is no longer available.');
      }
      targetNgoId = _string(targetNgo['id']);
      targetNgoName = _string(
        targetNgo['organization_name'] ?? targetNgo['name'],
      );
      targetNgoAddress = _string(targetNgo['address']);
      targetNgoLocation = _locationFromRow(targetNgo);
    }

    final id = _id('don');
    final timestamp = _now();
    database.transaction(() {
      database.execute(
        '''INSERT INTO donations (
          id, donor_id, donor_name, donor_type, selection_mode, ngo_id, ngo_name,
          emergency_request_id, title, description, food_type, meal_type,
          quantity, unit, status, pickup_address, pickup_latitude,
          pickup_longitude, delivery_address, delivery_latitude,
          delivery_longitude, delivery_at, expiry_date, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending',
                  ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)''',
        [
          id,
          user['id'],
          user['name'],
          user['donor_type'],
          selectionMode,
          targetNgoId,
          targetNgoName,
          emergencyId,
          _string(body['title']),
          _string(body['description']),
          body['foodType'],
          body['mealType'] ?? 'both',
          quantity,
          body['unit'] ?? 'servings',
          _string(body['pickupAddress']),
          pickup['latitude'],
          pickup['longitude'],
          targetNgoAddress,
          targetNgoLocation?['latitude'],
          targetNgoLocation?['longitude'],
          deliveryAt.toUtc().toIso8601String(),
          expiry.toUtc().toIso8601String(),
          timestamp,
          timestamp,
        ],
      );
      if (emergencyId != null) {
        database.execute(
          '''UPDATE emergency_requests SET status = 'assigned', donation_id = ?,
             donor_id = ?, donor_name = ?, updated_at = ?
             WHERE id = ? AND status = 'open' AND expiry_date > ?''',
          [id, user['id'], user['name'], timestamp, emergencyId, timestamp],
        );
        final reserved = database.first(
          'SELECT donation_id FROM emergency_requests WHERE id = ?',
          [emergencyId],
        );
        if (reserved?['donation_id'] != id) {
          throw const ApiFailure(409, 'This NGO request was just taken.');
        }
      }
    });

    if (selectionMode == 'system') {
      final matched = _matchDonation(id);
      if (!matched) {
        _notify(
          _string(user['id']),
          'Donation is waiting for an NGO',
          'No suitable approved NGO was found nearby yet. The donation will stay pending.',
          'donation_pending',
          donationId: id,
        );
      }
    } else {
      _notify(
        _string(user['id']),
        'Donation sent to ' + targetNgoName!,
        'Your offer is waiting for the NGO to approve it.',
        'donation_offer',
        donationId: id,
      );
      _notify(
        targetNgoId!,
        'A donor offered food to your association',
        'Review the donation and approve or decline it before arranging delivery.',
        'donation_offer',
        donationId: id,
      );
    }
    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ])!;
    return _jsonResponse(201, {'donation': _donationJson(donation)});
  }

  Response _listDonations(Request request) {
    final user = _requireUser(request);
    final List<Map<String, Object?>> rows;
    if (user['role'] == 'admin') {
      rows = database.select(
        'SELECT * FROM donations ORDER BY created_at DESC',
      );
    } else if (user['role'] == 'ngo') {
      rows = database.select(
        'SELECT * FROM donations WHERE ngo_id = ? ORDER BY updated_at DESC',
        [user['id']],
      );
    } else {
      rows = database.select(
        'SELECT * FROM donations WHERE donor_id = ? ORDER BY created_at DESC',
        [user['id']],
      );
    }
    return _jsonResponse(200, {'donations': rows.map(_donationJson).toList()});
  }

  Response _getDonation(Request request, String id) {
    final user = _requireUser(request);
    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ]);
    if (donation == null) throw const ApiFailure(404, 'Donation not found.');
    if (user['role'] != 'admin' &&
        user['id'] != donation['donor_id'] &&
        user['id'] != donation['ngo_id']) {
      throw const ApiFailure(403, 'You cannot view this donation.');
    }
    return _jsonResponse(200, {'donation': _donationJson(donation)});
  }

  Response _listApprovedNgos(Request request) {
    _requireRole(request, 'donor');
    final rows = database.select('''SELECT * FROM users WHERE role = 'ngo'
         AND verification_status = 'approved' AND is_active = 1
         ORDER BY organization_name, name''');
    return _jsonResponse(200, {
      'ngos': rows
          .map(
            (row) => {
              'uid': row['id'],
              'id': row['id'],
              'name': row['name'],
              'role': 'ngo',
              'organizationName': row['organization_name'],
              'organizationDescription': row['organization_description'],
              'address': row['address'],
              'location': _locationFromRow(row),
              'isVerified': row['is_verified'] == 1,
              'verificationStatus': row['verification_status'],
              'createdAt': row['created_at'],
            },
          )
          .toList(),
    });
  }

  Future<Response> _approveDonation(Request request, String id) async {
    final ngo = _requireRole(request, 'ngo');
    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ]);
    if (donation == null) throw const ApiFailure(404, 'Donation not found.');
    if (donation['ngo_id'] != ngo['id']) {
      throw const ApiFailure(403, 'This donation was offered to another NGO.');
    }
    if (donation['status'] != 'pending') {
      throw const ApiFailure(
        409,
        'This donation is no longer awaiting approval.',
      );
    }
    if (!_date(donation['expiry_date'])!.isAfter(DateTime.now().toUtc())) {
      throw const ApiFailure(409, 'This donation has expired.');
    }
    final emergencyId = donation['emergency_request_id'] as String?;
    if (emergencyId != null) {
      final emergency = database.first(
        'SELECT * FROM emergency_requests WHERE id = ?',
        [emergencyId],
      );
      if (emergency == null ||
          emergency['status'] != 'assigned' ||
          emergency['donation_id'] != id ||
          emergency['ngo_id'] != ngo['id'] ||
          !_date(emergency['expiry_date'])!.isAfter(DateTime.now().toUtc())) {
        throw const ApiFailure(
          409,
          'The linked emergency request is no longer active.',
        );
      }
    }
    database.execute(
      '''UPDATE donations SET status = 'accepted', updated_at = ?
         WHERE id = ? AND ngo_id = ? AND status = 'pending' ''',
      [_now(), id, ngo['id']],
    );
    final accepted = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ])!;
    if (accepted['status'] != 'accepted') {
      throw const ApiFailure(409, 'This donation was already handled.');
    }
    _notify(
      _string(accepted['donor_id']),
      'The NGO approved your donation',
      _string(accepted['ngo_name']) +
          ' approved it. Deliver the food at the agreed time; the delivery code is used after handoff.',
      'donation_approved',
      donationId: id,
    );
    return _jsonResponse(200, {'donation': _donationJson(accepted)});
  }

  Future<Response> _rejectDonation(Request request, String id) async {
    final ngo = _requireRole(request, 'ngo');
    final body = await _body(request);
    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ]);
    if (donation == null) throw const ApiFailure(404, 'Donation not found.');
    if (donation['ngo_id'] != ngo['id']) {
      throw const ApiFailure(403, 'This donation was offered to another NGO.');
    }
    if (donation['status'] != 'pending') {
      throw const ApiFailure(
        409,
        'This donation is no longer awaiting approval.',
      );
    }

    final reason = _string(body['reason']).trim();
    final donorId = _string(donation['donor_id']);
    final ngoId = _string(ngo['id']);
    final mode = _string(donation['selection_mode'] ?? 'donor');
    final emergencyId = donation['emergency_request_id'] as String?;
    final now = _now();
    database.transaction(() {
      _recordNgoRejection(id, ngoId, reason, now);
      database.execute(
        'DELETE FROM delivery_challenges WHERE donation_id = ?',
        [id],
      );
      database.execute('DELETE FROM sms_outbox WHERE donation_id = ?', [id]);
      if (emergencyId != null) {
        final emergency = database.first(
          'SELECT * FROM emergency_requests WHERE id = ?',
          [emergencyId],
        );
        if (emergency != null &&
            emergency['status'] == 'assigned' &&
            emergency['donation_id'] == id) {
          final stillValid = _date(
            emergency['expiry_date'],
          )!.isAfter(DateTime.now().toUtc());
          database.execute(
            '''UPDATE emergency_requests SET status = ?, donation_id = NULL,
               donor_id = NULL, donor_name = NULL, updated_at = ? WHERE id = ?''',
            [stillValid ? 'open' : 'expired', now, emergencyId],
          );
        }
      }
      database.execute(
        '''UPDATE donations SET status = 'pending', ngo_id = NULL, ngo_name = NULL,
           emergency_request_id = NULL, delivery_address = NULL,
           delivery_latitude = NULL, delivery_longitude = NULL,
           rejection_reason = ?, updated_at = ? WHERE id = ? AND status = 'pending' ''',
        [reason, now, id],
      );
    });

    var assignedNgoName = '';
    if (mode == 'system') {
      _matchDonation(id);
      assignedNgoName = _string(
        database.first('SELECT ngo_name FROM donations WHERE id = ?', [
          id,
        ])?['ngo_name'],
      );
    }
    final message = mode == 'system'
        ? (assignedNgoName.isEmpty
              ? 'The NGO declined. The donation is pending while the system looks for another suitable NGO.'
              : 'The NGO declined. Your donation is now waiting for approval from ' +
                    assignedNgoName +
                    '.')
        : 'The NGO declined. Your donation is pending; choose another approved NGO for this same donation.';
    _notify(
      donorId,
      'Your donation was declined',
      reason.isEmpty ? message : reason + ' ' + message,
      'donation_rejected',
      donationId: id,
    );
    final result = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ])!;
    return _jsonResponse(200, {'donation': _donationJson(result)});
  }

  Future<Response> _reassignDonation(Request request, String id) async {
    final donor = _requireRole(request, 'donor');
    final body = await _body(request);
    final requestedNgoId = _string(body['ngoId']);
    if (requestedNgoId.isEmpty) {
      throw const ApiFailure(400, 'Choose an NGO.');
    }
    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ]);
    if (donation == null || donation['donor_id'] != donor['id']) {
      throw const ApiFailure(404, 'Donation not found for this donor.');
    }
    if (donation['selection_mode'] != 'donor' ||
        donation['status'] != 'pending' ||
        donation['ngo_id'] != null) {
      throw const ApiFailure(
        409,
        'Only an unassigned donor-selected donation can be reassigned.',
      );
    }
    final target = database.first(
      '''SELECT * FROM users WHERE id = ? AND role = 'ngo'
         AND verification_status = 'approved' AND is_active = 1''',
      [requestedNgoId],
    );
    if (target == null) {
      throw const ApiFailure(409, 'This NGO is no longer available.');
    }
    if (_hasNgoRejection(id, requestedNgoId)) {
      throw const ApiFailure(
        409,
        'This NGO already declined this donation. Choose a different one.',
      );
    }
    final targetName = _string(target['organization_name'] ?? target['name']);
    database.execute(
      '''UPDATE donations SET ngo_id = ?, ngo_name = ?, delivery_address = ?,
         delivery_latitude = ?, delivery_longitude = ?, rejection_reason = NULL,
         updated_at = ? WHERE id = ? AND status = 'pending' AND ngo_id IS NULL''',
      [
        target['id'],
        targetName,
        target['address'] ?? '',
        target['latitude'],
        target['longitude'],
        _now(),
        id,
      ],
    );
    final updated = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ])!;
    if (updated['ngo_id'] != target['id']) {
      throw const ApiFailure(409, 'This donation was already assigned.');
    }
    _notify(
      _string(donor['id']),
      'Donation sent to ' + targetName,
      'Your offer is waiting for the NGO to approve it.',
      'donation_offer',
      donationId: id,
    );
    _notify(
      requestedNgoId,
      'A donor offered food to your association',
      'Review this donation and approve or decline it before arranging delivery.',
      'donation_offer',
      donationId: id,
    );
    return _jsonResponse(200, {'donation': _donationJson(updated)});
  }

  Future<Response> _createEmergency(Request request) async {
    final user = _requireRole(request, 'ngo');
    if (user['verification_status'] != 'approved') {
      throw const ApiFailure(
        403,
        'The NGO account must be approved before posting an emergency.',
      );
    }
    final body = await _body(request);
    final quantity = _integer(body['quantity']);
    final mealType = _string(body['mealType']);
    final foodType = _string(body['foodType'] ?? 'any');
    final now = DateTime.now().toUtc();
    final expiry =
        _date(body['expiryDate']) ?? now.add(const Duration(hours: 2));
    final location = _location(body['ngoLocation']) ?? _locationFromRow(user);
    if (quantity == null ||
        quantity < 1 ||
        location == null ||
        !const ['veg', 'nonVeg', 'both'].contains(mealType) ||
        !const [
          'any',
          'cookedMeal',
          'rawGroceries',
          'packedFood',
          'bakeryItems',
          'beverages',
          'fruits',
          'vegetables',
          'other',
        ].contains(foodType)) {
      throw const ApiFailure(
        400,
        'Quantity, food type, meal type, and NGO location are required.',
      );
    }
    if (!expiry.isAfter(now) ||
        expiry.isAfter(now.add(const Duration(hours: 24)))) {
      throw const ApiFailure(
        400,
        'Emergency requests can stay open for up to 24 hours.',
      );
    }

    final id = _id('emg');
    final timestamp = _now();
    database.execute(
      '''INSERT INTO emergency_requests (
        id, ngo_id, ngo_name, meal_type, food_type, quantity, fulfilled_quantity,
        ngo_address, ngo_latitude, ngo_longitude, radius_km, status,
        expiry_date, created_at, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, 'open', ?, ?, ?)''',
      [
        id,
        user['id'],
        user['organization_name'] ?? user['name'],
        mealType,
        foodType,
        quantity,
        user['address'] ?? '',
        location['latitude'],
        location['longitude'],
        _number(body['radiusKm']) ?? 30,
        expiry.toUtc().toIso8601String(),
        timestamp,
        timestamp,
      ],
    );
    final remainingDonors = database.select(
      "SELECT id FROM users WHERE role = 'donor' AND is_active = 1",
    );
    final requestFoodLabel = foodType == 'any' ? 'food' : foodType;
    for (final donor in remainingDonors) {
      _notify(
        _string(donor['id']),
        '${user['organization_name'] ?? user['name']} needs food donations',
        '$quantity servings of $requestFoodLabel are needed. Open NGO requests to donate.',
        'emergency_request',
        emergencyRequestId: id,
      );
    }
    _matchEmergencyRequest(id);
    final result = database.first(
      'SELECT * FROM emergency_requests WHERE id = ?',
      [id],
    )!;
    return _jsonResponse(201, {'request': _emergencyJson(result)});
  }

  Response _listEmergencies(Request request) {
    final user = _requireUser(request);
    final List<Map<String, Object?>> rows;
    if (user['role'] == 'admin') {
      rows = database.select(
        'SELECT * FROM emergency_requests ORDER BY created_at DESC',
      );
    } else if (user['role'] == 'ngo') {
      rows = database.select(
        'SELECT * FROM emergency_requests WHERE ngo_id = ? ORDER BY created_at DESC',
        [user['id']],
      );
    } else {
      rows = database.select(
        '''SELECT e.* FROM emergency_requests e JOIN users u ON u.id = e.ngo_id
           WHERE e.status = 'open' AND e.expiry_date > ?
             AND u.role = 'ngo' AND u.is_active = 1
             AND u.verification_status = 'approved'
           ORDER BY e.created_at DESC''',
        [_now()],
      );
    }
    return _jsonResponse(200, {'requests': rows.map(_emergencyJson).toList()});
  }

  Response _transferTargets(Request request) {
    final user = _requireRole(request, 'ngo');
    final rows = database.select(
      '''SELECT * FROM users WHERE role = 'ngo' AND verification_status = 'approved'
         AND is_active = 1 AND id != ? ORDER BY organization_name, name''',
      [user['id']],
    );
    return _jsonResponse(200, {'ngos': rows.map(_userJson).toList()});
  }

  Future<Response> _closeEmergency(Request request, String id) async {
    final user = _requireRole(request, 'ngo');
    final current = database.first(
      'SELECT * FROM emergency_requests WHERE id = ?',
      [id],
    );
    if (current == null)
      throw const ApiFailure(404, 'Emergency request not found.');
    if (current['ngo_id'] != user['id']) {
      throw const ApiFailure(
        403,
        'Only the current NGO can close this request.',
      );
    }
    if (!const ['open', 'assigned'].contains(current['status'])) {
      throw const ApiFailure(409, 'This emergency request is already closed.');
    }

    final donationId = current['donation_id'] as String?;
    Map<String, Object?>? releasedDonation;
    database.transaction(() {
      if (donationId != null) {
        final donation = database.first(
          'SELECT * FROM donations WHERE id = ?',
          [donationId],
        );
        if (donation != null &&
            const ['pending', 'accepted'].contains(donation['status'])) {
          releasedDonation = donation;
          final previousNgoId = _nullableString(donation['ngo_id']);
          if (previousNgoId != null) {
            _recordNgoRejection(
              donationId,
              previousNgoId,
              'Emergency request closed by the NGO',
              _now(),
            );
          }
          database.execute(
            'DELETE FROM delivery_challenges WHERE donation_id = ?',
            [donationId],
          );
          database.execute('DELETE FROM sms_outbox WHERE donation_id = ?', [
            donationId,
          ]);
          database.execute(
            '''UPDATE donations SET ngo_id = NULL, ngo_name = NULL,
               delivery_address = NULL, delivery_latitude = NULL,
               delivery_longitude = NULL, emergency_request_id = NULL,
               status = 'pending', updated_at = ? WHERE id = ?''',
            [_now(), donationId],
          );
        }
      }
      database.execute(
        '''UPDATE emergency_requests SET status = 'closed', donation_id = NULL,
           donor_id = NULL, donor_name = NULL, updated_at = ? WHERE id = ?''',
        [_now(), id],
      );
    });

    if (releasedDonation != null) {
      _notify(
        _string(releasedDonation!['donor_id']),
        'Emergency request closed',
        _string(releasedDonation!['selection_mode']) == 'system'
            ? 'The request closed. The system is looking for another suitable NGO.'
            : 'The request closed. Your donation is pending so you can choose another NGO.',
        'donation_rejected',
        donationId: donationId,
      );
      _matchDonation(donationId!);
    }
    return _jsonResponse(200, {'ok': true});
  }

  Future<Response> _transferEmergency(Request request, String id) async {
    final user = _requireRole(request, 'ngo');
    final body = await _body(request);
    final targetId = _string(body['targetNgoId']);
    final target = database.first(
      '''SELECT * FROM users WHERE id = ? AND role = 'ngo'
         AND verification_status = 'approved' AND is_active = 1''',
      [targetId],
    );
    if (target == null)
      throw const ApiFailure(
        404,
        'The destination NGO is not approved or does not exist.',
      );
    final current = database.first(
      'SELECT * FROM emergency_requests WHERE id = ?',
      [id],
    );
    if (current == null)
      throw const ApiFailure(404, 'Emergency request not found.');
    if (current['ngo_id'] != user['id']) {
      throw const ApiFailure(
        403,
        'Only the current NGO can transfer this request.',
      );
    }
    if (targetId == user['id']) {
      throw const ApiFailure(400, 'Choose another NGO for the transfer.');
    }
    if (!const ['open', 'assigned'].contains(current['status'])) {
      throw const ApiFailure(
        409,
        'Only an open or matched request can be transferred.',
      );
    }
    final targetLocation = _locationFromRow(target);
    if (targetLocation == null)
      throw const ApiFailure(
        400,
        'The destination NGO needs a saved location.',
      );

    final donationId = current['donation_id'] as String?;
    if (donationId != null && _hasNgoRejection(donationId, targetId)) {
      throw const ApiFailure(409, 'This NGO already declined this donation.');
    }
    database.transaction(() {
      if (donationId != null) {
        database.execute(
          'DELETE FROM delivery_challenges WHERE donation_id = ?',
          [donationId],
        );
        database.execute('DELETE FROM sms_outbox WHERE donation_id = ?', [
          donationId,
        ]);
      }
      database.execute(
        '''UPDATE emergency_requests SET ngo_id = ?, ngo_name = ?,
           ngo_address = ?, ngo_latitude = ?, ngo_longitude = ?, updated_at = ?
           WHERE id = ?''',
        [
          target['id'],
          target['organization_name'] ?? target['name'],
          target['address'] ?? '',
          targetLocation['latitude'],
          targetLocation['longitude'],
          _now(),
          id,
        ],
      );
      if (donationId != null) {
        database.execute(
          '''UPDATE donations SET ngo_id = ?, ngo_name = ?, status = 'pending',
             delivery_address = ?, delivery_latitude = ?, delivery_longitude = ?, updated_at = ?
             WHERE id = ? AND status IN ('pending', 'accepted') ''',
          [
            target['id'],
            target['organization_name'] ?? target['name'],
            target['address'] ?? '',
            targetLocation['latitude'],
            targetLocation['longitude'],
            _now(),
            donationId,
          ],
        );
      }
    });
    if (donationId == null) {
      _matchEmergencyRequest(id);
    } else {
      final transferredDonation = database.first(
        'SELECT * FROM donations WHERE id = ?',
        [donationId],
      );
      if (transferredDonation != null &&
          transferredDonation['status'] == 'pending') {
        _notify(
          _string(transferredDonation['donor_id']),
          'Your emergency donation offer was transferred',
          'The request moved to ' +
              _string(target['organization_name'] ?? target['name']) +
              '. It is waiting for that NGO to approve it.',
          'donation_offer',
          donationId: donationId,
        );
      }
    }
    _notify(
      _string(target['id']),
      'Emergency request transferred',
      donationId == null
          ? 'A nearby NGO transferred an emergency request to your association.'
          : 'Review the donor offer attached to this transferred emergency and approve or decline it.',
      'emergency_transfer',
      donationId: donationId,
    );
    return _jsonResponse(200, {'ok': true});
  }

  Response _adminStats(Request request) {
    _requireRole(request, 'admin');
    final counts = database.first('''SELECT
      COUNT(*) AS total_users,
      SUM(CASE WHEN role = 'donor' AND is_active = 1 THEN 1 ELSE 0 END) AS donors,
      SUM(CASE WHEN role = 'ngo' AND is_active = 1 THEN 1 ELSE 0 END) AS ngos,
      SUM(CASE WHEN role = 'admin' AND is_active = 1 THEN 1 ELSE 0 END) AS admins,
      SUM(CASE WHEN role = 'ngo' AND verification_status = 'pending' AND is_active = 1 THEN 1 ELSE 0 END) AS pending_verifications
      FROM users''')!;
    final donationCounts = database.first('''SELECT COUNT(*) AS total_donations,
      SUM(CASE WHEN status NOT IN ('delivered', 'expired', 'rejected') THEN 1 ELSE 0 END) AS active_donations,
      SUM(CASE WHEN status = 'delivered' THEN 1 ELSE 0 END) AS completed_donations
      FROM donations''')!;
    return _jsonResponse(200, {
      'totalUsers': counts['total_users'] ?? 0,
      'donors': counts['donors'] ?? 0,
      'ngos': counts['ngos'] ?? 0,
      'admins': counts['admins'] ?? 0,
      'pendingVerifications': counts['pending_verifications'] ?? 0,
      'totalDonations': donationCounts['total_donations'] ?? 0,
      'activeDonations': donationCounts['active_donations'] ?? 0,
      'completedDonations': donationCounts['completed_donations'] ?? 0,
    });
  }

  Response _adminUsers(Request request) {
    _requireRole(request, 'admin');
    final view = request.url.queryParameters['view'];
    final rows = view == 'pending'
        ? database.select('''SELECT * FROM users WHERE role = 'ngo'
             AND verification_status = 'pending' AND is_active = 1 ORDER BY created_at DESC''')
        : database.select(
            'SELECT * FROM users WHERE is_active = 1 ORDER BY created_at DESC',
          );
    return _jsonResponse(200, {'users': rows.map(_userJson).toList()});
  }

  Future<Response> _createAdminUser(Request request) async {
    final admin = _requireRole(request, 'admin');
    final body = await _body(request);
    final name = _string(body['name']);
    final email = _string(body['email']).toLowerCase();
    final password = _string(body['password']);
    if (name.isEmpty || email.isEmpty || password.length < 8) {
      throw const ApiFailure(
        400,
        'Name, email, and a password of at least 8 characters are required.',
      );
    }
    if (database.first('SELECT id FROM users WHERE email = ?', [email]) !=
        null) {
      throw const ApiFailure(409, 'An account with this email already exists.');
    }
    final id = _id('usr');
    final now = _now();
    database.execute(
      '''INSERT INTO users (id, name, email, password_hash, role, phone,
         is_verified, verification_status, created_by, created_at, updated_at)
         VALUES (?, ?, ?, ?, 'admin', ?, 1, 'approved', ?, ?, ?)''',
      [
        id,
        name,
        email,
        PasswordSecurity.hash(password),
        _string(body['phone']),
        admin['id'],
        now,
        now,
      ],
    );
    return _jsonResponse(201, {
      'user': _userJson(
        database.first('SELECT * FROM users WHERE id = ?', [id])!,
      ),
    });
  }

  Future<Response> _approveNgo(Request request, String id) async {
    _requireRole(request, 'admin');
    final result = database.first(
      'SELECT * FROM users WHERE id = ? AND role = \'ngo\'',
      [id],
    );
    if (result == null) throw const ApiFailure(404, 'NGO account not found.');
    database.execute(
      '''UPDATE users SET verification_status = 'approved', is_verified = 1,
         rejection_reason = NULL, updated_at = ? WHERE id = ?''',
      [_now(), id],
    );
    _notify(
      id,
      'NGO account approved',
      'Your association can now receive automatic donation matches.',
      'verification',
    );
    return _jsonResponse(200, {'ok': true});
  }

  Future<Response> _rejectNgo(Request request, String id) async {
    _requireRole(request, 'admin');
    final body = await _body(request);
    final result = database.first(
      'SELECT * FROM users WHERE id = ? AND role = \'ngo\'',
      [id],
    );
    if (result == null) throw const ApiFailure(404, 'NGO account not found.');
    database.execute(
      '''UPDATE users SET verification_status = 'rejected', is_verified = 0,
         rejection_reason = ?, updated_at = ? WHERE id = ?''',
      [_string(body['reason']), _now(), id],
    );
    _notify(
      id,
      'NGO account needs review',
      _string(body['reason']),
      'verification',
    );
    return _jsonResponse(200, {'ok': true});
  }

  Response _deactivateUser(Request request, String id) {
    final admin = _requireRole(request, 'admin');
    if (id == admin['id'])
      throw const ApiFailure(400, 'You cannot deactivate your own account.');
    database.execute(
      'UPDATE users SET is_active = 0, updated_at = ? WHERE id = ?',
      [_now(), id],
    );
    database.execute('DELETE FROM sessions WHERE user_id = ?', [id]);
    return _jsonResponse(200, {'ok': true});
  }

  Future<Response> _resetData(Request request) async {
    final admin = _requireRole(request, 'admin');
    database.transaction(() {
      for (final table in [
        'pending_registrations',
        'delivery_challenges',
        'sms_outbox',
        'notifications',
        'emergency_requests',
        'donations',
        'sessions',
      ]) {
        database.execute('DELETE FROM $table');
      }
      database.execute('DELETE FROM users WHERE id != ?', [admin['id']]);
    });
    return _jsonResponse(200, {'ok': true});
  }

  Future<Response> _requestDeliveryCode(Request request, String id) async {
    final donor = _requireRole(request, 'donor');
    final body = await _body(request);
    final forceNew = body['forceNew'] == true;
    final donation = database.first(
      '''SELECT d.*, u.phone AS ngo_phone FROM donations d
         JOIN users u ON u.id = d.ngo_id WHERE d.id = ?''',
      [id],
    );
    if (donation == null || donation['donor_id'] != donor['id']) {
      throw const ApiFailure(
        404,
        'The matched donation was not found for this donor.',
      );
    }
    if (donation['status'] != 'accepted') {
      throw const ApiFailure(
        409,
        'This donation does not have an active NGO match.',
      );
    }
    if (_date(donation['expiry_date'])!.isBefore(DateTime.now().toUtc())) {
      throw const ApiFailure(410, 'This donation has expired.');
    }

    final now = DateTime.now().toUtc();
    final existing = database.first(
      'SELECT * FROM delivery_challenges WHERE donation_id = ?',
      [id],
    );
    if (existing != null && !forceNew) {
      final expiresAt = _date(existing['expires_at']);
      final attemptsRemaining = _integer(existing['attempts_remaining']) ?? 0;
      if (expiresAt != null &&
          expiresAt.isAfter(now) &&
          attemptsRemaining > 0) {
        return _jsonResponse(200, {
          'ok': true,
          'reused': true,
          'expiresInSeconds': expiresAt.difference(now).inSeconds,
          'message':
              'An active code already exists. Use the current code in the NGO virtual inbox.',
        });
      }
    }
    var windowStart = now;
    var sendsInWindow = 1;
    if (existing != null) {
      final oldWindow = _date(existing['window_started_at'])!;
      final sentAt = _date(existing['sent_at'])!;
      if (now.difference(sentAt) < const Duration(seconds: 60)) {
        throw const ApiFailure(
          429,
          'Wait one minute before requesting another code.',
        );
      }
      if (now.difference(oldWindow) < const Duration(minutes: 15)) {
        if ((_integer(existing['sends_in_window']) ?? 0) >= 3) {
          throw const ApiFailure(
            429,
            'Only three codes can be requested in 15 minutes.',
          );
        }
        windowStart = oldWindow;
        sendsInWindow = (_integer(existing['sends_in_window']) ?? 0) + 1;
      }
    }

    final code = PasswordSecurity.newDeliveryCode();
    final expires = now.add(const Duration(minutes: 5));
    final message =
        'Food Aid demo: delivery confirmation code $code. It expires in 5 minutes.';
    database.transaction(() {
      database.execute('DELETE FROM sms_outbox WHERE donation_id = ?', [id]);
      database.execute(
        '''INSERT INTO delivery_challenges (
          donation_id, donor_id, ngo_id, code_hash, expires_at,
          attempts_remaining, sent_at, window_started_at, sends_in_window
        ) VALUES (?, ?, ?, ?, ?, 5, ?, ?, ?)
        ON CONFLICT(donation_id) DO UPDATE SET
          donor_id = excluded.donor_id, ngo_id = excluded.ngo_id,
          code_hash = excluded.code_hash, expires_at = excluded.expires_at,
          attempts_remaining = 5, sent_at = excluded.sent_at,
          window_started_at = excluded.window_started_at,
          sends_in_window = excluded.sends_in_window''',
        [
          id,
          donor['id'],
          donation['ngo_id'],
          PasswordSecurity.hashDeliveryCode(id, code),
          expires.toIso8601String(),
          now.toIso8601String(),
          windowStart.toIso8601String(),
          sendsInWindow,
        ],
      );
      database.execute(
        '''INSERT INTO sms_outbox (
          id, recipient_user_id, recipient_phone, donation_id, body,
          expires_at, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?)''',
        [
          _id('sms'),
          donation['ngo_id'],
          donation['ngo_phone'] ?? '',
          id,
          message,
          expires.toIso8601String(),
          now.toIso8601String(),
        ],
      );
    });
    return _jsonResponse(200, {
      'ok': true,
      'expiresInSeconds': 300,
      'message':
          'A simulated SMS is waiting in the matched NGO account’s inbox.',
    });
  }

  Future<Response> _verifyDeliveryCode(Request request, String id) async {
    final donor = _requireRole(request, 'donor');
    final body = await _body(request);
    final code = _string(body['code']);
    final challenge = database.first(
      '''SELECT c.*, d.status AS donation_status, d.donor_id AS donation_donor_id,
         d.ngo_id AS donation_ngo_id, d.quantity, d.emergency_request_id
         FROM delivery_challenges c JOIN donations d ON d.id = c.donation_id
         WHERE c.donation_id = ?''',
      [id],
    );
    if (challenge == null || challenge['donation_donor_id'] != donor['id']) {
      throw const ApiFailure(404, 'No active delivery code was found.');
    }
    if (_date(challenge['expires_at'])!.isBefore(DateTime.now().toUtc())) {
      throw const ApiFailure(410, 'The code expired. Request a new one.');
    }
    if (challenge['donation_status'] != 'accepted' ||
        challenge['ngo_id'] != challenge['donation_ngo_id']) {
      throw const ApiFailure(
        409,
        'The donation match has changed. Request a new code.',
      );
    }
    final attempts = _integer(challenge['attempts_remaining']) ?? 0;
    if (attempts <= 0) {
      throw const ApiFailure(
        429,
        'The code was locked after five incorrect attempts.',
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code) ||
        !PasswordSecurity.constantTimeStringEquals(
          _string(challenge['code_hash']),
          PasswordSecurity.hashDeliveryCode(id, code),
        )) {
      final remaining = attempts - 1;
      database.execute(
        'UPDATE delivery_challenges SET attempts_remaining = ? WHERE donation_id = ?',
        [remaining, id],
      );
      return _jsonResponse(200, {
        'verified': false,
        'attemptsRemaining': remaining,
        'message': remaining == 0 ? 'Code locked.' : 'Code is incorrect.',
      });
    }

    final now = _now();
    final emergencyId = challenge['emergency_request_id'] as String?;
    var requestNeedsAnotherMatch = false;
    database.transaction(() {
      final current = database.first('SELECT * FROM donations WHERE id = ?', [
        id,
      ]);
      final currentChallenge = database.first(
        'SELECT * FROM delivery_challenges WHERE donation_id = ?',
        [id],
      );
      if (current == null ||
          currentChallenge == null ||
          current['status'] != 'accepted' ||
          current['donor_id'] != donor['id']) {
        throw const ApiFailure(
          409,
          'The donation changed before confirmation.',
        );
      }
      if (_date(
            currentChallenge['expires_at'],
          )!.isBefore(DateTime.now().toUtc()) ||
          !PasswordSecurity.constantTimeStringEquals(
            _string(currentChallenge['code_hash']),
            PasswordSecurity.hashDeliveryCode(id, code),
          )) {
        throw const ApiFailure(410, 'The code expired or is no longer valid.');
      }
      database.execute(
        '''UPDATE donations SET status = 'delivered', delivered_at = ?, updated_at = ?
           WHERE id = ?''',
        [now, now, id],
      );
      database.execute(
        'DELETE FROM delivery_challenges WHERE donation_id = ?',
        [id],
      );
      database.execute('DELETE FROM sms_outbox WHERE donation_id = ?', [id]);
      if (emergencyId != null) {
        final emergency = database.first(
          'SELECT * FROM emergency_requests WHERE id = ?',
          [emergencyId],
        );
        if (emergency != null &&
            emergency['status'] == 'assigned' &&
            emergency['donation_id'] == id) {
          final fulfilled =
              (_integer(emergency['fulfilled_quantity']) ?? 0) +
              (_integer(current['quantity']) ?? 0);
          final complete = fulfilled >= (_integer(emergency['quantity']) ?? 0);
          requestNeedsAnotherMatch =
              !complete &&
              _date(emergency['expiry_date'])!.isAfter(DateTime.now().toUtc());
          database.execute(
            '''UPDATE emergency_requests SET fulfilled_quantity = ?,
               status = ?, donation_id = NULL, donor_id = NULL, donor_name = NULL,
               updated_at = ? WHERE id = ?''',
            [
              fulfilled,
              complete
                  ? 'fulfilled'
                  : requestNeedsAnotherMatch
                  ? 'open'
                  : 'expired',
              now,
              emergencyId,
            ],
          );
        }
      }
    });

    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      id,
    ])!;
    _notify(
      _string(donation['ngo_id']),
      'Delivery confirmed',
      '${donation['title']} was delivered and verified with the demo code.',
      'delivery',
    );
    _notify(
      _string(donation['donor_id']),
      'Delivery confirmed',
      'Your food delivery was verified successfully.',
      'delivery',
    );
    if (requestNeedsAnotherMatch && emergencyId != null) {
      _matchEmergencyRequest(emergencyId);
    }
    return _jsonResponse(200, {
      'verified': true,
      'donation': _donationJson(donation),
    });
  }

  Response _listSimulatedSms(Request request) {
    final ngo = _requireRole(request, 'ngo');
    final messages = database.select(
      '''SELECT * FROM sms_outbox WHERE recipient_user_id = ? AND is_read = 0
         AND expires_at > ? ORDER BY created_at DESC''',
      [ngo['id'], _now()],
    );
    return _jsonResponse(200, {
      'messages': messages
          .map(
            (message) => {
              'id': message['id'],
              'recipientPhone': message['recipient_phone'],
              'donationId': message['donation_id'],
              'body': message['body'],
              'expiresAt': message['expires_at'],
              'createdAt': message['created_at'],
            },
          )
          .toList(),
    });
  }

  Response _markSimulatedSmsRead(Request request, String id) {
    final ngo = _requireRole(request, 'ngo');
    database.execute(
      'UPDATE sms_outbox SET is_read = 1 WHERE id = ? AND recipient_user_id = ?',
      [id, ngo['id']],
    );
    return _jsonResponse(200, {'ok': true});
  }

  Response _listNotifications(Request request) {
    final user = _requireUser(request);
    final rows = database.select(
      'SELECT * FROM notifications WHERE user_id = ? ORDER BY created_at DESC LIMIT 50',
      [user['id']],
    );
    return _jsonResponse(200, {
      'notifications': rows.map(_notificationJson).toList(),
    });
  }

  Response _markNotificationRead(Request request, String id) {
    final user = _requireUser(request);
    database.execute(
      'UPDATE notifications SET is_read = 1 WHERE id = ? AND user_id = ?',
      [id, user['id']],
    );
    return _jsonResponse(200, {'ok': true});
  }

  Map<String, Object?> _requireUser(Request request) {
    final token = _bearerToken(request);
    if (token.isEmpty) throw const ApiFailure(401, 'Sign in to continue.');
    final now = _now();
    final row = database.first(
      '''SELECT u.* FROM sessions s JOIN users u ON u.id = s.user_id
         WHERE s.token_hash = ? AND s.expires_at > ? AND u.is_active = 1''',
      [PasswordSecurity.hashSessionToken(token), now],
    );
    if (row == null)
      throw const ApiFailure(401, 'Your session has expired. Sign in again.');
    return row;
  }

  Map<String, Object?> _requireRole(Request request, String role) {
    final user = _requireUser(request);
    if (user['role'] != role)
      throw const ApiFailure(
        403,
        'This action is not available for your account role.',
      );
    return user;
  }

  String _bearerToken(Request request) {
    final value = request.headers['authorization'] ?? '';
    if (!value.startsWith('Bearer ')) return '';
    return value.substring(7).trim();
  }

  Future<Map<String, dynamic>> _body(Request request) async {
    final raw = await request.readAsString();
    if (raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object.');
    }
    return decoded;
  }

  Response _jsonResponse(int status, Object value) => Response(
    status,
    body: jsonEncode(value),
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  bool _hasNgoRejection(String donationId, String ngoId) =>
      database.first(
        'SELECT 1 AS rejected FROM donation_ngo_rejections WHERE donation_id = ? AND ngo_id = ?',
        [donationId, ngoId],
      ) !=
      null;

  void _recordNgoRejection(
    String donationId,
    String ngoId,
    String reason,
    String rejectedAt,
  ) {
    database.execute(
      '''INSERT OR IGNORE INTO donation_ngo_rejections (
        donation_id, ngo_id, reason, rejected_at
      ) VALUES (?, ?, ?, ?)''',
      [donationId, ngoId, reason, rejectedAt],
    );
  }

  void _notify(
    String userId,
    String title,
    String body,
    String type, {
    String? donationId,
    String? emergencyRequestId,
  }) {
    if (userId.isEmpty) return;
    database.execute(
      '''INSERT INTO notifications (
        id, user_id, title, body, type, donation_id, emergency_request_id, created_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)''',
      [
        _id('ntf'),
        userId,
        title,
        body,
        type,
        donationId,
        emergencyRequestId,
        _now(),
      ],
    );
  }

  bool _matchDonation(String donationId) {
    final donation = database.first('SELECT * FROM donations WHERE id = ?', [
      donationId,
    ]);
    if (donation == null ||
        donation['status'] != 'pending' ||
        donation['ngo_id'] != null ||
        donation['selection_mode'] != 'system')
      return false;
    final origin = _locationFromDonation(donation);
    if (origin == null) return false;
    final rejectedNgoIds = database
        .select(
          'SELECT ngo_id FROM donation_ngo_rejections WHERE donation_id = ?',
          [donationId],
        )
        .map((row) => _string(row['ngo_id']))
        .toSet();
    final now = _now();
    final emergencies = database.select(
      '''SELECT e.*, u.is_active AS ngo_active,
         u.verification_status AS ngo_verification_status,
         u.organization_name AS ngo_organization_name, u.name AS ngo_name
         FROM emergency_requests e JOIN users u ON u.id = e.ngo_id
         WHERE e.status = 'open' AND e.expiry_date > ?
         AND u.role = 'ngo' AND u.verification_status = 'approved' AND u.is_active = 1''',
      [now],
    );
    final candidates =
        <({Map<String, Object?> request, double distance, int gap})>[];
    for (final emergency in emergencies) {
      if (rejectedNgoIds.contains(_string(emergency['ngo_id']))) continue;
      if (!_mealTypesMatch(
        _string(donation['meal_type']),
        _string(emergency['meal_type']),
      )) {
        continue;
      }
      final requestedFoodType = _string(emergency['food_type'] ?? 'any');
      if (requestedFoodType != 'any' &&
          requestedFoodType != donation['food_type']) {
        continue;
      }
      final remaining =
          (_integer(emergency['quantity']) ?? 0) -
          (_integer(emergency['fulfilled_quantity']) ?? 0);
      final quantity = _integer(donation['quantity']) ?? 0;
      if (quantity > remaining) continue;
      final target = _locationFromEmergency(emergency);
      if (target == null) continue;
      final distance = _distanceKm(origin, target);
      if (distance > (_number(emergency['radius_km']) ?? 30)) continue;
      candidates.add((
        request: emergency,
        distance: distance,
        gap: remaining - quantity,
      ));
    }
    candidates.sort((a, b) {
      final distanceOrder = a.distance.compareTo(b.distance);
      return distanceOrder == 0 ? a.gap.compareTo(b.gap) : distanceOrder;
    });

    for (final candidate in candidates) {
      final request = candidate.request;
      if (_assignDonation(
        donationId,
        _string(request['ngo_id']),
        _string(request['ngo_organization_name'] ?? request['ngo_name']),
        _string(request['ngo_address']),
        _locationFromEmergency(request),
        emergencyId: _string(request['id']),
      )) {
        return true;
      }
    }

    final ngos = database.select(
      '''SELECT * FROM users WHERE role = 'ngo' AND verification_status = 'approved'
         AND is_active = 1 AND latitude IS NOT NULL AND longitude IS NOT NULL''',
    );
    final nearby = <({Map<String, Object?> ngo, double distance})>[];
    for (final ngo in ngos) {
      if (rejectedNgoIds.contains(_string(ngo['id']))) continue;
      final target = _locationFromRow(ngo);
      if (target == null) continue;
      final distance = _distanceKm(origin, target);
      if (distance <= 50) nearby.add((ngo: ngo, distance: distance));
    }
    nearby.sort((a, b) => a.distance.compareTo(b.distance));
    for (final candidate in nearby) {
      final ngo = candidate.ngo;
      if (_assignDonation(
        donationId,
        _string(ngo['id']),
        _string(ngo['organization_name'] ?? ngo['name']),
        _string(ngo['address']),
        _locationFromRow(ngo),
      )) {
        return true;
      }
    }
    return false;
  }

  void _matchEmergencyRequest(String emergencyId) {
    final emergency = database.first(
      '''SELECT e.*, u.is_active AS ngo_active,
         u.verification_status AS ngo_verification_status,
         u.organization_name AS ngo_organization_name
         FROM emergency_requests e JOIN users u ON u.id = e.ngo_id WHERE e.id = ?''',
      [emergencyId],
    );
    if (emergency == null ||
        emergency['status'] != 'open' ||
        emergency['ngo_active'] != 1 ||
        emergency['ngo_verification_status'] != 'approved' ||
        _date(emergency['expiry_date'])!.isBefore(DateTime.now().toUtc()))
      return;
    final target = _locationFromEmergency(emergency);
    if (target == null) return;
    final remaining =
        (_integer(emergency['quantity']) ?? 0) -
        (_integer(emergency['fulfilled_quantity']) ?? 0);
    final donations = database.select(
      '''SELECT * FROM donations WHERE status = 'pending' AND selection_mode = 'system'
         AND ngo_id IS NULL AND emergency_request_id IS NULL AND expiry_date > ?
         ORDER BY created_at ASC''',
      [_now()],
    );
    final candidates =
        <({Map<String, Object?> donation, double distance, int gap})>[];
    for (final donation in donations) {
      if (!_mealTypesMatch(
        _string(donation['meal_type']),
        _string(emergency['meal_type']),
      ))
        continue;
      final requestedFoodType = _string(emergency['food_type'] ?? 'any');
      if (requestedFoodType != 'any' &&
          requestedFoodType != donation['food_type'])
        continue;
      final quantity = _integer(donation['quantity']) ?? 0;
      if (quantity > remaining) continue;
      final origin = _locationFromDonation(donation);
      if (origin == null) continue;
      final distance = _distanceKm(origin, target);
      if (distance > (_number(emergency['radius_km']) ?? 30)) continue;
      candidates.add((
        donation: donation,
        distance: distance,
        gap: remaining - quantity,
      ));
    }
    candidates.sort((a, b) {
      final distanceOrder = a.distance.compareTo(b.distance);
      return distanceOrder == 0 ? a.gap.compareTo(b.gap) : distanceOrder;
    });
    for (final candidate in candidates) {
      if (_hasNgoRejection(
        _string(candidate.donation['id']),
        _string(emergency['ngo_id']),
      )) {
        continue;
      }
      if (_assignDonation(
        _string(candidate.donation['id']),
        _string(emergency['ngo_id']),
        _string(emergency['ngo_organization_name'] ?? emergency['ngo_name']),
        _string(emergency['ngo_address']),
        target,
        emergencyId: emergencyId,
        allowAccepted: true,
      ))
        return;
    }
  }

  bool _assignDonation(
    String donationId,
    String ngoId,
    String ngoName,
    String deliveryAddress,
    Map<String, double>? deliveryLocation, {
    String? emergencyId,
    bool allowAccepted = false,
  }) {
    var assigned = false;
    database.transaction(() {
      final donation = database.first('SELECT * FROM donations WHERE id = ?', [
        donationId,
      ]);
      final ngo = database.first(
        '''SELECT * FROM users WHERE id = ? AND role = 'ngo'
           AND verification_status = 'approved' AND is_active = 1''',
        [ngoId],
      );
      if (donation == null ||
          ngo == null ||
          !(donation['status'] == 'pending' ||
              (allowAccepted &&
                  donation['status'] == 'accepted' &&
                  donation['emergency_request_id'] == null)) ||
          donation['selection_mode'] != 'system' ||
          _hasNgoRejection(donationId, ngoId) ||
          _date(donation['expiry_date'])!.isBefore(DateTime.now().toUtc()))
        return;
      Map<String, Object?>? emergency;
      if (emergencyId != null) {
        emergency = database.first(
          'SELECT * FROM emergency_requests WHERE id = ?',
          [emergencyId],
        );
        final requestedFoodType = _string(emergency?['food_type'] ?? 'any');
        final donationOrigin = _locationFromDonation(donation);
        final emergencyTarget = emergency == null
            ? null
            : _locationFromEmergency(emergency);
        if (emergency == null ||
            emergency['ngo_id'] != ngoId ||
            emergency['status'] != 'open' ||
            !_date(emergency['expiry_date'])!.isAfter(DateTime.now().toUtc()) ||
            (_integer(donation['quantity']) ?? 0) >
                ((_integer(emergency['quantity']) ?? 0) -
                    (_integer(emergency['fulfilled_quantity']) ?? 0)) ||
            (requestedFoodType != 'any' &&
                requestedFoodType != donation['food_type']) ||
            !_mealTypesMatch(
              _string(donation['meal_type']),
              _string(emergency['meal_type']),
            ) ||
            donationOrigin == null ||
            emergencyTarget == null ||
            _distanceKm(donationOrigin, emergencyTarget) >
                (_number(emergency['radius_km']) ?? 30))
          return;
      }
      if (donation['ngo_id'] != ngoId || donation['status'] == 'accepted') {
        database.execute(
          'DELETE FROM delivery_challenges WHERE donation_id = ?',
          [donationId],
        );
        database.execute('DELETE FROM sms_outbox WHERE donation_id = ?', [
          donationId,
        ]);
      }
      final now = _now();
      database.execute(
        '''UPDATE donations SET ngo_id = ?, ngo_name = ?, status = 'pending',
           delivery_address = ?, delivery_latitude = ?, delivery_longitude = ?,
           emergency_request_id = ?, updated_at = ? WHERE id = ?''',
        [
          ngoId,
          ngoName,
          deliveryAddress,
          deliveryLocation?['latitude'],
          deliveryLocation?['longitude'],
          emergencyId,
          now,
          donationId,
        ],
      );
      if (emergencyId != null) {
        database.execute(
          '''UPDATE emergency_requests SET status = 'assigned', donation_id = ?,
             donor_id = ?, donor_name = ?, updated_at = ? WHERE id = ?''',
          [
            donationId,
            donation['donor_id'],
            donation['donor_name'],
            now,
            emergencyId,
          ],
        );
      }
      assigned = true;
    });
    if (assigned) {
      _notify(
        _string(
          database.first('SELECT donor_id FROM donations WHERE id = ?', [
            donationId,
          ])?['donor_id'],
        ),
        'An NGO was selected for your donation',
        'Your offer is with $ngoName and is waiting for the NGO to approve it.',
        'donation_offer',
        donationId: donationId,
      );
      _notify(
        ngoId,
        'A donor offered food to your association',
        'Review this offer and approve it before arranging delivery.',
        'donation_offer',
        donationId: donationId,
      );
    }
    return assigned;
  }

  void expireRecords() {
    final now = _now();
    final expiringDonations = database.select(
      '''SELECT * FROM donations WHERE status IN ('pending', 'accepted')
         AND expiry_date <= ?''',
      [now],
    );
    final rematchRequests = <String>{};
    for (final donation in expiringDonations) {
      final donationId = _string(donation['id']);
      final emergencyId = donation['emergency_request_id'] as String?;
      database.transaction(() {
        database.execute(
          "UPDATE donations SET status = 'expired', updated_at = ? WHERE id = ? AND status IN ('pending', 'accepted')",
          [now, donationId],
        );
        if (emergencyId == null) return;
        final emergency = database.first(
          'SELECT * FROM emergency_requests WHERE id = ?',
          [emergencyId],
        );
        if (emergency == null ||
            emergency['status'] != 'assigned' ||
            emergency['donation_id'] != donationId)
          return;
        final stillValid = _date(
          emergency['expiry_date'],
        )!.isAfter(DateTime.now().toUtc());
        database.execute(
          '''UPDATE emergency_requests SET status = ?, donation_id = NULL,
             donor_id = NULL, donor_name = NULL, updated_at = ? WHERE id = ?''',
          [stillValid ? 'open' : 'expired', now, emergencyId],
        );
        if (stillValid) rematchRequests.add(emergencyId);
      });
      _notify(
        _string(donation['donor_id']),
        'Donation expired',
        'This food donation passed its expiry time and was closed.',
        'expired',
        donationId: donationId,
      );
    }

    final openEmergencies = database.select(
      "SELECT id, ngo_id FROM emergency_requests WHERE status = 'open' AND expiry_date <= ?",
      [now],
    );
    for (final emergency in openEmergencies) {
      database.execute(
        "UPDATE emergency_requests SET status = 'expired', updated_at = ? WHERE id = ? AND status = 'open'",
        [now, emergency['id']],
      );
      _notify(
        _string(emergency['ngo_id']),
        'Emergency request expired',
        'No matching donation arrived before this request expired.',
        'expired',
      );
    }
    final challengeRetention = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 24))
        .toIso8601String();
    database.execute(
      'DELETE FROM delivery_challenges WHERE window_started_at <= ?',
      [challengeRetention],
    );
    database.execute('DELETE FROM sms_outbox WHERE expires_at <= ?', [now]);
    database.execute('DELETE FROM sessions WHERE expires_at <= ?', [now]);
    for (final id in rematchRequests) {
      _matchEmergencyRequest(id);
    }
  }

  Map<String, Object?> _userJson(Map<String, Object?> row) => {
    'uid': row['id'],
    'id': row['id'],
    'name': row['name'],
    'email': row['email'],
    'role': row['role'],
    'phone': row['phone'] ?? '',
    'avatarUrl': row['avatar_url'],
    'donorType': row['donor_type'],
    'organizationName': row['organization_name'],
    'organizationDescription': row['organization_description'],
    'address': row['address'],
    'location': _locationFromRow(row),
    'isVerified': row['is_verified'] == 1,
    'verificationStatus': row['verification_status'],
    'createdBy': row['created_by'],
    'rejectionReason': row['rejection_reason'],
    'createdAt': row['created_at'],
  };

  Map<String, Object?> _donationJson(Map<String, Object?> row) => {
    'id': row['id'],
    'donorId': row['donor_id'],
    'donorName': row['donor_name'],
    'donorType': row['donor_type'],
    'ngoId': row['ngo_id'],
    'ngoName': row['ngo_name'],
    'selectionMode': row['selection_mode'] ?? 'donor',
    'rejectedNgoIds': database
        .select(
          'SELECT ngo_id FROM donation_ngo_rejections WHERE donation_id = ? ORDER BY rejected_at',
          [row['id']],
        )
        .map((rejection) => rejection['ngo_id'])
        .toList(),
    'title': row['title'],
    'description': row['description'] ?? '',
    'foodType': row['food_type'],
    'mealType': row['meal_type'],
    'quantity': row['quantity'],
    'unit': row['unit'],
    'status': row['status'],
    'pickupAddress': row['pickup_address'],
    'pickupLocation': _nullableLocation(
      row['pickup_latitude'],
      row['pickup_longitude'],
    ),
    'deliveryAddress': row['delivery_address'],
    'deliveryLocation': _nullableLocation(
      row['delivery_latitude'],
      row['delivery_longitude'],
    ),
    'deliveryAt': row['delivery_at'],
    'expiryDate': row['expiry_date'],
    'createdAt': row['created_at'],
    'updatedAt': row['updated_at'],
    'emergencyRequestId': row['emergency_request_id'],
    'rejectionReason': row['rejection_reason'],
  };

  Map<String, Object?> _emergencyJson(Map<String, Object?> row) => {
    'id': row['id'],
    'ngoId': row['ngo_id'],
    'ngoName': row['ngo_name'],
    'mealType': row['meal_type'],
    'foodType': row['food_type'] ?? 'any',
    'quantity': row['quantity'],
    'fulfilledQuantity': row['fulfilled_quantity'] ?? 0,
    'ngoLocation': _nullableLocation(row['ngo_latitude'], row['ngo_longitude']),
    'ngoAddress': row['ngo_address'],
    'radiusKm': row['radius_km'],
    'status': row['status'],
    'expiryDate': row['expiry_date'],
    'createdAt': row['created_at'],
    'updatedAt': row['updated_at'],
    'donorId': row['donor_id'],
    'donorName': row['donor_name'],
    'donationId': row['donation_id'],
  };

  Map<String, Object?> _notificationJson(Map<String, Object?> row) => {
    'id': row['id'],
    'userId': row['user_id'],
    'title': row['title'],
    'body': row['body'],
    'type': row['type'],
    'donationId': row['donation_id'],
    'emergencyRequestId': row['emergency_request_id'],
    'isRead': row['is_read'] == 1,
    'createdAt': row['created_at'],
  };

  Map<String, double>? _location(Object? value) {
    if (value is! Map) return null;
    final latitude = _number(value['latitude']);
    final longitude = _number(value['longitude']);
    if (latitude == null || longitude == null) return null;
    if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180)
      return null;
    return {'latitude': latitude, 'longitude': longitude};
  }

  Map<String, double>? _locationFromRow(Map<String, Object?> row) =>
      _nullableLocation(row['latitude'], row['longitude']);

  Map<String, double>? _locationFromDonation(Map<String, Object?> row) =>
      _nullableLocation(row['pickup_latitude'], row['pickup_longitude']);

  Map<String, double>? _locationFromEmergency(Map<String, Object?> row) =>
      _nullableLocation(row['ngo_latitude'], row['ngo_longitude']);

  Map<String, double>? _nullableLocation(Object? latitude, Object? longitude) {
    final lat = _number(latitude);
    final lon = _number(longitude);
    if (lat == null || lon == null) return null;
    return {'latitude': lat, 'longitude': lon};
  }

  double _distanceKm(Map<String, double> a, Map<String, double> b) {
    const earthRadius = 6371.0;
    double radians(double value) => value * pi / 180;
    final dLat = radians(b['latitude']! - a['latitude']!);
    final dLon = radians(b['longitude']! - a['longitude']!);
    final haversine =
        pow(sin(dLat / 2), 2) +
        cos(radians(a['latitude']!)) *
            cos(radians(b['latitude']!)) *
            pow(sin(dLon / 2), 2);
    return earthRadius * 2 * atan2(sqrt(haversine), sqrt(1 - haversine));
  }

  bool _mealTypesMatch(String donationMeal, String requestedMeal) =>
      donationMeal == 'both' ||
      requestedMeal == 'both' ||
      donationMeal == requestedMeal;

  String _string(Object? value) => value?.toString() ?? '';
  String? _nullableString(Object? value) {
    final text = _string(value).trim();
    return text.isEmpty ? null : text;
  }

  int? _integer(Object? value) =>
      value is int ? value : int.tryParse(_string(value));
  double? _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse(_string(value));
  DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;
  String _now() => DateTime.now().toUtc().toIso8601String();
  String _id(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32).toRadixString(16)}';
}
