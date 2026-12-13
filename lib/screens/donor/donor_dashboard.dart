import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme/app_colors.dart';
import '../../config/theme/app_spacing.dart';
import '../../config/theme/app_text_styles.dart';
import '../../models/donation_model.dart';
import '../../models/emergency_request_model.dart';
import '../../models/notification_model.dart';
import '../../models/user_model.dart';
import '../../services/location_service.dart';
import '../../providers/auth_provider.dart';
import '../../providers/donation_provider.dart';
import '../../providers/emergency_provider.dart';
import '../../services/api_service.dart';
import '../../widgets/common/app_bottom_nav_bar.dart';
import '../../widgets/common/app_app_bar.dart';
import '../../widgets/common/app_card.dart';
import '../../widgets/common/app_background.dart';
import '../../widgets/common/connection_status_indicator.dart';
import '../../widgets/common/app_loader.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/status_badge.dart';

class DonorDashboard extends StatefulWidget {
  const DonorDashboard({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<DonorDashboard> createState() => _DonorDashboardState();
}

class _DonorDashboardState extends State<DonorDashboard> {
  int _currentIndex = 0;
  bool _showingEmergencyRequestAlert = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final user = context.read<AuthProvider>().user;
      if (user != null) {
        context.read<DonationProvider>().listenDonorDonations(user.uid);
        context.read<EmergencyProvider>().listenDonorRequests();
      }
      _showEmergencyRequestAlert();
    });
  }

  Future<void> _showEmergencyRequestAlert() async {
    if (!mounted || _showingEmergencyRequestAlert) return;
    _showingEmergencyRequestAlert = true;
    try {
      final api = context.read<ApiService>();
      final notificationFuture = api.getNotifications().first;
      final requestFuture = api.getOpenEmergencyRequests().first;
      final notifications = await notificationFuture;
      List<EmergencyRequestModel> requests = [];
      try {
        requests = await requestFuture;
      } catch (error) {
        debugPrint('Could not load requests for notification: $error');
      }

      NotificationModel? pending;
      for (final notification in notifications) {
        if (!notification.isRead && notification.type == 'emergency_request') {
          pending = notification;
          break;
        }
      }
      if (pending == null || !mounted) return;
      final notification = pending;

      EmergencyRequestModel? matchedRequest;
      for (final request in requests) {
        if (request.id == notification.emergencyRequestId) {
          matchedRequest = request;
          break;
        }
      }
      final request = matchedRequest;
      final shouldDonate = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          icon: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.notifications_active_rounded,
              color: AppColors.primary,
              size: 26,
            ),
          ),
          title: Text(notification.title, textAlign: TextAlign.center),
          content: Text(
            notification.body,
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              icon: Icon(
                request == null
                    ? Icons.list_alt_rounded
                    : Icons.volunteer_activism_rounded,
              ),
              label: Text(request == null ? 'View requests' : 'Donate'),
            ),
          ],
        ),
      );
      if (shouldDonate == null) return;

      try {
        await api.markNotificationRead(notification.id);
      } catch (error) {
        debugPrint('Could not mark notification as read: $error');
      }
      if (!mounted || !shouldDonate) return;
      if (request == null) {
        setState(() => _currentIndex = 3);
      } else {
        context.push('/donor/create', extra: request);
      }
    } catch (error) {
      debugPrint('Could not show donor request notification: $error');
    } finally {
      _showingEmergencyRequestAlert = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppAppBar(
        title: 'Food Aid',
        actions: [
          ConnectionStatusIndicator(),
          IconButton(
            tooltip: 'Notifications',
            icon: const Icon(Icons.notifications_none_rounded, size: 21),
            onPressed: () => context.push('/notifications'),
          ),
          IconButton(
            icon: const Icon(Icons.logout, size: 20),
            onPressed: () => context.read<AuthProvider>().signOut(),
          ),
        ],
      ),
      body: AppBackground(
        child: Stack(
          children: [
            IndexedStack(
              index: _currentIndex,
              children: const [
                _NgoDirectoryTab(),
                _OverviewTab(),
                _MyDonationsTab(),
                _DonorEmergencyRequestsTab(),
              ],
            ),
            if (context.watch<DonationProvider>().isFetching)
              const Center(child: AppLoader()),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => setState(() => _currentIndex = 0),
        icon: const Icon(Icons.add),
        label: const Text('Choose NGO'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
      bottomNavigationBar: AppBottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (i) => setState(() => _currentIndex = i),
        items: const [
          AppBottomNavItem(
            icon: Icons.apartment_outlined,
            activeIcon: Icons.apartment_rounded,
            label: 'NGOs',
          ),
          AppBottomNavItem(
            icon: Icons.space_dashboard_outlined,
            activeIcon: Icons.space_dashboard_rounded,
            label: 'Overview',
          ),
          AppBottomNavItem(
            icon: Icons.inventory_2_outlined,
            activeIcon: Icons.inventory_2_rounded,
            label: 'My Donations',
          ),
          AppBottomNavItem(
            icon: Icons.campaign_outlined,
            activeIcon: Icons.campaign_rounded,
            label: 'Requests',
          ),
        ],
      ),
    );
  }
}

class _NgoDirectoryTab extends StatefulWidget {
  const _NgoDirectoryTab();

  @override
  State<_NgoDirectoryTab> createState() => _NgoDirectoryTabState();
}

class _NgoDirectoryTabState extends State<_NgoDirectoryTab> {
  late final Stream<List<UserModel>> _ngosStream;

  @override
  void initState() {
    super.initState();
    _ngosStream = context.read<ApiService>().getApprovedNgos();
  }

  @override
  Widget build(BuildContext context) {
    final donorLocation = context.watch<AuthProvider>().user?.location;
    return StreamBuilder<List<UserModel>>(
      stream: _ngosStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: AppLoader());
        }
        if (snapshot.hasError) {
          return EmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load associations',
            message: snapshot.error.toString(),
          );
        }
        final ngos = [...?snapshot.data];
        final locations = LocationService();
        ngos.sort((a, b) {
          if (donorLocation == null) {
            return _ngoName(a).compareTo(_ngoName(b));
          }
          final aDistance = a.location == null
              ? double.infinity
              : locations.distanceBetween(donorLocation, a.location!);
          final bDistance = b.location == null
              ? double.infinity
              : locations.distanceBetween(donorLocation, b.location!);
          return aDistance.compareTo(bDistance);
        });

        return ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Choose an NGO', style: AppTextStyles.titleLarge),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Closest associations appear first, but you can choose any NGO. Distance is approximate from your saved location.',
                    style: AppTextStyles.bodySmall,
                  ),
                  if (donorLocation == null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextButton.icon(
                      onPressed: () => context.push('/profile'),
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: const Text('Add your location to see distances'),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          context.push('/donor/create?selection=system'),
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: const Text('Let the system choose an NGO'),
                    ),
                  ),
                ],
              ),
            ),
            if (ngos.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.xl),
                child: EmptyState(
                  icon: Icons.apartment_outlined,
                  title: 'No approved NGOs yet',
                  message: 'Approved associations will appear here.',
                ),
              )
            else
              ...ngos.map((ngo) {
                final distance = donorLocation == null || ngo.location == null
                    ? null
                    : locations.distanceBetween(donorLocation, ngo.location!);
                return AppCard(
                  margin: const EdgeInsets.only(top: AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: AppColors.primarySoft,
                            child: Icon(
                              Icons.apartment_rounded,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              _ngoName(ngo),
                              style: AppTextStyles.titleMedium,
                            ),
                          ),
                          if (distance != null)
                            Text(
                              distance.toStringAsFixed(1) + ' km',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      if (ngo.address?.isNotEmpty == true) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(ngo.address!, style: AppTextStyles.bodySmall),
                      ],
                      if (donorLocation != null && ngo.location == null)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(
                            'Distance unavailable (NGO location not set)',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textHint,
                            ),
                          ),
                        ),
                      if (ngo.organizationDescription?.isNotEmpty == true) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          ngo.organizationDescription!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () =>
                              context.push('/donor/create', extra: ngo),
                          icon: const Icon(Icons.volunteer_activism_rounded),
                          label: const Text('Donate to this NGO'),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  String _ngoName(UserModel ngo) =>
      (ngo.organizationName?.trim().isNotEmpty == true)
      ? ngo.organizationName!.trim()
      : ngo.name;
}

