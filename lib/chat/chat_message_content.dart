import 'dart:convert';

/// What a chat message says: a text message, a trade proposal, a trade result,
/// a trade completion or a Friend ID share (see "Chat" in CONTEXT.md).
///
/// Stored in the `messages` table as `kind`, plus `content` for text or a
/// `payload` object for the other kinds
/// (supabase/archive/chat_message_kinds.sql and
/// supabase/archive/trade_completions.sql).
/// [fromRow] and [toRow] are the only code that knows those columns.
sealed class ChatMessageContent {
  const ChatMessageContent();

  /// Reads a `messages` row. Anything it does not understand, such as a kind
  /// added by a newer app version, becomes an [UnsupportedMessage].
  factory ChatMessageContent.fromRow(Map<String, dynamic> row) {
    try {
      final payload = _payloadOf(row['payload']);
      return switch (row['kind']) {
        'text' => TextMessage(row['content'] as String),
        'trade_proposal' => TradeProposal(
            offerCardId: payload!['offer_card_id'] as String,
            offerLanguage: payload['offer_language'] as String,
            receiveCardId: payload['receive_card_id'] as String,
            receiveLanguage: payload['receive_language'] as String,
            status: TradeProposalStatus.values.byName(payload['status'] as String),
          ),
        'trade_result' => TradeResult(
            proposalMessageId: payload!['proposal_message_id'] as String,
            outcome: TradeOutcome.values.byName(payload['outcome'] as String),
            offerCardId: payload['offer_card_id'] as String,
            receiveCardId: payload['receive_card_id'] as String,
          ),
        'trade_completed' => TradeCompleted(
            proposalMessageId: payload!['proposal_message_id'] as String,
          ),
        'friend_id' => FriendIdShare(payload!['friend_id'] as String),
        _ => const UnsupportedMessage(),
      };
    } on TypeError {
      return const UnsupportedMessage();
    } on ArgumentError {
      return const UnsupportedMessage();
    } on FormatException {
      return const UnsupportedMessage();
    }
  }

  /// The `kind`, `content` and `payload` columns to insert.
  Map<String, dynamic> toRow();

  static Map<String, dynamic>? _payloadOf(Object? value) => switch (value) {
        null => null,
        String() => jsonDecode(value) as Map<String, dynamic>,
        _ => value as Map<String, dynamic>,
      };
}

class TextMessage extends ChatMessageContent {
  final String text;

  const TextMessage(this.text);

  @override
  Map<String, dynamic> toRow() =>
      {'kind': 'text', 'content': text, 'payload': null};

  @override
  bool operator ==(Object other) => other is TextMessage && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

enum TradeProposalStatus { pending, accepted, denied }

/// The sender offers one card for another, each in a card language. The
/// other player accepts or denies it while it is pending.
class TradeProposal extends ChatMessageContent {
  final String offerCardId;
  final String offerLanguage;
  final String receiveCardId;
  final String receiveLanguage;
  final TradeProposalStatus status;

  const TradeProposal({
    required this.offerCardId,
    required this.offerLanguage,
    required this.receiveCardId,
    required this.receiveLanguage,
    this.status = TradeProposalStatus.pending,
  });

  bool get isPending => status == TradeProposalStatus.pending;

  /// Only an accepted proposal can be marked as a Completed trade.
  bool get isAccepted => status == TradeProposalStatus.accepted;

  @override
  Map<String, dynamic> toRow() => {
        'kind': 'trade_proposal',
        'content': null,
        'payload': {
          'offer_card_id': offerCardId,
          'offer_language': offerLanguage,
          'receive_card_id': receiveCardId,
          'receive_language': receiveLanguage,
          'status': status.name,
        },
      };

  @override
  bool operator ==(Object other) =>
      other is TradeProposal &&
      other.offerCardId == offerCardId &&
      other.offerLanguage == offerLanguage &&
      other.receiveCardId == receiveCardId &&
      other.receiveLanguage == receiveLanguage &&
      other.status == status;

  @override
  int get hashCode => Object.hash(
      offerCardId, offerLanguage, receiveCardId, receiveLanguage, status);
}

enum TradeOutcome { accepted, denied }

/// How the other player answered a trade proposal. Only the server writes
/// these: respond_to_trade_message inserts one, sent by the player who
/// answered. The card IDs are copied from the proposal, as its sender sees it.
class TradeResult extends ChatMessageContent {
  final String proposalMessageId;
  final TradeOutcome outcome;
  final String offerCardId;
  final String receiveCardId;

  const TradeResult({
    required this.proposalMessageId,
    required this.outcome,
    required this.offerCardId,
    required this.receiveCardId,
  });

  @override
  Map<String, dynamic> toRow() => {
        'kind': 'trade_result',
        'content': null,
        'payload': {
          'proposal_message_id': proposalMessageId,
          'outcome': outcome.name,
          'offer_card_id': offerCardId,
          'receive_card_id': receiveCardId,
        },
      };

  @override
  bool operator ==(Object other) =>
      other is TradeResult &&
      other.proposalMessageId == proposalMessageId &&
      other.outcome == outcome &&
      other.offerCardId == offerCardId &&
      other.receiveCardId == receiveCardId;

  @override
  int get hashCode =>
      Object.hash(proposalMessageId, outcome, offerCardId, receiveCardId);
}

/// The sender marked their own side of an accepted trade proposal as
/// completed in the game (a Completed trade). Only the server writes these:
/// complete_trade inserts one, sent by the player who marked it.
class TradeCompleted extends ChatMessageContent {
  final String proposalMessageId;

  const TradeCompleted({required this.proposalMessageId});

  @override
  Map<String, dynamic> toRow() => {
        'kind': 'trade_completed',
        'content': null,
        'payload': {'proposal_message_id': proposalMessageId},
      };

  @override
  bool operator ==(Object other) =>
      other is TradeCompleted && other.proposalMessageId == proposalMessageId;

  @override
  int get hashCode => proposalMessageId.hashCode;
}

/// The sender shares their in-game Friend ID. Their player name comes from
/// the sender, not the message.
class FriendIdShare extends ChatMessageContent {
  final String friendId;

  const FriendIdShare(this.friendId);

  @override
  Map<String, dynamic> toRow() => {
        'kind': 'friend_id',
        'content': null,
        'payload': {'friend_id': friendId},
      };

  @override
  bool operator ==(Object other) =>
      other is FriendIdShare && other.friendId == friendId;

  @override
  int get hashCode => friendId.hashCode;
}

/// A message this app version can't read. It is shown, never sent.
class UnsupportedMessage extends ChatMessageContent {
  const UnsupportedMessage();

  @override
  Map<String, dynamic> toRow() =>
      throw StateError('An unsupported message cannot be sent');

  @override
  bool operator ==(Object other) => other is UnsupportedMessage;

  @override
  int get hashCode => 0;
}
