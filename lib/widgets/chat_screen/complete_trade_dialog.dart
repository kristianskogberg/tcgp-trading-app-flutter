import 'package:flutter/material.dart';
import 'package:tcgp_trading_app/chat/trade_completion.dart';
import 'package:tcgp_trading_app/config/app_colors.dart';
import 'package:tcgp_trading_app/utils/languages.dart';
import 'package:tcgp_trading_app/widgets/shared/app_dialog.dart';

/// Confirms marking the player's side of an accepted trade proposal as
/// completed, and offers to remove the sent card from their listings and the
/// received card from their wishlist. Both are ticked by default; one with
/// nothing left to remove is shown disabled.
///
/// [onComplete] does the completion. The dialog stays open with a spinner
/// while it runs, closes when it succeeds and shows an error if it throws.
class CompleteTradeDialog extends StatefulWidget {
  final TradeCompletion completion;
  final String sentCardName;
  final String receivedCardName;
  final Future<void> Function({
    required bool removeListing,
    required bool removeWishlist,
  }) onComplete;

  const CompleteTradeDialog({
    super.key,
    required this.completion,
    required this.sentCardName,
    required this.receivedCardName,
    required this.onComplete,
  });

  @override
  State<CompleteTradeDialog> createState() => _CompleteTradeDialogState();
}

class _CompleteTradeDialogState extends State<CompleteTradeDialog> {
  bool _removeListing = true;
  bool _removeWishlist = true;
  bool _completing = false;
  String? _error;

  Future<void> _complete() async {
    setState(() {
      _completing = true;
      _error = null;
    });
    try {
      await widget.onComplete(
        removeListing: _removeListing && widget.completion.canRemoveListing,
        removeWishlist: _removeWishlist && widget.completion.canRemoveWishlist,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('Failed to complete trade: $e');
      if (!mounted) return;
      setState(() {
        _completing = false;
        _error = "Couldn't complete the trade. Please try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final completion = widget.completion;
    final sentLanguage = languages[completion.sentLanguage];
    return AppDialog<void>(
      title: 'Complete trade',
      cancelText: 'Not yet',
      primaryText: 'Complete',
      primaryLoading: _completing,
      onPrimaryTap: _complete,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Finished the trade in-game? Mark your side as completed.'),
          const SizedBox(height: 8),
          _RemovalRow(
            available: completion.canRemoveListing,
            value: _removeListing && completion.canRemoveListing,
            onChanged: completion.canRemoveListing && !_completing
                ? (v) => setState(() => _removeListing = v)
                : null,
            before: 'Remove ',
            cardName: widget.sentCardName,
            language: sentLanguage,
            after: ' from my listings',
            unavailable: 'No longer in your listings',
          ),
          _RemovalRow(
            available: completion.canRemoveWishlist,
            value: _removeWishlist && completion.canRemoveWishlist,
            onChanged: completion.canRemoveWishlist && !_completing
                ? (v) => setState(() => _removeWishlist = v)
                : null,
            before: 'Remove ',
            cardName: widget.receivedCardName,
            after: ' from my wishlist',
            unavailable: 'No longer on your wishlist',
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Text(error,
                style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
          ],
        ],
      ),
    );
  }
}

class _RemovalRow extends StatelessWidget {
  /// Whether there is anything to remove. A row with nothing says so.
  final bool available;
  final bool value;

  /// Null shows the row disabled.
  final ValueChanged<bool>? onChanged;
  final String before;
  final String cardName;

  /// The card language's name, or null for none or "any language".
  final String? language;
  final String after;

  /// Shown under a row that has nothing to remove.
  final String unavailable;

  const _RemovalRow({
    required this.available,
    required this.value,
    required this.onChanged,
    required this.before,
    required this.cardName,
    this.language,
    required this.after,
    required this.unavailable,
  });

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    final disabled = onChanged == null;
    final textColor = available ? Colors.white : Colors.white38;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: MergeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: disabled ? null : () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Checkbox(
                  value: value,
                  onChanged: disabled ? null : (v) => onChanged(v ?? false),
                  activeColor: AppColors.primary,
                  checkColor: Colors.black,
                  side: BorderSide(
                      color: disabled ? Colors.white24 : Colors.white54,
                      width: 1.5),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: TextStyle(fontSize: 13, color: textColor),
                          children: [
                            TextSpan(text: before),
                            TextSpan(
                              text: cardName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            if (language != null) TextSpan(text: ' ($language)'),
                            TextSpan(text: after),
                          ],
                        ),
                      ),
                      if (!available)
                        Text(
                          unavailable,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white38),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