class _OverviewTab extends StatelessWidget {
  const _OverviewTab();

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final stats = context.watch<DonationProvider>().donorStats;
    final active = stats['active'] ?? 0;
    final delivered = stats['completed'] ?? 0;
    final total = stats['total'] ?? 0;
    final provider = context.watch<DonationProvider>();
    final isFetching = provider.isFetching;
    final donations = provider.donations;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 28,
                backgroundColor: Colors.white,
                child: Icon(
                  Icons.favorite_rounded,
                  color: AppColors.primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hello, ${user?.name.split(' ').first ?? 'Donor'}',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your contributions are saving lives.',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.md,
          crossAxisSpacing: AppSpacing.md,
          childAspectRatio: 1.0,
          children: [
            _StatCard(
              label: 'Total Donations',
              value: '$total',
              icon: Icons.inventory_2_rounded,
              color: AppColors.primary,
            ),
            _StatCard(
              label: 'Active Donations',
              value: '$active',
              icon: Icons.local_shipping_rounded,
              color: AppColors.secondary,
            ),
            _StatCard(
              label: 'Completed',
              value: '$delivered',
              icon: Icons.check_circle_rounded,
              color: AppColors.success,
            ),
            _StatCard(
              label: 'Impact Score',
              value: 'A+',
              icon: Icons.star_rounded,
              color: AppColors.accent,
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.xl),

        Text('Recent Activity', style: AppTextStyles.titleMedium),
        const SizedBox(height: AppSpacing.md),

        if (donations.isEmpty && !isFetching)
          const EmptyState(
            icon: Icons.history_rounded,
            title: 'No activity yet',
            message: 'Your recent donations will appear here.',
          )
        else
          ...donations.take(5).map((d) => _DonationTile(donation: d)),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 24, color: color),
            const Spacer(),
            Text(
              value,
              style: AppTextStyles.headingMedium.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class _DonationTile extends StatelessWidget {
  final DonationModel donation;

  const _DonationTile({required this.donation});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      onTap: () => context.push('/donor/tracking/${donation.id}'),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            _statusIcon(donation.status),
            color: AppColors.primary,
            size: 20,
          ),
        ),
        title: Text(
          donation.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.titleSmall,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${donation.foodTypeLabel} · ${donation.quantityDisplay}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodySmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            StatusBadge(
              status: donation.isAwaitingNgoApproval
                  ? 'Awaiting approval'
                  : donation.status == DonationStatus.pending &&
                        donation.ngoId == null &&
                        donation.selectionMode == 'donor'
                  ? 'Choose another NGO'
                  : _shortStatusLabel(donation.status),
              type: _statusType(donation.status),
            ),
          ],
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          color: AppColors.textHint,
        ),
      ),
    );
  }

  String _shortStatusLabel(DonationStatus status) {
    switch (status) {
      case DonationStatus.pending:
        return 'Pending';
      case DonationStatus.accepted:
        return 'Matched';
      case DonationStatus.delivered:
        return 'Delivered';
      case DonationStatus.rejected:
        return 'Rejected';
      case DonationStatus.expired:
        return 'Expired';
    }
  }

  StatusBadgeType _statusType(DonationStatus s) {
    switch (s) {
      case DonationStatus.pending:
        return StatusBadgeType.warning;
      case DonationStatus.accepted:
        return StatusBadgeType.info;
      case DonationStatus.delivered:
        return StatusBadgeType.success;
      case DonationStatus.rejected:
        return StatusBadgeType.error;
      case DonationStatus.expired:
        return StatusBadgeType.neutral;
    }
  }

  IconData _statusIcon(DonationStatus s) {
    switch (s) {
      case DonationStatus.pending:
        return Icons.access_time_rounded;
      case DonationStatus.accepted:
        return Icons.handshake_rounded;
      case DonationStatus.delivered:
        return Icons.check_circle_rounded;
      case DonationStatus.rejected:
        return Icons.block_rounded;
      case DonationStatus.expired:
        return Icons.timer_off_rounded;
    }
  }
}

