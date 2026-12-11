import 'dart:async';

import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../services/api_service.dart';

class AdminProvider extends ChangeNotifier {
  AdminProvider(this._apiService);

  final ApiService _apiService;
  List<UserModel> _pendingVerifications = [];
  List<UserModel> _allUsers = [];
  Map<String, dynamic> _platformStats = {};
  bool _isLoading = false;
  String? _error;
  StreamSubscription? _pendingSub;
  StreamSubscription? _allUsersSub;
  StreamSubscription? _statsSub;
  bool _isListening = false;

  List<UserModel> get pendingVerifications => _pendingVerifications;
  List<UserModel> get allUsers => _allUsers;
  List<UserModel> get adminEmployees =>
      _allUsers.where((user) => user.role == UserRole.admin).toList();
  int get pendingCount => pendingVerifications.length;
  int get userCount => allUsers.length;
  int get employeeCount => adminEmployees.length;
  Map<String, dynamic> get platformStats => _platformStats;
  bool get isLoading => _isLoading;
  String? get error => _error;

  void startListening() {
    if (_isListening) return;
    _isListening = true;
    _isLoading = true;
    notifyListeners();
    _pendingSub = _apiService.getPendingVerifications().listen((users) {
      _pendingVerifications = users;
      _isLoading = false;
      _error = null;
      notifyListeners();
    }, onError: _handleError);
    _allUsersSub = _apiService.getAllUsers().listen((users) {
      _allUsers = users;
      _isLoading = false;
      _error = null;
      notifyListeners();
    }, onError: _handleError);
    _statsSub = _apiService.getPlatformStats().listen((stats) {
      _platformStats = stats;
      _isLoading = false;
      _error = null;
      notifyListeners();
    }, onError: _handleError);
  }

  Future<void> refreshStats() async {
    await _cancelSubscriptions();
    _isListening = false;
    startListening();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  Future<bool> approveUser(String uid) async =>
      _run(() => _apiService.approveUser(uid));

  Future<bool> rejectUser(String uid, String reason) async =>
      _run(() => _apiService.rejectUser(uid, reason));

  Future<bool> deleteUser(String uid) async =>
      _run(() => _apiService.deleteUser(uid));

  Future<bool> clearAllPendingVerifications() async {
    var ok = true;
    for (final user in List<UserModel>.from(_pendingVerifications)) {
      ok = await deleteUser(user.uid) && ok;
    }
    return ok;
  }

  Future<bool> factoryReset(String adminUid) async =>
      _run(_apiService.factoryReset);

  Future<UserModel?> createAdminEmployee({
    required String name,
    required String email,
    required String password,
    required String createdByUid,
    UserRole role = UserRole.admin,
    String phone = '',
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final user = await _apiService.createAdminUser(
        name: name,
        email: email,
        password: password,
        phone: phone,
      );
      _isLoading = false;
      _error = null;
      notifyListeners();
      return user;
    } catch (error) {
      _error = error.toString();
      _isLoading = false;
      notifyListeners();
      return null;
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      await action();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (error) {
      _error = error.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  void _handleError(Object error) {
    _error = error.toString();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> _cancelSubscriptions() async {
    await _pendingSub?.cancel();
    await _allUsersSub?.cancel();
    await _statsSub?.cancel();
    _pendingSub = null;
    _allUsersSub = null;
    _statsSub = null;
  }

  @override
  void dispose() {
    _pendingSub?.cancel();
    _allUsersSub?.cancel();
    _statsSub?.cancel();
    super.dispose();
  }
}
