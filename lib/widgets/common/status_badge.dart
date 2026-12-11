import 'package:flutter/material.dart';

import '../../config/theme/app_colors.dart';
import '../../config/theme/app_spacing.dart';
import '../../config/theme/app_text_styles.dart';
import '../../models/donation_model.dart';

enum StatusBadgeType { success, warning, info, error, neutral }

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status, this.type});

  final Object status;
  final StatusBadgeType? type;

  @override
  Widget build(BuildContext context) {
    final colors = _colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 4,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.$1,
        borderRadius: BorderRadius.circular(AppSpacing.radiusFull),
      ),
      child: Text(
        status is DonationStatus
            ? (status as DonationStatus).name
            : status.toString(),
        style: AppTextStyles.caption.copyWith(
          color: colors.$2,
          fontWeight: FontWeight.w600,
          fontSize: 11,
        ),
      ),
    );
  }

  (Color, Color) get _colors {
    if (status is DonationStatus) {
      switch (status as DonationStatus) {
        case DonationStatus.pending:
          return (AppColors.warningLight, AppColors.statusPending);
        case DonationStatus.accepted:
          return (AppColors.infoLight, AppColors.statusAccepted);
        case DonationStatus.delivered:
          return (AppColors.successLight, AppColors.statusDelivered);
        case DonationStatus.rejected:
          return (AppColors.errorLight, AppColors.statusRejected);
        case DonationStatus.expired:
          return (const Color(0xFFF5F5F5), AppColors.statusExpired);
      }
    }
    switch (type ?? StatusBadgeType.neutral) {
      case StatusBadgeType.success:
        return (AppColors.successLight, AppColors.success);
      case StatusBadgeType.warning:
        return (AppColors.warningLight, AppColors.warning);
      case StatusBadgeType.info:
        return (AppColors.infoLight, AppColors.info);
      case StatusBadgeType.error:
        return (AppColors.errorLight, AppColors.error);
      case StatusBadgeType.neutral:
        return (AppColors.surfaceVariant, AppColors.textSecondary);
    }
  }
}