class _DonorEmergencyRequestsTab extends StatelessWidget {
  const _DonorEmergencyRequestsTab();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<EmergencyProvider>();
    final requests = provider.donorRequests;
    if (provider.isLoading && requests.isEmpty) {
      return const Center(child: AppLoader());
    }
    if (requests.isEmpty) {
      return EmptyState(
        icon: Icons.volunteer_activism_rounded,
        title: 'No open NGO requests',
        message:
            provider.error ??
            'When an association needs food, its request will appear here.',
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        provider.listenDonorRequests();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      },
      child: ListView.builder(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: requests.length,
        itemBuilder: (context, index) {
          final request = requests[index];
          return _EmergencyRequestTile(request: request);
        },
      ),
    );
  }
}

class _EmergencyRequestTile extends StatelessWidget {
  const _EmergencyRequestTile({required this.request});

  final EmergencyRequestModel request;

  @override
  Widget build(BuildContext context) {
    final hours = request.expiryDate.difference(DateTime.now()).inMinutes;
    final expiryLabel = hours <= 0
        ? 'Expiring soon'
        : 'Expires in ${hours ~/ 60}h ${hours % 60}m';
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.apartment_rounded, color: AppColors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(request.ngoName, style: AppTextStyles.titleSmall),
                ),
                const Icon(Icons.schedule_rounded, size: 16),
                const SizedBox(width: 4),
                Text(expiryLabel, style: AppTextStyles.bodySmall),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${request.foodTypeLabel} · ${request.mealTypeLabel}',
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Needs ${request.remainingQuantity} servings',
              style: AppTextStyles.titleSmall.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (request.ngoAddress.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(request.ngoAddress, style: AppTextStyles.bodySmall),
            ],
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => context.push('/donor/create', extra: request),
                icon: const Icon(Icons.volunteer_activism_rounded),
                label: const Text('Donate to this association'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MyDonationsTab extends StatelessWidget {
  const _MyDonationsTab();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DonationProvider>();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: TextField(
            onChanged: provider.setSearchQuery,
            decoration: InputDecoration(
              hintText: 'Search donations...',
              prefixIcon: const Icon(Icons.search_rounded),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ),
        Expanded(
          child: provider.filteredDonations.isEmpty && !provider.isFetching
              ? const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No results found',
                  message: 'Try adjusting your search query.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  itemCount: provider.filteredDonations.length,
                  itemBuilder: (_, i) =>
                      _DonationTile(donation: provider.filteredDonations[i]),
                ),
        ),
      ],
    );
  }
}
