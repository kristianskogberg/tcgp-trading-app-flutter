import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:tcgp_trading_app/config/app_colors.dart';
import 'package:tcgp_trading_app/models/card.dart';
import 'package:tcgp_trading_app/utils/constants.dart';

/// "<player> marked the trade as completed", for a trade completion.
class ChatTradeCompletedBubble extends StatelessWidget {
  final String actorPlayerName;
  final bool isMine;

  /// The cards of the completed proposal, as its sender offered them, or null
  /// if the proposal isn't loaded.
  final PocketCard? offerCard;
  final PocketCard? receiveCard;

  const ChatTradeCompletedBubble({
    super.key,
    required this.actorPlayerName,
    required this.isMine,
    this.offerCard,
    this.receiveCard,
  });

  @override
  Widget build(BuildContext context) {
    final actor = isMine ? 'You' : actorPlayerName;
    final offerCard = this.offerCard;
    final receiveCard = this.receiveCard;

    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(
            horizontal: ChatConstants.messageMarginHorizontal,
            vertical: ChatConstants.messageMarginVertical),
        padding: const EdgeInsets.all(ChatConstants.messagePadding),
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PhosphorIcon(
                  PhosphorIcons.sealCheck(PhosphorIconsStyle.fill),
                  color: AppColors.primary,
                  size: 14,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '$actor marked the trade as completed',
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (offerCard != null && receiveCard != null) ...[
              const SizedBox(height: 2),
              Text(
                '${offerCard.name} for ${receiveCard.name}',
                style: const TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
