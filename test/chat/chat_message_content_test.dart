import 'package:flutter_test/flutter_test.dart';
import 'package:tcgp_trading_app/chat/chat_message_content.dart';

void main() {
  group('toRow writes the messages columns', () {
    test('text goes in content, with no payload', () {
      expect(const TextMessage('Hi!').toRow(), {
        'kind': 'text',
        'content': 'Hi!',
        'payload': null,
      });
    });

    test('a trade proposal starts pending', () {
      expect(
        const TradeProposal(
          offerCardId: 'A1-001',
          offerLanguage: 'JPN',
          receiveCardId: 'A1-002',
          receiveLanguage: 'ANY',
        ).toRow(),
        {
          'kind': 'trade_proposal',
          'content': null,
          'payload': {
            'offer_card_id': 'A1-001',
            'offer_language': 'JPN',
            'receive_card_id': 'A1-002',
            'receive_language': 'ANY',
            'status': 'pending',
          },
        },
      );
    });

    test('a Friend ID share holds only the friend ID', () {
      expect(const FriendIdShare('123456789012').toRow(), {
        'kind': 'friend_id',
        'content': null,
        'payload': {'friend_id': '123456789012'},
      });
    });
  });

  group('fromRow reads back what toRow wrote', () {
    const contents = <ChatMessageContent>[
      TextMessage('Thanks for the trade: see you!'),
      TradeProposal(
        offerCardId: 'A1-001',
        offerLanguage: 'JPN',
        receiveCardId: 'A1-002',
        receiveLanguage: 'FRA',
        status: TradeProposalStatus.accepted,
      ),
      TradeResult(
        proposalMessageId: 'msg-1',
        outcome: TradeOutcome.denied,
        offerCardId: 'A1-001',
        receiveCardId: 'A1-002',
      ),
      FriendIdShare('123456789012'),
      TradeCompleted(proposalMessageId: 'msg-1'),
    ];

    for (final content in contents) {
      test('${content.runtimeType}', () {
        expect(ChatMessageContent.fromRow(content.toRow()), content);
      });
    }
  });

  test('fromRow reads a trade result written by the respond RPC', () {
    expect(
      ChatMessageContent.fromRow({
        'kind': 'trade_result',
        'content': null,
        'payload': {
          'proposal_message_id': 'msg-1',
          'outcome': 'accepted',
          'offer_card_id': 'A1-001',
          'receive_card_id': 'A1-002',
        },
      }),
      const TradeResult(
        proposalMessageId: 'msg-1',
        outcome: TradeOutcome.accepted,
        offerCardId: 'A1-001',
        receiveCardId: 'A1-002',
      ),
    );
  });

  test('fromRow reads a trade completion written by the complete RPC', () {
    expect(
      ChatMessageContent.fromRow({
        'kind': 'trade_completed',
        'content': null,
        'payload': {'proposal_message_id': 'msg-1'},
      }),
      const TradeCompleted(proposalMessageId: 'msg-1'),
    );
  });

  test('fromRow accepts a payload still encoded as a JSON string', () {
    expect(
      ChatMessageContent.fromRow({
        'kind': 'friend_id',
        'payload': '{"friend_id": "123456789012"}',
      }),
      const FriendIdShare('123456789012'),
    );
  });

  group('fromRow reads anything it does not understand as unsupported', () {
    final rows = <String, Map<String, dynamic>>{
      'an unknown kind': {'kind': 'sticker', 'payload': {}},
      'a missing kind': {'content': 'TRADE:A1-001:JPN:A1-002:FRA:pending'},
      'a text with no content': {'kind': 'text', 'content': null},
      'a trade proposal missing a field': {
        'kind': 'trade_proposal',
        'payload': {
          'offer_card_id': 'A1-001',
          'offer_language': 'JPN',
          'receive_card_id': 'A1-002',
          'status': 'pending',
        },
      },
      'a trade proposal with an unknown status': {
        'kind': 'trade_proposal',
        'payload': {
          'offer_card_id': 'A1-001',
          'offer_language': 'JPN',
          'receive_card_id': 'A1-002',
          'receive_language': 'FRA',
          'status': 'expired',
        },
      },
      'a trade result with an unknown outcome': {
        'kind': 'trade_result',
        'payload': {
          'proposal_message_id': 'msg-1',
          'outcome': 'pending',
          'offer_card_id': 'A1-001',
          'receive_card_id': 'A1-002',
        },
      },
      'a trade completion missing its proposal': {
        'kind': 'trade_completed',
        'payload': <String, dynamic>{},
      },
      'a Friend ID share with a number instead of a string': {
        'kind': 'friend_id',
        'payload': {'friend_id': 123456789012},
      },
      'a payload that is not JSON': {
        'kind': 'friend_id',
        'payload': 'FRIENDID:Ash:123456789012',
      },
    };

    rows.forEach((name, row) {
      test(name, () {
        expect(ChatMessageContent.fromRow(row), isA<UnsupportedMessage>());
      });
    });
  });

  test('an unsupported message cannot be sent', () {
    expect(() => const UnsupportedMessage().toRow(), throwsStateError);
  });

  test('only a pending trade proposal can be answered', () {
    const proposal = TradeProposal(
      offerCardId: 'A1-001',
      offerLanguage: 'JPN',
      receiveCardId: 'A1-002',
      receiveLanguage: 'FRA',
    );
    expect(proposal.isPending, isTrue);
    expect(
      const TradeProposal(
        offerCardId: 'A1-001',
        offerLanguage: 'JPN',
        receiveCardId: 'A1-002',
        receiveLanguage: 'FRA',
        status: TradeProposalStatus.denied,
      ).isPending,
      isFalse,
    );
  });

  test('only an accepted trade proposal can be completed', () {
    TradeProposal withStatus(TradeProposalStatus status) => TradeProposal(
          offerCardId: 'A1-001',
          offerLanguage: 'JPN',
          receiveCardId: 'A1-002',
          receiveLanguage: 'FRA',
          status: status,
        );
    expect(withStatus(TradeProposalStatus.accepted).isAccepted, isTrue);
    expect(withStatus(TradeProposalStatus.pending).isAccepted, isFalse);
    expect(withStatus(TradeProposalStatus.denied).isAccepted, isFalse);
  });
}
