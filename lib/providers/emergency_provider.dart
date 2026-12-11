import 'dart:async';

import 'package:flutter/material.dart';

import '../models/emergency_request_model.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';

class EmergencyProvider extends ChangeNotifier {
  EmergencyProvider(this._apiService);

  final ApiService _apiService;
  List<EmergencyRequestModel> _ngoRequests = [];
  List<EmergencyRequestModel> _donorRequests = [];
  bool _isLoading = false;
  String? _error;
  StreamSubscription? _ngoSub;
  StreamSubscription? _donorSub;

  List<EmergencyRequestModel> get ngoRequests => _ngoRequests;
  List<EmergencyRequestModel> get donorRequests => _donorRequests;
  List<EmergencyRequestModel> get activeNgoRequests =>
      _ngoRequests.where((request) => request.isActive).toList();
  bool get isLoading => _isLoading;
  String? get error => _error;

  void listenDonorRequests() {
    _donorSub?.cancel();
    _isLoading = true;
    notifyListeners();
    _donorSub = _apiService.getOpenEmergencyRequests().listen(
      (requests) {
        _donorRequests = requests;
        _isLoading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object error) {
        _error = error.toString();
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  void listenNgoRequests(String ngoId) {
    _ngoSub?.cancel();
    _isLoading = true;
    notifyListeners();
    _ngoSub = _apiService
        .getEmergencyRequestsByNgo(ngoId)
        .listen(
          (requests) {
            _ngoRequests = requests;
            _isLoading = false;
            _error = null;
            notifyListeners();
          },
          onError: (Object error) {
            _error = error.toString();
            _isLoading = false;
            notifyListeners();
          },
        );
  }

  Future<String> createEmergencyRequest(EmergencyRequestModel request) async {
    _isLoading = true;
    notifyListeners();
    try {
      final id = await _apiService.createEmergencyRequest(request);
      _isLoading = false;
      notifyListeners();
      return id;
    } catch (error) {
      _error = error.toString();
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<List<UserModel>> getTransferTargets(String currentNgoId) =>
      _apiService.getTransferTargets(currentNgoId);

  Future<void> closeRequest(String requestId) =>
      _apiService.closeEmergencyRequest(requestId);

  Future<void> transferRequest(String requestId, String targetNgoId) =>
      _apiService.transferEmergencyRequest(requestId, targetNgoId);

  @override
  void dispose() {
    _ngoSub?.cancel();
    _donorSub?.cancel();
    super.dispose();
  }
}
