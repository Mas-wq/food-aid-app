import 'package:flutter/material.dart';

import '../../config/theme/app_colors.dart';
import '../../config/theme/app_spacing.dart';
import '../../config/theme/app_text_styles.dart';
import '../../models/donation_model.dart';

class StatusTracker extends StatelessWidget {
  const StatusTracker({
    super.key,
    required this.currentStatus,
    this.pendingLabel,
  });

  final DonationStatus currentStatus;
  final String? pendingLabel;

  static const _steps = [
    DonationStatus.pending,
    DonationStatus.accepted,
    DonationStatus.delivered,
  ];

  @override
  Widget build(BuildContext context) {
    if (currentStatus == DonationStatus.expired ||
        currentStatus == DonationStatus.rejected) {
      final expired = currentStatus == DonationStatus.expired;
      return Card(
        child: Padding(
          padding: AppSpacing.cardPadding,
          child: Row(
            children: [
              Icon(
                expired ? Icons.timer_off : Icons.close_rounded,
                color: expired ? AppColors.statusExpired : AppColors.error,
              ),
              const SizedBox(width: AppSpacing.md),
              Text(expired ? 'Donation expired' : 'Donation rejected'),
            ],
          ),
        ),
      );
    }

    final currentIndex = _steps
        .indexOf(currentStatus)
        .clamp(0, _steps.length - 1);
    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Donation Progress', style: AppTextStyles.label),
            AppSpacing.verticalMd,
            for (var index = 0; index < _steps.length; index++)
              Row(
                children: [
                  Icon(
                    index <= currentIndex
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: index <= currentIndex
                        ? AppColors.primary
                        : AppColors.textHint,
                  ),
                  AppSpacing.horizontalMd,
                  Text(
                    _label(_steps[index]),
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: index == currentIndex
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  String _label(DonationStatus status) {
    switch (status) {
      case DonationStatus.pending:
        return pendingLabel ?? 'Waiting for an NGO';
      case DonationStatus.accepted:
        return 'Deliver the food directly to the NGO';
      case DonationStatus.delivered:
        return 'Delivery confirmed with the code';
      case DonationStatus.rejected:
        return 'Rejected';
      case DonationStatus.expired:
        return 'Expired';
    }
  }
}
