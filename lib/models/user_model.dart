import 'geo_point.dart';

enum UserRole { donor, ngo, admin }

enum DonorType { hotel, restaurant, wedding, home, resort, catering, other }

enum VerificationStatus { pending, approved, rejected }

class UserModel {
  final String uid;
  final String name;
  final String email;
  final UserRole role;
  final String phone;
  final String? avatarUrl;
  final DateTime createdAt;
  final DonorType? donorType;
  final String? organizationName;
  final String? organizationDescription;
  final String? address;
  final GeoPoint? location;
  final bool isVerified;
  final VerificationStatus verificationStatus;
  final String? createdBy;
  final String? rejectionReason;

  const UserModel({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.phone = '',
    this.avatarUrl,
    required this.createdAt,
    this.donorType,
    this.organizationName,
    this.organizationDescription,
    this.address,
    this.location,
    this.isVerified = false,
    this.verificationStatus = VerificationStatus.pending,
    this.createdBy,
    this.rejectionReason,
  });

  factory UserModel.fromJson(Map<String, dynamic> data) {
    final role = UserRole.values.firstWhere(
      (value) => value.name == data['role'],
      orElse: () => UserRole.donor,
    );
    final location = data['location'];
    final donorType = data['donorType'];
    return UserModel(
      uid: (data['uid'] ?? data['id'] ?? '').toString(),
      name: (data['name'] ?? '').toString(),
      email: (data['email'] ?? '').toString(),
      role: role,
      phone: (data['phone'] ?? '').toString(),
      avatarUrl: data['avatarUrl']?.toString(),
      createdAt:
          DateTime.tryParse((data['createdAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      donorType: donorType == null
          ? null
          : DonorType.values.firstWhere(
              (value) => value.name == donorType,
              orElse: () => DonorType.other,
            ),
      organizationName: data['organizationName']?.toString(),
      organizationDescription: data['organizationDescription']?.toString(),
      address: data['address']?.toString(),
      location: location == null ? null : GeoPoint.fromJson(location),
      isVerified: data['isVerified'] == true,
      verificationStatus: VerificationStatus.values.firstWhere(
        (value) => value.name == data['verificationStatus'],
        orElse: () => VerificationStatus.pending,
      ),
      createdBy: data['createdBy']?.toString(),
      rejectionReason: data['rejectionReason']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'name': name,
    'email': email,
    'role': role.name,
    'phone': phone,
    'avatarUrl': avatarUrl,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'donorType': donorType?.name,
    'organizationName': organizationName,
    'organizationDescription': organizationDescription,
    'address': address,
    'location': location?.toJson(),
    'isVerified': isVerified,
    'verificationStatus': verificationStatus.name,
    'createdBy': createdBy,
    'rejectionReason': rejectionReason,
  };

  UserModel copyWith({
    String? name,
    String? email,
    UserRole? role,
    String? phone,
    String? avatarUrl,
    DonorType? donorType,
    String? organizationName,
    String? organizationDescription,
    String? address,
    GeoPoint? location,
    bool? isVerified,
    VerificationStatus? verificationStatus,
    String? createdBy,
    String? rejectionReason,
  }) => UserModel(
    uid: uid,
    name: name ?? this.name,
    email: email ?? this.email,
    role: role ?? this.role,
    phone: phone ?? this.phone,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    createdAt: createdAt,
    donorType: donorType ?? this.donorType,
    organizationName: organizationName ?? this.organizationName,
    organizationDescription:
        organizationDescription ?? this.organizationDescription,
    address: address ?? this.address,
    location: location ?? this.location,
    isVerified: isVerified ?? this.isVerified,
    verificationStatus: verificationStatus ?? this.verificationStatus,
    createdBy: createdBy ?? this.createdBy,
    rejectionReason: rejectionReason ?? this.rejectionReason,
  );

  bool get requiresVerification => role == UserRole.ngo;
  bool get isApproved =>
      !requiresVerification ||
      verificationStatus == VerificationStatus.approved;
  bool get isPendingVerification =>
      requiresVerification && verificationStatus == VerificationStatus.pending;
  bool get isRejected =>
      requiresVerification && verificationStatus == VerificationStatus.rejected;

  String get initials {
    final parts = name.trim().split(' ');
    if (parts.length >= 2) return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    return name.isNotEmpty ? name[0].toUpperCase() : '?';
  }

  String get roleLabel {
    switch (role) {
      case UserRole.donor:
        return 'Donor';
      case UserRole.ngo:
        return 'NGO / Organization';
      case UserRole.admin:
        return 'Admin';
    }
  }

  String get verificationLabel {
    switch (verificationStatus) {
      case VerificationStatus.pending:
        return 'Pending Review';
      case VerificationStatus.approved:
        return 'Approved';
      case VerificationStatus.rejected:
        return 'Rejected';
    }
  }

  String get donorTypeLabel {
    switch (donorType) {
      case DonorType.hotel:
        return 'Hotel';
      case DonorType.restaurant:
        return 'Restaurant';
      case DonorType.wedding:
        return 'Wedding / Event';
      case DonorType.home:
        return 'Home';
      case DonorType.resort:
        return 'Resort';
      case DonorType.catering:
        return 'Catering Service';
      case DonorType.other:
        return 'Other';
      case null:
        return 'Not specified';
    }
  }
}
