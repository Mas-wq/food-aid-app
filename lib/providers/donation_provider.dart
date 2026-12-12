import 'dart:async';

import 'package:flutter/material.dart';

import '../models/donation_model.dart';
import '../services/api_service.dart';

class DonationProvider extends ChangeNotifier {
  final ApiService _apiService;

  DonationProvider(this._apiService);

  List<DonationModel> _donations = [];
  String _searchQuery = '';
  DonationStatus? _statusFilter;
  Map<String, int> _donorStats = {};
  Map<String, int> _ngoStats = {};
  bool _isLoading = false;
  bool _isFetching = false;
  String? _error;

  StreamSubscription? _donationsSub;
  StreamSubscription? _donorStatsSub;
  StreamSubscription? _ngoStatsSub;

  List<DonationModel> get donations => _donations;
  Map<String, int> get donorStats => _donorStats;
  Map<String, int> get ngoStats => _ngoStats;
  bool get isLoading => _isLoading;
  bool get isFetching => _isFetching;
  String? get error => _error;
  String get searchQuery => _searchQuery;
  DonationStatus? get statusFilter => _statusFilter;

  List<DonationModel> get filteredDonations {
    var result = _donations;
    if (_statusFilter != null) {
      result = result
          .where((donation) => donation.status == _statusFilter)
          .toList();
    }
    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      result = result.where((donation) {
        return donation.title.toLowerCase().contains(query) ||
            donation.pickupAddress.toLowerCase().contains(query) ||
            donation.foodTypeLabel.toLowerCase().contains(query) ||
            donation.statusLabel.toLowerCase().contains(query);
      }).toList();
    }
    return result;
  }

  void listenDonorDonations(String donorId) {
    _isFetching = true;
    notifyListeners();
    _donationsSub?.cancel();
    _donationsSub = _apiService
        .getDonationsByDonor(donorId)
        .listen(
          (donations) {
            _donations = donations;
            _isFetching = false;
            notifyListeners();
          },
          onError: (Object error) {
            _error = error.toString();
            _isFetching = false;
            notifyListeners();
          },
        );
    _donorStatsSub?.cancel();
    _donorStatsSub = _apiService.getDonorStats(donorId).listen((stats) {
      _donorStats = stats;
      notifyListeners();
    });
  }

  void listenNgoDonations(String ngoId) {
    _isLoading = true;
    notifyListeners();
    _donationsSub?.cancel();
    _donationsSub = _apiService
        .getDonationsByNgo(ngoId)
        .listen(
          (donations) {
            _donations = donations;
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
    _ngoStatsSub?.cancel();
    _ngoStatsSub = _apiService.getNgoStats(ngoId).listen((stats) {
      _ngoStats = stats;
      notifyListeners();
    });
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setStatusFilter(DonationStatus? status) {
    _statusFilter = status;
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _statusFilter = null;
    notifyListeners();
  }

  Future<String> createDonation(DonationModel donation) =>
      _apiService.createDonation(donation);

  Future<void> approveDonation(String donationId) =>
      _apiService.approveDonation(donationId);

  Future<void> rejectDonation(String donationId, {String reason = ''}) =>
      _apiService.rejectDonation(donationId, reason: reason);

  @override
  void dispose() {
    _donationsSub?.cancel();
    _donorStatsSub?.cancel();
    _ngoStatsSub?.cancel();
    super.dispose();
  }
}
