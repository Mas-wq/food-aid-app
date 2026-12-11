import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../config/theme/app_colors.dart';
import '../../models/notification_model.dart';
import '../../services/api_service.dart';
import '../../widgets/common/app_app_bar.dart';
import '../../widgets/common/empty_state.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final Stream<List<NotificationModel>> _notifications;

  @override
  void initState() {
    super.initState();
    _notifications = context.read<ApiService>().getNotifications();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const AppAppBar(title: 'Notifications'),
      body: StreamBuilder<List<NotificationModel>>(
        stream: _notifications,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.wifi_off_rounded,
              title: 'Could not load notifications',
              message: snapshot.error.toString(),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final notifications = snapshot.data!;
          if (notifications.isEmpty) {
            return const EmptyState(
              icon: Icons.notifications_none_rounded,
              title: 'No notifications',
              subtitle: 'New association requests will appear here.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: notifications.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final notification = notifications[index];
              final isRequest = notification.type == 'emergency_request';
              return Card(
                color: notification.isRead
                    ? null
                    : AppColors.primary.withOpacity(0.06),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primary.withOpacity(0.12),
                    child: Icon(
                      isRequest
                          ? Icons.volunteer_activism_rounded
                          : Icons.notifications_active_outlined,
                      color: AppColors.primary,
                    ),
                  ),
                  title: Text(
                    notification.title,
                    style: TextStyle(
                      fontWeight: notification.isRead
                          ? FontWeight.w500
                          : FontWeight.w700,
                    ),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(notification.body),
                  ),
                  trailing: isRequest
                      ? const Icon(Icons.chevron_right_rounded)
                      : null,
                  onTap: () async {
                    await context.read<ApiService>().markNotificationRead(
                      notification.id,
                    );
                    if (context.mounted && isRequest) {
                      context.go('/donor?tab=requests');
                    }
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
