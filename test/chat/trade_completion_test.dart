import 'package:flutter_test/flutter_test.dart';
import 'package:tcgp_trading_app/chat/chat_message_content.dart';
import 'package:tcgp_trading_app/chat/trade_completion.dart';
import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/models/message.dart';

const _proposer = 'ash';
const _responder = 'misty';

Message _proposal({
  TradeProposalStatus status = TradeProposalStatus.accepted,
  String offerLanguage = 'JPN',
  String receiveLanguage = 'FRA',
}) =>
    Message(
      id: 'proposal-1',
      conversationId: 'c1',
      senderId: _proposer,
      body: TradeProposal(
        offerCardId: 'A1-001',
        offerLanguage: offerLanguage,
        receiveCardId: 'A1-002',
        receiveLanguage: receiveLanguage,
        status: status,
      ),
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  test('the proposer sends the offered card and receives the other', () {
    final completion =
        TradeCompletion.of(_proposal(), myUserId: _proposer, collection: Collection())!;

    expect(completion.sentCardId, 'A1-001');
    expect(completion.sentLanguage, 'JPN');
    expect(completion.receivedCardId, 'A1-002');
  });

  test('the responder sends the requested card and receives the offered one',
      () {
    final completion = TradeCompletion.of(_proposal(),
        myUserId: _responder, collection: Collection())!;

    expect(completion.sentCardId, 'A1-002');
    expect(completion.sentLanguage, 'FRA');
    expect(completion.receivedCardId, 'A1-001');
  });

  for (final status in [
    TradeProposalStatus.pending,
    TradeProposalStatus.denied,
  ]) {
    test('a ${status.name} proposal cannot be completed', () {
      for (final me in [_proposer, _responder]) {
        expect(
          TradeCompletion.of(_proposal(status: status),
              myUserId: me, collection: Collection()),
          isNull,
        );
      }
    });
  }

  group('the listing of the sent card can be removed', () {
    bool canRemoveListing(Collection collection,
            {String me = _proposer, String receiveLanguage = 'FRA'}) =>
        TradeCompletion.of(_proposal(receiveLanguage: receiveLanguage),
                myUserId: me, collection: collection)!
            .canRemoveListing;

    test('when it is listed in the language it was sent in', () {
      expect(
        canRemoveListing(Collection(
            listings: [Listing(cardId: 'A1-001', language: 'JPN')])),
        isTrue,
      );
    });

    test('not when it is no longer listed', () {
      expect(canRemoveListing(Collection()), isFalse);
    });

    test('not when it is listed in another language', () {
      expect(
        canRemoveListing(Collection(
            listings: [Listing(cardId: 'A1-001', language: 'ENG')])),
        isFalse,
      );
    });

    test('not when it is a wishlist entry instead', () {
      expect(
        canRemoveListing(Collection(wishlist: [
          WishlistEntry(cardId: 'A1-001', languages: {'JPN'})
        ])),
        isFalse,
      );
    });

    test('in whatever language when it was sent in any language', () {
      expect(
        canRemoveListing(
          Collection(listings: [Listing(cardId: 'A1-002', language: 'KOR')]),
          me: _responder,
          receiveLanguage: anyLanguage,
        ),
        isTrue,
      );
    });
  });

  group('the wishlist entry of the received card can be removed', () {
    bool canRemoveWishlist(Collection collection) =>
        TradeCompletion.of(_proposal(),
                myUserId: _proposer, collection: collection)!
            .canRemoveWishlist;

    test('whatever languages it covers, since one copy satisfied it', () {
      for (final languages in [
        {'FRA'},
        {'ENG', 'KOR'},
        {anyLanguage},
      ]) {
        expect(
          canRemoveWishlist(Collection(wishlist: [
            WishlistEntry(cardId: 'A1-002', languages: languages)
          ])),
          isTrue,
          reason: '$languages',
        );
      }
    });

    test('not when it is no longer wishlisted', () {
      expect(canRemoveWishlist(Collection()), isFalse);
    });

    test('not when it is a listing instead', () {
      expect(
        canRemoveWishlist(Collection(
            listings: [Listing(cardId: 'A1-002', language: 'FRA')])),
        isFalse,
      );
    });
  });

  test('a player has completed the proposals they marked, not the other', () {
    Message completed(String id, String by, String proposalId) => Message(
          id: id,
          conversationId: 'c1',
          senderId: by,
          body: TradeCompleted(proposalMessageId: proposalId),
          createdAt: DateTime(2026, 12, 2),
        );
    final messages = [
      completed('m3', _responder, 'proposal-2'),
      completed('m2', _proposer, 'proposal-1'),
      _proposal(),
    ];

    expect(proposalsCompletedBy(_proposer, messages), {'proposal-1'});
    expect(proposalsCompletedBy(_responder, messages), {'proposal-2'});
    expect(proposalsCompletedBy('brock', messages), isEmpty);
  });
}
