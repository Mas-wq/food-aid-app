import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';

import '../../config/theme/app_colors.dart';
import '../../config/theme/app_spacing.dart';
import '../../config/theme/app_text_styles.dart';
import '../../models/donation_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../../services/location_service.dart';
import '../../widgets/animations/fade_slide_transition.dart';
import '../../widgets/common/app_app_bar.dart';
import '../../widgets/dashboard/status_tracker.dart';
import '../../widgets/skeleton/skeleton_loader.dart';

class DonationTrackingScreen extends StatefulWidget {
  final String donationId;
  const DonationTrackingScreen({super.key, required this.donationId});

  @override
  State<DonationTrackingScreen> createState() => _DonationTrackingScreenState();
}

class _DonationTrackingScreenState extends State<DonationTrackingScreen> {
  final _codeController = TextEditingController();
  late final Stream<DonationModel> _donationStream;
  bool _codeRequested = false;
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    _donationStream = context.read<ApiService>().getDonationStream(
      widget.donationId,
    );
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<ApiService>();
    final isDonor = context.watch<AuthProvider>().role?.name == 'donor';
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const AppAppBar(title: 'Donation Tracking'),
      body: StreamBuilder<DonationModel>(
        stream: _donationStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return Padding(
              padding: AppSpacing.screenPadding,
              child: const SkeletonList(itemCount: 3),
            );
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Text(snapshot.error?.toString() ?? 'Donation not found'),
            );
          }
          final donation = snapshot.data!;
          final canConfirm =
              isDonor && donation.status == DonationStatus.accepted;
          final canReassign =
              isDonor &&
              donation.status == DonationStatus.pending &&
              donation.ngoId == null &&
              donation.selectionMode == 'donor';
          return SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: FadeSlideTransition(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Card(
                    child: Padding(
                      padding: AppSpacing.cardPadding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(donation.title, style: AppTextStyles.subheading),
                          AppSpacing.verticalSm,
                          Text(
                            donation.description,
                            style: AppTextStyles.bodySmall,
                          ),
                          AppSpacing.verticalMd,
                          _infoRow(
                            Icons.restaurant_rounded,
                            donation.foodTypeLabel,
                          ),
                          AppSpacing.verticalSm,
                          _infoRow(
                            Icons.inventory_2_outlined,
                            donation.quantityDisplay,
                          ),
                          AppSpacing.verticalSm,
                          _infoRow(
                            Icons.location_on_outlined,
                            donation.pickupAddress,
                          ),
                          if (donation.deliveryAddress?.isNotEmpty == true) ...[
                            AppSpacing.verticalSm,
                            _infoRow(
                              Icons.place_outlined,
                              'Deliver directly to ${donation.ngoName ?? 'the matched NGO'} · ${donation.deliveryAddress}',
                            ),
                          ],
                          if (donation.deliveryAt != null) ...[
                            AppSpacing.verticalSm,
                            _infoRow(
                              Icons.event_available_outlined,
                              'Planned delivery · ' +
                                  DateFormat(
                                    'MMM d, yyyy · h:mm a',
                                  ).format(donation.deliveryAt!),
                            ),
                          ],
                          AppSpacing.verticalSm,
                          _infoRow(
                            Icons.calendar_today_outlined,
                            DateFormat(
                              'MMM d, yyyy · h:mm a',
                            ).format(donation.createdAt),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AppSpacing.verticalMd,
                  StatusTracker(
                    currentStatus: donation.status,
                    pendingLabel: donation.ngoId != null
                        ? 'Waiting for the selected NGO to approve'
                        : donation.selectionMode == 'system'
                        ? 'System is looking for a suitable NGO'
                        : 'Choose another NGO for this donation',
                  ),
                  if (canReassign) ...[
                    AppSpacing.verticalMd,
                    Card(
                      child: Padding(
                        padding: AppSpacing.cardPadding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Choose another NGO',
                              style: AppTextStyles.subheading,
                            ),
                            AppSpacing.verticalSm,
                            const Text(
                              'The previous NGO declined this donation. Choose another approved association to send this same donation for approval.',
                            ),
                            AppSpacing.verticalMd,
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _isWorking
                                    ? null
                                    : () => _chooseAnotherNgo(api, donation),
                                icon: const Icon(Icons.apartment_outlined),
                                label: const Text('Choose NGO'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  if (donation.isAwaitingNgoApproval) ...[
                    AppSpacing.verticalMd,
                    Card(
                      child: Padding(
                        padding: AppSpacing.cardPadding,
                        child: Text(
                          'Your offer is with ' +
                              (donation.ngoName ?? 'the selected NGO') +
                              '. The NGO must approve it before you deliver the food.',
                          style: AppTextStyles.bodyMedium,
                        ),
                      ),
                    ),
                  ],
                  if (canConfirm) ...[
                    AppSpacing.verticalMd,
                    Card(
                      child: Padding(
                        padding: AppSpacing.cardPadding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Confirm delivery',
                              style: AppTextStyles.subheading,
                            ),
                            AppSpacing.verticalSm,
                            const Text(
                              'After you hand the food to the NGO, tap “Arrived”. A 6 digit code appears in that NGO account’s virtual SMS inbox. Ask them for the code and enter it here.',
                            ),
                            AppSpacing.verticalMd,
                            if (_codeRequested) ...[
                              TextField(
                                controller: _codeController,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                decoration: const InputDecoration(
                                  labelText: 'Code from the NGO',
                                  prefixIcon: Icon(Icons.lock_outline),
                                  counterText: '',
                                ),
                              ),
                              AppSpacing.verticalSm,
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _isWorking
                                      ? null
                                      : () => _verifyCode(api),
                                  icon: const Icon(Icons.verified_outlined),
                                  label: Text(
                                    _isWorking
                                        ? 'Checking…'
                                        : 'Confirm delivery',
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _isWorking
                                    ? null
                                    : () => _requestCode(api, forceNew: true),
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Request a new code'),
                              ),
                              AppSpacing.verticalSm,
                              const Text(
                                'The code expires in 5 minutes. You have up to 5 attempts.',
                              ),
                            ] else
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _isWorking
                                      ? null
                                      : () => _requestCode(api),
                                  icon: const Icon(Icons.check_circle_outline),
                                  label: Text(
                                    _isWorking
                                        ? 'Sending…'
                                        : 'Arrived · request code',
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _chooseAnotherNgo(ApiService api, DonationModel donation) async {
    try {
      final donorLocation = context.read<AuthProvider>().user?.location;
      final locations = LocationService();
      final ngos =
          (await api.getApprovedNgos().first)
              .where((ngo) => !donation.rejectedNgoIds.contains(ngo.uid))
              .toList()
            ..sort((a, b) {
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
      if (!mounted) return;
      if (ngos.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No other approved NGOs are available right now.'),
          ),
        );
        return;
      }
      final selected = await showModalBottomSheet<UserModel>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.65,
            child: Column(
              children: [
                Padding(
                  padding: AppSpacing.cardPadding,
                  child: Text(
                    'Choose an approved NGO',
                    style: AppTextStyles.titleMedium,
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: ngos.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 72),
                    itemBuilder: (context, index) {
                      final ngo = ngos[index];
                      final distance =
                          donorLocation == null || ngo.location == null
                          ? null
                          : locations.distanceBetween(
                              donorLocation,
                              ngo.location!,
                            );
                      final address = ngo.address?.trim() ?? '';
                      final distanceText = distance == null
                          ? 'Distance unavailable'
                          : distance.toStringAsFixed(1) + ' km away';
                      return ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.apartment_rounded),
                        ),
                        title: Text(_ngoName(ngo)),
                        subtitle: Text(
                          [
                            address,
                            distanceText,
                          ].where((value) => value.isNotEmpty).join(' · '),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(sheetContext).pop(ngo),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;

      setState(() => _isWorking = true);
      await api.reassignDonation(donation.id, selected.uid);
      if (!mounted) return;
      setState(() => _isWorking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Donation sent to ' + _ngoName(selected) + '.')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _isWorking = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  String _ngoName(UserModel ngo) =>
      ngo.organizationName?.trim().isNotEmpty == true
      ? ngo.organizationName!.trim()
      : ngo.name;

  Future<void> _requestCode(ApiService api, {bool forceNew = false}) async {
    setState(() => _isWorking = true);
    try {
      final result = await api.requestDeliveryCode(
        widget.donationId,
        forceNew: forceNew,
      );
      if (!mounted) return;
      setState(() {
        _codeRequested = true;
        _isWorking = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (result['message'] ??
                    'A demo SMS was placed in the NGO virtual inbox.')
                .toString(),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _isWorking = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _verifyCode(ApiService api) async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter the 6 digit code given by the NGO.'),
        ),
      );
      return;
    }
    setState(() => _isWorking = true);
    try {
      final result = await api.verifyDeliveryCode(widget.donationId, code);
      if (!mounted) return;
      setState(() => _isWorking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (result['message'] ?? 'Delivery confirmed.').toString(),
          ),
        ),
      );
      if (result['verified'] == true) {
        setState(() {
          _codeRequested = false;
          _codeController.clear();
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _isWorking = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Widget _infoRow(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.textSecondary),
        AppSpacing.horizontalSm,
        Expanded(child: Text(text, style: AppTextStyles.bodySmall)),
      ],
    );
  }
}
