import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/donation_model.dart';
import '../models/emergency_request_model.dart';
import '../models/notification_model.dart';
import '../models/user_model.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({http.Client? client}) : _client = client ?? http.Client();

  static const String _baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8765/api',
  );
  static const String _tokenKey = 'food_aid_session_token';

  final http.Client _client;
  String? _token;

  String? get token => _token;

  Future<void> restoreSession() async {
    final preferences = await SharedPreferences.getInstance();
    _token = preferences.getString(_tokenKey);
  }

  Future<void> setToken(String token) async {
    _token = token;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_tokenKey, token);
  }

  Future<void> clearToken() async {
    _token = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_tokenKey);
  }

  Future<bool> checkHealth() async {
    try {
      await _request('GET', '/health', authenticated: false);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> getCurrentUser() async {
    try {
      final response = await _request('GET', '/auth/me');
      return _asMap(response['user']);
    } on ApiException catch (error) {
      if (error.statusCode == 401) await clearToken();
      rethrow;
    }
  }

  Future<Map<String, dynamic>> signIn({
    required String email,
    required String password,
  }) async {
    final response = await _request(
      'POST',
      '/auth/login',
      authenticated: false,
      body: {'email': email, 'password': password},
    );
    await setToken(response['token'].toString());
    return _asMap(response['user']);
  }

  Future<Map<String, dynamic>> requestRegistrationOtp({
    required String name,
    required String email,
    required String password,
    required UserRole role,
    required String phone,
    DonorType? donorType,
    String? organizationName,
    String? organizationDescription,
    String? address,
    Map<String, dynamic>? location,
  }) async => _request(
    'POST',
    '/auth/register',
    authenticated: false,
    body: {
      'name': name,
      'email': email,
      'password': password,
      'role': role.name,
      'phone': phone,
      'donorType': donorType?.name,
      'organizationName': organizationName,
      'organizationDescription': organizationDescription,
      'address': address,
      'location': location,
    },
  );

  Future<Map<String, dynamic>> verifyRegistrationOtp({
    required String email,
    required String code,
  }) async {
    final response = await _request(
      'POST',
      '/auth/register/verify',
      authenticated: false,
      body: {'email': email, 'code': code},
    );
    await setToken(response['token'].toString());
    return _asMap(response['user']);
  }

  Future<Map<String, dynamic>> resendRegistrationOtp({required String email}) =>
      _request(
        'POST',
        '/auth/register/resend',
        authenticated: false,
        body: {'email': email},
      );

  Future<void> signOut() async {
    try {
      await _request('POST', '/auth/logout');
    } finally {
      await clearToken();
    }
  }

  Future<Map<String, dynamic>> updateProfile({
    String? name,
    String? phone,
    String? avatarUrl,
    String? address,
    Map<String, dynamic>? location,
  }) async {
    final response = await _request(
      'PATCH',
      '/auth/profile',
      body: {
        if (name != null) 'name': name,
        if (phone != null) 'phone': phone,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        if (address != null) 'address': address,
        if (location != null) 'location': location,
      },
    );
    return _asMap(response['user']);
  }

  Stream<List<UserModel>> getApprovedNgos() => _watch(() async {
    final response = await _request('GET', '/ngos');
    return _maps(response['ngos']).map(UserModel.fromJson).toList();
  });

  Stream<List<DonationModel>> getDonationsByDonor(String donorId) =>
      _watch(() async {
        final response = await _request('GET', '/donations');
        return _maps(response['donations'])
            .map((data) => DonationModel.fromMap(data, data['id'].toString()))
            .toList();
      });

  Stream<List<DonationModel>> getDonationsByNgo(String ngoId) =>
      _watch(() async {
        final response = await _request('GET', '/donations');
        return _maps(response['donations'])
            .map((data) => DonationModel.fromMap(data, data['id'].toString()))
            .toList();
      });

  Stream<DonationModel> getDonationStream(String donationId) =>
      _watch(() async {
        final response = await _request('GET', '/donations/$donationId');
        final donation = _asMap(response['donation']);
        return DonationModel.fromMap(donation, donationId);
      });

  Future<String> createDonation(DonationModel donation) async {
    final response = await _request(
      'POST',
      '/donations',
      body: donation.toMap(),
    );
    return _asMap(response['donation'])['id'].toString();
  }

  Future<void> approveDonation(String donationId) async {
    await _request('POST', '/donations/$donationId/approve');
  }

  Future<void> reassignDonation(String donationId, String ngoId) async {
    await _request(
      'POST',
      '/donations/$donationId/reassign',
      body: {'ngoId': ngoId},
    );
  }

  Future<void> rejectDonation(String donationId, {String reason = ''}) async {
    await _request(
      'POST',
      '/donations/$donationId/reject',
      body: {'reason': reason},
    );
  }

  Stream<List<EmergencyRequestModel>> getEmergencyRequestsByNgo(String ngoId) =>
      _watch(() async {
        final response = await _request('GET', '/emergencies');
        return _maps(response['requests'])
            .map(
              (data) =>
                  EmergencyRequestModel.fromMap(data, data['id'].toString()),
            )
            .toList();
      });

  Stream<List<EmergencyRequestModel>> getOpenEmergencyRequests() =>
      _watch(() async {
        final response = await _request('GET', '/emergencies');
        return _maps(response['requests'])
            .map(
              (data) =>
                  EmergencyRequestModel.fromMap(data, data['id'].toString()),
            )
            .toList();
      });

  Future<String> createEmergencyRequest(EmergencyRequestModel request) async {
    final response = await _request(
      'POST',
      '/emergencies',
      body: request.toMap(),
    );
    return _asMap(response['request'])['id'].toString();
  }

  Future<List<UserModel>> getTransferTargets(String currentNgoId) async {
    final response = await _request('GET', '/emergencies/transfer-targets');
    return _maps(response['ngos']).map(UserModel.fromJson).toList();
  }

  Future<void> closeEmergencyRequest(String requestId) async {
    await _request('POST', '/emergencies/$requestId/close');
  }

  Future<void> transferEmergencyRequest(
    String requestId,
    String targetNgoId,
  ) async {
    await _request(
      'POST',
      '/emergencies/$requestId/transfer',
      body: {'targetNgoId': targetNgoId},
    );
  }

  Stream<Map<String, int>> getDonorStats(String donorId) =>
      getDonationsByDonor(donorId).map((donations) {
        final delivered = donations
            .where((d) => d.status == DonationStatus.delivered)
            .length;
        final pending = donations
            .where((d) => d.status == DonationStatus.pending)
            .length;
        return {
          'total': donations.length,
          'active': donations
              .where((d) => d.isActive && d.status != DonationStatus.pending)
              .length,
          'completed': delivered,
          'pending': pending,
        };
      });

  Stream<Map<String, int>> getNgoStats(String ngoId) =>
      getDonationsByNgo(ngoId).map((donations) {
        final completed = donations
            .where((d) => d.status == DonationStatus.delivered)
            .length;
        return {
          'total': donations.length,
          'active': donations.where((d) => d.isActive).length,
          'completed': completed,
        };
      });

  Stream<List<UserModel>> getAllUsers() => _watch(() async {
    final response = await _request('GET', '/admin/users');
    return _maps(response['users']).map(UserModel.fromJson).toList();
  });

  Stream<List<UserModel>> getPendingVerifications() => _watch(() async {
    final response = await _request('GET', '/admin/users?view=pending');
    return _maps(response['users']).map(UserModel.fromJson).toList();
  });

  Stream<Map<String, int>> getPlatformStats() => _watch(() async {
    final response = await _request('GET', '/admin/stats');
    return response.map(
      (key, value) => MapEntry(key, value is num ? value.toInt() : 0),
    );
  });

  Future<void> approveUser(String id) async =>
      _request('POST', '/admin/users/$id/approve');

  Future<void> rejectUser(String id, String reason) async =>
      _request('POST', '/admin/users/$id/reject', body: {'reason': reason});

  Future<void> deleteUser(String id) async =>
      _request('DELETE', '/admin/users/$id');

  Future<void> factoryReset() async => _request('POST', '/admin/reset');

  Future<UserModel> createAdminUser({
    required String name,
    required String email,
    required String password,
    required String phone,
  }) async {
    final response = await _request(
      'POST',
      '/admin/users',
      body: {
        'name': name,
        'email': email,
        'password': password,
        'phone': phone,
      },
    );
    return UserModel.fromJson(_asMap(response['user']));
  }

  Stream<List<NotificationModel>> getNotifications() => _watch(() async {
    final response = await _request('GET', '/notifications');
    return _maps(
      response['notifications'],
    ).map(NotificationModel.fromMap).toList();
  });

  Future<void> markNotificationRead(String id) async =>
      _request('POST', '/notifications/$id/read');

  Stream<List<Map<String, dynamic>>> getSimulatedSmsInbox() => _watch(() async {
    final response = await _request('GET', '/simulated-sms');
    return _maps(response['messages']);
  });

  Future<void> markSimulatedSmsRead(String id) async =>
      _request('POST', '/simulated-sms/$id/read');

  Future<Map<String, dynamic>> requestDeliveryCode(
    String donationId, {
    bool forceNew = false,
  }) => _request(
    'POST',
    '/donations/$donationId/delivery-code',
    body: {'forceNew': forceNew},
  );

  Future<Map<String, dynamic>> verifyDeliveryCode(
    String donationId,
    String code,
  ) async => _request(
    'POST',
    '/donations/$donationId/verify-delivery',
    body: {'code': code},
  );

  Stream<T> _watch<T>(Future<T> Function() loader) async* {
    while (true) {
      yield await loader();
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String route, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final uri = Uri.parse('$_baseUrl$route');
    final headers = <String, String>{'accept': 'application/json'};
    if (body != null) headers['content-type'] = 'application/json';
    if (authenticated && _token != null)
      headers['authorization'] = 'Bearer $_token';

    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 15));
    final response = await http.Response.fromStream(streamed);
    Map<String, dynamic> decoded;
    try {
      final parsed = jsonDecode(response.body);
      decoded = parsed is Map<String, dynamic> ? parsed : <String, dynamic>{};
    } catch (_) {
      decoded = <String, dynamic>{};
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        response.statusCode,
        (decoded['error'] ?? 'Request failed (${response.statusCode}).')
            .toString(),
      );
    }
    return decoded;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map)
      return value.map((key, item) => MapEntry(key.toString(), item));
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _maps(dynamic value) {
    if (value is! List) return [];
    return value.map(_asMap).toList();
  }
}
