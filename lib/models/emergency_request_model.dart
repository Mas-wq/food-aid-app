import 'geo_point.dart';

enum EmergencyStatus { open, assigned, fulfilled, closed, expired }

EmergencyStatus _parseEmergencyStatus(String? value) {
  switch (value) {
    case 'assigned':
    case 'donorAccepted':
    case 'picked':
    case 'inTransit':
    case 'nearLocation':
      return EmergencyStatus.assigned;
    case 'fulfilled':
    case 'delivered':
      return EmergencyStatus.fulfilled;
    case 'closed':
    case 'cancelled':
      return EmergencyStatus.closed;
    case 'expired':
      return EmergencyStatus.expired;
    case 'open':
    default:
      return EmergencyStatus.open;
  }
}

DateTime _parseEmergencyDate(dynamic value) =>
    DateTime.tryParse((value ?? '').toString())?.toLocal() ?? DateTime.now();

class EmergencyRequestModel {
  final String id;
  final String ngoId;
  final String ngoName;
  final String mealType;
  final String foodType;
  final int quantity;
  final int fulfilledQuantity;
  final GeoPoint ngoLocation;
  final String ngoAddress;
  final double radiusKm;
  final EmergencyStatus status;
  final DateTime expiryDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? donorId;
  final String? donorName;
  final String? donationId;

  const EmergencyRequestModel({
    required this.id,
    required this.ngoId,
    required this.ngoName,
    required this.mealType,
    this.foodType = 'any',
    required this.quantity,
    this.fulfilledQuantity = 0,
    required this.ngoLocation,
    required this.ngoAddress,
    this.radiusKm = 30.0,
    required this.status,
    required this.expiryDate,
    required this.createdAt,
    required this.updatedAt,
    this.donorId,
    this.donorName,
    this.donationId,
  });

  factory EmergencyRequestModel.fromMap(Map<String, dynamic> data, String id) {
    final location = data['ngoLocation'];
    return EmergencyRequestModel(
      id: id,
      ngoId: (data['ngoId'] ?? '').toString(),
      ngoName: (data['ngoName'] ?? '').toString(),
      mealType: (data['mealType'] ?? 'veg').toString(),
      foodType: (data['foodType'] ?? 'any').toString(),
      quantity: data['quantity'] is num ? (data['quantity'] as num).toInt() : 0,
      fulfilledQuantity: data['fulfilledQuantity'] is num
          ? (data['fulfilledQuantity'] as num).toInt()
          : 0,
      ngoLocation: location == null
          ? const GeoPoint(0, 0)
          : GeoPoint.fromJson(location),
      ngoAddress: (data['ngoAddress'] ?? '').toString(),
      radiusKm: data['radiusKm'] is num
          ? (data['radiusKm'] as num).toDouble()
          : 30,
      status: _parseEmergencyStatus(data['status']?.toString()),
      expiryDate: _parseEmergencyDate(data['expiryDate']),
      createdAt: _parseEmergencyDate(data['createdAt']),
      updatedAt: _parseEmergencyDate(data['updatedAt']),
      donorId: data['donorId']?.toString(),
      donorName: data['donorName']?.toString(),
      donationId: data['donationId']?.toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'ngoId': ngoId,
    'ngoName': ngoName,
    'mealType': mealType,
    'foodType': foodType,
    'quantity': quantity,
    'fulfilledQuantity': fulfilledQuantity,
    'ngoLocation': ngoLocation.toJson(),
    'ngoAddress': ngoAddress,
    'radiusKm': radiusKm,
    'status': status.name,
    'expiryDate': expiryDate.toUtc().toIso8601String(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'donorId': donorId,
    'donorName': donorName,
    'donationId': donationId,
  };

  bool get isOpen => status == EmergencyStatus.open;
  bool get isActive =>
      status != EmergencyStatus.fulfilled &&
      status != EmergencyStatus.closed &&
      status != EmergencyStatus.expired;
  int get remainingQuantity =>
      (quantity - fulfilledQuantity).clamp(0, quantity).toInt();

  String get mealTypeLabel => mealType == 'veg'
      ? 'Vegetarian'
      : mealType == 'both'
      ? 'Veg & Non-Veg'
      : 'Non-Vegetarian';

  String get foodTypeLabel {
    if (foodType == 'any') return 'Any food';
    return foodType
        .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match[1]}')
        .replaceFirstMapped(
          RegExp(r'^[a-z]'),
          (match) => match[0]!.toUpperCase(),
        );
  }

  String get statusLabel {
    switch (status) {
      case EmergencyStatus.open:
        return 'Waiting for an automatic match';
      case EmergencyStatus.assigned:
        return 'Donation matched';
      case EmergencyStatus.fulfilled:
        return 'Fulfilled';
      case EmergencyStatus.closed:
        return 'Closed';
      case EmergencyStatus.expired:
        return 'Expired';
    }
  }
}
