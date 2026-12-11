class NotificationModel {
  final String id;
  final String userId;
  final String title;
  final String body;
  final String type;
  final bool isRead;
  final String? donationId;
  final String? emergencyRequestId;
  final DateTime createdAt;

  const NotificationModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.type,
    this.isRead = false,
    this.donationId,
    this.emergencyRequestId,
    required this.createdAt,
  });

  factory NotificationModel.fromMap(Map<String, dynamic> data) =>
      NotificationModel(
        id: (data['id'] ?? '').toString(),
        userId: (data['userId'] ?? '').toString(),
        title: (data['title'] ?? '').toString(),
        body: (data['body'] ?? '').toString(),
        type: (data['type'] ?? 'general').toString(),
        isRead: data['isRead'] == true,
        donationId: data['donationId']?.toString(),
        emergencyRequestId: data['emergencyRequestId']?.toString(),
        createdAt:
            DateTime.tryParse(
              (data['createdAt'] ?? '').toString(),
            )?.toLocal() ??
            DateTime.now(),
      );

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'title': title,
    'body': body,
    'type': type,
    'isRead': isRead,
    'donationId': donationId,
    'emergencyRequestId': emergencyRequestId,
    'createdAt': createdAt.toUtc().toIso8601String(),
  };
}
