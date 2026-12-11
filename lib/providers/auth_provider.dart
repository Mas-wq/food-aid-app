import 'package:flutter/material.dart';

import '../models/geo_point.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider([ApiService? apiService])
    : _apiService = apiService ?? ApiService() {
    _init();
  }

  final ApiService _apiService;
  UserModel? _user;
  bool _isLoading = false;
  String? _error;
  bool _dbOnline = false;
  bool _isInitialized = false;

  UserModel? get user => _user;
  bool get isLoading => _isLoading;
  String? get error => _error;
  bool get isAuthenticated => _user != null;
  bool get isInitialized => _isInitialized;
  bool get dbOnline => _dbOnline;
  UserRole? get role => _user?.role;
  VerificationStatus? get verificationStatus => _user?.verificationStatus;
  bool get isApproved => _user?.isApproved ?? false;
  bool get isPendingVerification => _user?.isPendingVerification ?? false;
  bool get isRejected => _user?.isRejected ?? false;

  // Local demo accounts do not send real verification emails.
  bool get isEmailVerified => true;

  Future<void> _init() async {
    await _apiService.restoreSession();
    if (_apiService.token != null) {
      try {
        final data = await _apiService.getCurrentUser();
        if (data != null) _user = UserModel.fromJson(data);
      } catch (error) {
        _error = error.toString();
      }
    }
    _dbOnline = await _apiService.checkHealth();
    _isInitialized = true;
    notifyListeners();
  }

  void forceRefresh() => notifyListeners();

  Future<bool> checkDatabaseHealth() async {
    _dbOnline = await _apiService.checkHealth();
    notifyListeners();
    return _dbOnline;
  }

  Future<void> refreshUser() => reloadUser();

  Future<void> reloadUser() async {
    if (_apiService.token == null) return;
    try {
      final data = await _apiService.getCurrentUser();
      _user = data == null ? null : UserModel.fromJson(data);
      _error = null;
    } catch (error) {
      _error = error.toString();
      if (_apiService.token == null) _user = null;
    }
    notifyListeners();
  }

  Future<void> resendVerificationEmail() async {
    throw const ApiException(
      501,
      'Email delivery is not configured in this local demo.',
    );
  }

  Future<Map<String, dynamic>?> requestRegistrationOtp({
    required String name,
    required String email,
    required String password,
    required UserRole role,
    String phone = '',
    DonorType? donorType,
    String? organizationName,
    String? organizationDescription,
    String? address,
    GeoPoint? location,
  }) async {
    _setLoading(true);
    _error = null;
    try {
      final response = await _apiService.requestRegistrationOtp(
        name: name,
        email: email,
        password: password,
        role: role,
        phone: phone,
        donorType: donorType,
        organizationName: organizationName,
        organizationDescription: organizationDescription,
        address: address,
        location: location?.toJson(),
      );
      _setLoading(false);
      return response;
    } catch (error) {
      _error = error.toString();
      _setLoading(false);
      return null;
    }
  }

  Future<Map<String, dynamic>?> resendRegistrationOtp(String email) async {
    _setLoading(true);
    _error = null;
    try {
      final response = await _apiService.resendRegistrationOtp(email: email);
      _setLoading(false);
      return response;
    } catch (error) {
      _error = error.toString();
      _setLoading(false);
      return null;
    }
  }

  Future<bool> verifyRegistrationOtp({
    required String email,
    required String code,
  }) async {
    _setLoading(true);
    _error = null;
    try {
      final data = await _apiService.verifyRegistrationOtp(
        email: email,
        code: code,
      );
      _user = UserModel.fromJson(data);
      _isInitialized = true;
      _setLoading(false);
      return true;
    } catch (error) {
      _error = error.toString();
      _setLoading(false);
      return false;
    }
  }

  Future<bool> signIn({required String email, required String password}) async {
    _setLoading(true);
    _error = null;
    try {
      final data = await _apiService.signIn(email: email, password: password);
      _user = UserModel.fromJson(data);
      _isInitialized = true;
      _setLoading(false);
      return true;
    } catch (error) {
      _error = error.toString();
      _setLoading(false);
      return false;
    }
  }

  Future<void> signOut() async {
    try {
      await _apiService.signOut();
    } finally {
      _user = null;
      notifyListeners();
    }
  }

  Future<void> updateProfile({
    String? name,
    String? phone,
    String? avatarUrl,
    String? address,
    GeoPoint? location,
  }) async {
    if (_user == null) return;
    _setLoading(true);
    try {
      final data = await _apiService.updateProfile(
        name: name,
        phone: phone,
        avatarUrl: avatarUrl,
        address: address,
        location: location?.toJson(),
      );
      _user = UserModel.fromJson(data);
      _error = null;
    } catch (error) {
      _error = error.toString();
    }
    _setLoading(false);
  }

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }
}
