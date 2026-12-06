import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tcgp_trading_app/chat/chat_message_content.dart';
import 'package:tcgp_trading_app/models/message.dart';
import 'package:tcgp_trading_app/utils/async_utils.dart';
import 'package:safe_text/safe_text.dart';

class ChatService {
  static final ChatService _instance = ChatService._internal();
  factory ChatService() => _instance;
  ChatService._internal();

  final SupabaseClient _client = Supabase.instance.client;

  Future<String> getOrCreateConversation(String otherUserId) async {
    final result = await withTimeout(_client.rpc(
      'get_or_create_conversation',
      params: {'p_other_user_id': otherUserId},
    ));
    if (result is! String) {
      throw StateError('Unexpected result from get_or_create_conversation');
    }
    return result;
  }

  Future<List<Message>> getMessages(
    String conversationId, {
    int limit = 30,
    DateTime? before,
  }) async {
    var query =
        _client.from('messages').select().eq('conversation_id', conversationId);

    if (before != null) {
      query = query.lt('created_at', before.toIso8601String());
    }

    final rows = await withTimeout(
        query.order('created_at', ascending: false).limit(limit));
    return (rows as List)
        .map((r) => Message.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  /// Sends [content] as the current user. Text is trimmed and must be 1-100
  /// characters with no inappropriate language. The database updates the
  /// conversation's last message and unread count.
  Future<Message> send(String conversationId, ChatMessageContent content) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw const AuthException('Not authenticated');
    if (content is TextMessage) {
      final trimmed = content.text.trim();
      if (trimmed.isEmpty) throw Exception('Message cannot be empty');
      if (trimmed.length > 100) throw Exception('Message too long');
      if (await SafeTextFilter.containsBadWord(text: trimmed)) {
        throw Exception(
            'Message contains inappropriate language. Please rephrase.');
      }
      content = TextMessage(trimmed);
    }

    final row = await withTimeout(_client
        .from('messages')
        .insert({
          'conversation_id': conversationId,
          'sender_id': userId,
          ...content.toRow(),
        })
        .select()
        .single());
    return Message.fromJson(row);
  }

  /// Answers the trade proposal in [proposalMessageId]. The server marks it
  /// accepted or denied and posts the trade result in one transaction;
  /// returns both messages.
  Future<({Message proposal, Message result})> respondToTradeProposal(
    String proposalMessageId,
    TradeOutcome outcome,
  ) async {
    final response = await withTimeout(_client.rpc(
      'respond_to_trade_message',
      params: {
        'p_message_id': proposalMessageId,
        'p_outcome': outcome.name,
      },
    ));
    final rows = response as Map<String, dynamic>;
    return (
      proposal: Message.fromJson(rows['proposal'] as Map<String, dynamic>),
      result: Message.fromJson(rows['result'] as Map<String, dynamic>),
    );
  }

  /// Marks the current user's side of the accepted trade proposal in
  /// [proposalMessageId] as completed. In one transaction the server records
  /// the Completed trade, removes the listing of the card they sent and the
  /// wishlist entry of the card they received if asked and still there, and
  /// posts the trade completion, which it returns.
  Future<Message> completeTrade(
    String proposalMessageId, {
    required bool removeListing,
    required bool removeWishlist,
  }) async {
    final row = await withTimeout(_client.rpc(
      'complete_trade',
      params: {
        'p_message_id': proposalMessageId,
        'p_remove_listing': removeListing,
        'p_remove_wishlist': removeWishlist,
      },
    ));
    return Message.fromJson(row as Map<String, dynamic>);
  }

  RealtimeChannel subscribeToMessages(
    String conversationId,
    void Function(Message message) onMessage, {
    void Function(Message message)? onUpdate,
  }) {
    return _client
        .channel('messages:$conversationId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) {
            final msg = Message.fromJson(payload.newRecord);
            onMessage(msg);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) {
            if (onUpdate != null) {
              final msg = Message.fromJson(payload.newRecord);
              onUpdate(msg);
            }
          },
        )
        .subscribe();
  }

  Future<List<Map<String, dynamic>>> getConversations() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw const AuthException('Not authenticated');
    final rows = await withTimeout(_client
        .from('conversations')
        .select(
            'id, user_a, user_b, last_message_at, last_message_text, unread_count_a, unread_count_b')
        .or('user_a.eq.$userId,user_b.eq.$userId')
        .order('last_message_at', ascending: false, nullsFirst: false)
        .limit(100));

    // Collect other-user IDs to fetch their profile names
    final otherUserIds = (rows as List).map((r) {
      final row = r as Map<String, dynamic>;
      return row['user_a'] == userId ? row['user_b'] : row['user_a'];
    }).toSet();

    if (otherUserIds.isEmpty) return [];

    final profiles = await withTimeout(_client
        .from('profiles')
        .select('user_id, player_name, icon')
        .inFilter('user_id', otherUserIds.toList())
        .limit(100));

    final profileMap = <String, Map<String, dynamic>>{};
    for (final p in profiles) {
      profileMap[p['user_id'] as String] = p;
    }

    final result = <Map<String, dynamic>>[];
    for (final r in rows) {
      final isUserA = r['user_a'] == userId;
      final otherUserId = isUserA ? r['user_b'] : r['user_a'];
      final profile = profileMap[otherUserId];
      final unreadCount =
          (isUserA ? r['unread_count_a'] : r['unread_count_b']) as int? ?? 0;
      result.add({
        ...r,
        'other_user_id': otherUserId,
        'other_player_name':
            profile?['player_name'] as String? ?? 'Deleted user',
        'other_icon': profile?['icon'] as String?,
        'unread_count': unreadCount,
      });
    }
    return result;
  }

  Future<void> markConversationAsRead(String conversationId) async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw const AuthException('Not authenticated');
    final row = await withTimeout(_client
        .from('conversations')
        .select('user_a')
        .eq('id', conversationId)
        .single());

    final isUserA = row['user_a'] == userId;
    await withTimeout(_client.from('conversations').update({
      if (isUserA) 'unread_count_a': 0 else 'unread_count_b': 0,
    }).eq('id', conversationId));
  }

  Future<int> getTotalUnreadCount() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw const AuthException('Not authenticated');
    final rows = await withTimeout(_client
        .from('conversations')
        .select('user_a, unread_count_a, unread_count_b')
        .or('user_a.eq.$userId,user_b.eq.$userId'));

    int total = 0;
    for (final row in rows) {
      final isUserA = row['user_a'] == userId;
      total += (isUserA ? row['unread_count_a'] : row['unread_count_b']) as int;
    }
    return total;
  }

  RealtimeChannel subscribeToNewMessages(
    void Function() onNewMessage,
  ) {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw const AuthException('Not authenticated');
    return _client
        .channel('all_messages:$userId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            // Only react to messages from other users
            if (payload.newRecord['sender_id'] != userId) {
              onNewMessage();
            }
          },
        )
        .subscribe();
  }

  void unsubscribe(RealtimeChannel channel) {
    _client.removeChannel(channel);
  }
}
