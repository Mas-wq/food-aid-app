import 'geo_point.dart';

enum DonationStatus { pending, accepted, delivered, rejected, expired }

enum FoodType {
  cookedMeal,
  rawGroceries,
  packedFood,
  bakeryItems,
  beverages,
  fruits,
  vegetables,
  other,
}

enum MealType { veg, nonVeg, both }

DonationStatus _parseDonationStatus(String? value) {
  switch (value) {
    case 'delivered':
      return DonationStatus.delivered;
    case 'rejected':
      return DonationStatus.rejected;
    case 'expired':
      return DonationStatus.expired;
    case 'accepted':
    case 'assigned':
    case 'picked':
    case 'inTransit':
    case 'nearLocation':
      return DonationStatus.accepted;
    case 'pending':
    default:
      return DonationStatus.pending;
  }
}

DateTime _parseDate(dynamic value) =>
    DateTime.tryParse((value ?? '').toString())?.toLocal() ?? DateTime.now();

class DonationModel {
  final String id;
  final String donorId;
  final String donorName;
  final String? donorType;
  final String? ngoId;
  final String? ngoName;
  final String selectionMode;
  final List<String> rejectedNgoIds;
  final String title;
  final String description;
  final FoodType foodType;
  final MealType mealType;
  final int? quantity;
  final String unit;
  final DonationStatus status;
  final String pickupAddress;
  final GeoPoint? pickupLocation;
  final String? deliveryAddress;
  final GeoPoint? deliveryLocation;
  final DateTime? deliveryAt;
  final DateTime expiryDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? emergencyRequestId;
  final String? rejectionReason;

  const DonationModel({
    required this.id,
    required this.donorId,
    required this.donorName,
    this.donorType,
    this.ngoId,
    this.ngoName,
    this.selectionMode = 'donor',
    this.rejectedNgoIds = const [],
    required this.title,
    required this.description,
    required this.foodType,
    this.mealType = MealType.both,
    this.quantity,
    required this.unit,
    required this.status,
    required this.pickupAddress,
    this.pickupLocation,
    this.deliveryAddress,
    this.deliveryLocation,
    this.deliveryAt,
    required this.expiryDate,
    required this.createdAt,
    required this.updatedAt,
    this.emergencyRequestId,
    this.rejectionReason,
  });

  factory DonationModel.fromMap(Map<String, dynamic> data, String id) {
    final pickup = data['pickupLocation'];
    final delivery = data['deliveryLocation'];
    return DonationModel(
      id: id,
      donorId: (data['donorId'] ?? '').toString(),
      donorName: (data['donorName'] ?? '').toString(),
      donorType: data['donorType']?.toString(),
      ngoId: data['ngoId']?.toString(),
      ngoName: data['ngoName']?.toString(),
      selectionMode: (data['selectionMode'] ?? 'donor').toString(),
      rejectedNgoIds: data['rejectedNgoIds'] is List
          ? (data['rejectedNgoIds'] as List)
                .map((value) => value.toString())
                .toList()
          : const [],
      title: (data['title'] ?? '').toString(),
      description: (data['description'] ?? '').toString(),
      foodType: FoodType.values.firstWhere(
        (value) => value.name == data['foodType'],
        orElse: () => FoodType.other,
      ),
      mealType: MealType.values.firstWhere(
        (value) => value.name == data['mealType'],
        orElse: () => MealType.both,
      ),
      quantity: data['quantity'] is num
          ? (data['quantity'] as num).toInt()
          : null,
      unit: (data['unit'] ?? 'servings').toString(),
      status: _parseDonationStatus(data['status']?.toString()),
      pickupAddress: (data['pickupAddress'] ?? '').toString(),
      pickupLocation: pickup == null ? null : GeoPoint.fromJson(pickup),
      deliveryAddress: data['deliveryAddress']?.toString(),
      deliveryLocation: delivery == null ? null : GeoPoint.fromJson(delivery),
      deliveryAt: data['deliveryAt'] == null
          ? null
          : _parseDate(data['deliveryAt']),
      expiryDate: _parseDate(data['expiryDate']),
      createdAt: _parseDate(data['createdAt']),
      updatedAt: _parseDate(data['updatedAt']),
      emergencyRequestId: data['emergencyRequestId']?.toString(),
      rejectionReason: data['rejectionReason']?.toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'donorId': donorId,
    'donorName': donorName,
    'donorType': donorType,
    'ngoId': ngoId,
    'ngoName': ngoName,
    'selectionMode': selectionMode,
    'rejectedNgoIds': rejectedNgoIds,
    'title': title,
    'description': description,
    'foodType': foodType.name,
    'mealType': mealType.name,
    'quantity': quantity,
    'unit': unit,
    'status': status.name,
    'pickupAddress': pickupAddress,
    'pickupLocation': pickupLocation?.toJson(),
    'deliveryAddress': deliveryAddress,
    'deliveryLocation': deliveryLocation?.toJson(),
    'deliveryAt': deliveryAt?.toUtc().toIso8601String(),
    'expiryDate': expiryDate.toUtc().toIso8601String(),
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'emergencyRequestId': emergencyRequestId,
    'rejectionReason': rejectionReason,
  };

  String get foodTypeLabel {
    switch (foodType) {
      case FoodType.cookedMeal:
        return 'Cooked Meal';
      case FoodType.rawGroceries:
        return 'Raw Groceries';
      case FoodType.packedFood:
        return 'Packed Food';
      case FoodType.bakeryItems:
        return 'Bakery Items';
      case FoodType.beverages:
        return 'Beverages';
      case FoodType.fruits:
        return 'Fruits';
      case FoodType.vegetables:
        return 'Vegetables';
      case FoodType.other:
        return 'Other';
    }
  }

  String get mealTypeLabel {
    switch (mealType) {
      case MealType.veg:
        return 'Vegetarian';
      case MealType.nonVeg:
        return 'Non-Vegetarian';
      case MealType.both:
        return 'Veg & Non-Veg';
    }
  }

  String get statusLabel {
    switch (status) {
      case DonationStatus.pending:
        if (ngoId != null) return 'Waiting for NGO approval';
        return selectionMode == 'system'
            ? 'Waiting for a suitable NGO'
            : 'Choose another NGO';
      case DonationStatus.accepted:
        return 'Matched — deliver to the NGO';
      case DonationStatus.delivered:
        return 'Delivered';
      case DonationStatus.rejected:
        return 'Rejected';
      case DonationStatus.expired:
        return 'Expired';
    }
  }

  bool get isAwaitingNgoApproval =>
      status == DonationStatus.pending && ngoId != null;

  bool get isActive =>
      status != DonationStatus.delivered &&
      status != DonationStatus.rejected &&
      status != DonationStatus.expired;

  bool get isExpired => DateTime.now().isAfter(expiryDate);
  String get quantityDisplay =>
      quantity != null ? '$quantity $unit' : 'Qty not specified';
}
