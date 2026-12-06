import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:tcgp_trading_app/config/app_colors.dart';

/// The quiet mark beside a Supporter's name. Shown only on the player's
/// profile and in the chat header, never in trade match lists or search
/// results (see CONTEXT.md).
class SupporterMark extends StatelessWidget {
  final double size;

  const SupporterMark({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Supporter',
      excludeFromSemantics: true,
      child: Semantics(
        label: 'Supporter',
        child: PhosphorIcon(
          PhosphorIcons.heart(PhosphorIconsStyle.fill),
          size: size,
          color: AppColors.primary,
        ),
      ),
    );
  }
}
