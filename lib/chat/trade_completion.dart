import 'package:tcgp_trading_app/chat/chat_message_content.dart';
import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/models/message.dart';

/// One player's side of an accepted trade proposal, as they mark it as a
/// Completed trade (see CONTEXT.md): the card they sent, the card they
/// received, and what completing it can tidy in their collection.
class TradeCompletion {
  /// The card this player sent, in the language they sent it. The language is
  /// "any language" when the proposal let the responder send any.
  final String sentCardId;
  final String sentLanguage;
  final String receivedCardId;

  /// Whether the player still lists the sent card in the language they sent
  /// it (in any language if they sent it in "any language"), so completing
  /// can remove that listing and its trade conditions.
  final bool canRemoveListing;

  /// Whether the player still wishlists the received card. Completing removes
  /// the whole wishlist entry, whatever languages it covers: one copy
  /// satisfied it.
  final bool canRemoveWishlist;

  const TradeCompletion._({
    required this.sentCardId,
    required this.sentLanguage,
    required this.receivedCardId,
    required this.canRemoveListing,
    required this.canRemoveWishlist,
  });

  /// [myUserId]'s side of the trade proposal in [proposal], or null if it
  /// isn't an accepted trade proposal: only those can be completed.
  static TradeCompletion? of(
    Message proposal, {
    required String myUserId,
    required Collection collection,
  }) {
    final body = proposal.body;
    if (body is! TradeProposal || body.status != TradeProposalStatus.accepted) {
      return null;
    }
    // The proposer sends the offered card; the responder sends the other.
    final isProposer = proposal.senderId == myUserId;
    final sentCardId = isProposer ? body.offerCardId : body.receiveCardId;
    final sentLanguage = isProposer ? body.offerLanguage : body.receiveLanguage;
    final receivedCardId = isProposer ? body.receiveCardId : body.offerCardId;
    return TradeCompletion._(
      sentCardId: sentCardId,
      sentLanguage: sentLanguage,
      receivedCardId: receivedCardId,
      canRemoveListing:
          collection.isListed(sentCardId, language: sentLanguage),
      canRemoveWishlist: collection.isWishlisted(receivedCardId),
    );
  }
}

/// The trade proposals [userId] has marked as completed in [messages]. A
/// trade completion is always newer than its proposal, so any loaded proposal
/// has its completions loaded too.
Set<String> proposalsCompletedBy(String userId, Iterable<Message> messages) => {
      for (final m in messages)
        if (m.senderId == userId && m.body is TradeCompleted)
          (m.body as TradeCompleted).proposalMessageId,
    };
