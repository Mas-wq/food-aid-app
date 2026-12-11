import 'package:flutter/material.dart';
import '../../config/theme/app_colors.dart';

class AppBackground extends StatelessWidget {
  final List<Widget>? children;
  final Widget? child;

  const AppBackground({super.key, this.children, this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.backgroundWarm,
            AppColors.background,
            AppColors.mint,
          ],
        ),
      ),
      child: Stack(children: [?child, ...?children]),
    );
  }
}
