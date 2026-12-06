import 'package:tcgp_trading_app/chat/chat_message_content.dart';

class Message {
  final String id;
  final String conversationId;
  final String senderId;
  final ChatMessageContent body;
  final DateTime createdAt;

  const Message({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.body,
    required this.createdAt,
  });

  factory Message.fromJson(Map<String, dynamic> json) => Message(
        id: json['id'] as String,
        conversationId: json['conversation_id'] as String,
        senderId: json['sender_id'] as String,
        body: ChatMessageContent.fromRow(json),
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
            DateTime.now(),
      );
}
