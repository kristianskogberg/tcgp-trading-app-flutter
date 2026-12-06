# TCGP Trading

Players of Pokemon TCG Pocket record which cards they want and which they can give away, find other players to trade with, and coordinate the trade before finishing it in-game.

## Language

### Collection

**Collection**:
Everything one user has declared about cards: their wishlist entries, their listings, and the trade conditions on those listings. A card is either a wishlist entry or a listing in a collection, never both.
_Avoid_: user cards, inventory

**Wishlist entry**:
A card the user wants to receive, in either any language or one or more specific languages.
_Avoid_: want, wanted card

**Listing**:
A card the user offers to trade away, in exactly one specific language.
_Avoid_: owned card, have, offer

**Trade condition**:
A card (in any language or specific languages) that the owner of a listing will accept in exchange for it. A listing with no trade conditions accepts any card the matching rules allow.
_Avoid_: accepted card, requirement

**Card language**:
The in-game language edition of a card. "Any language" is a wildcard that matches every specific language and is never combined with specific languages.
_Avoid_: locale, region

**Collection draft**:
A user's unsaved edits to their collection. It applies the collection rules as the user edits, correcting choices that would break one, and is saved as the desired state of each changed card in one atomic save.
_Avoid_: pending edits

**Preferred language**:
The specific card language a user lists cards in unless they choose another.
_Avoid_: default language, main language

### Trading

**Trade match**:
Another player the user could trade with: the user sends one card and receives another, each in a card language (the sent card may be in any language when the other player accepts any). The other player's collection always allows the swap (their listing, their wishlist entry, their trade conditions); the user's own collection may not yet.
_Avoid_: trade option, match card

**Perfect match**:
A trade match the user's own collection also allows: they list the card they send and wishlist the card they receive.
_Avoid_: full match

**Partial match**:
A trade match the user's own collection does not fully allow yet: they have not listed the card they send, or not wishlisted the card they receive.
_Avoid_: imperfect match, weak match

**Direction**:
Which side of a trade match the viewed card is on: **receiving** (the user would receive it) or **sending** (the user would send it).
_Avoid_: want tab, have tab, listing tab

### Chat

**Trade proposal**:
A chat message offering one card for another, each in a card language, usually sent from a trade match. The other player accepts or denies it while it is pending; it can be answered only once.
_Avoid_: trade message, TRADE message, trade request

**Trade result**:
The chat message that records how the other player answered a trade proposal: accepted or denied. Only the server posts it, as sent by the player who answered.
_Avoid_: trade confirmation, TRADERESULT

**Completed trade**:
An accepted trade proposal that a player has marked as done after finishing the trade in-game. Each player marks only their own side, once, and it counts as a completed trade for that player as soon as they mark it; the other player doesn't have to. Marking it can also remove the card they sent from their listings and the whole wishlist entry of the card they received. The chat shows it as a trade completion message, posted only by the server.
_Avoid_: confirmed trade, finished trade, trade confirmation

**Friend ID share**:
A chat message carrying the sender's in-game Friend ID, so the other player can add them as a friend before trading.
_Avoid_: friend ID message, FRIENDID

### Supporting

**Supporter**:
A player who supports the app, which unlocks the supporter perks and shows the supporter mark on their profile and in the chat header, never in trade match lists or search results. A player is a Supporter from one source, the first one they got: a **purchase** of the supporter unlock, the **beta reward**, or the **launch offer** (the first 100 players to complete a trade within 7 days of launch). Only the server grants it. It is lost only when a purchase is refunded.
_Avoid_: premium, pro, subscriber, donor
