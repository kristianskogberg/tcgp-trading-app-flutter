import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tcgp_trading_app/chat/chat_message_content.dart';
import 'package:tcgp_trading_app/chat/trade_completion.dart';
import 'package:tcgp_trading_app/collection/collection_store.dart';
import 'package:tcgp_trading_app/config/app_colors.dart';
import 'package:tcgp_trading_app/models/card.dart';
import 'package:tcgp_trading_app/models/message.dart';
import 'package:tcgp_trading_app/trading/trade_match.dart';
import 'package:tcgp_trading_app/auth/profile_service.dart';
import 'package:tcgp_trading_app/services/card_service.dart';
import 'package:tcgp_trading_app/services/chat_service.dart';
import 'package:tcgp_trading_app/services/notification_service.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_app_bar.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_input_bar.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_message_area.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_text_bubble.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_trade_bubble.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_friend_id_bubble.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_trade_result_bubble.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_trade_completed_bubble.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/complete_trade_dialog.dart';
import 'package:tcgp_trading_app/widgets/chat_screen/chat_next_steps_bubble.dart';
import 'package:tcgp_trading_app/widgets/shared/app_dialog.dart';
import 'package:tcgp_trading_app/utils/constants.dart';
import 'package:tcgp_trading_app/screens/profile_screen.dart';

class ChatScreen extends StatefulWidget {
  /// The trade match the chat was opened from; its trade proposal is sent
  /// when the chat opens.
  final TradeMatch? tradeMatch;

  // For opening from conversations list (no TradeMatch needed)
  final String? conversationId;
  final String? otherUserId;
  final String? otherPlayerName;
  final String? otherIcon;

  const ChatScreen.forTradeMatch(TradeMatch this.tradeMatch, {super.key})
      : conversationId = null,
        otherUserId = null,
        otherPlayerName = null,
        otherIcon = null;

  const ChatScreen.fromConversation({
    super.key,
    required String this.conversationId,
    required String this.otherUserId,
    required String this.otherPlayerName,
    this.otherIcon,
  }) : tradeMatch = null;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _chatService = ChatService();
  final _textController = TextEditingController();
  final _scrollController = ScrollController();

  String? _conversationId;
  List<Message> _messages = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  RealtimeChannel? _channel;
  String? _error;
  final Set<String> _processingTradeIds = {};
  bool _sendingProposal = false;

  /// True from tapping Complete trade until its dialog closes, so a second
  /// tap doesn't open another dialog. Not shown: the button stays as it is.
  bool _completeTradeDialogOpen = false;

  /// The trade proposals the user has marked as completed, from [_messages].
  /// Recomputed on every build.
  Set<String> _proposalsICompleted = const {};

  Map<String, PocketCard> _cardMap = {};
  String _myPlayerName = '';
  String _myFriendId = '';
  bool _otherUserDeleted = false;
  bool _otherIsSupporter = false;

  String? get _currentUserId => Supabase.instance.client.auth.currentUser?.id;

  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _lifecycleListener = AppLifecycleListener(
      onResume: _onAppResumed,
    );
    _loadMyPlayerName();
    _loadOtherSupporterStatus();
    _initChat();
  }

  Future<void> _loadOtherSupporterStatus() async {
    if (_otherUserId.isEmpty) return;
    final isSupporter = await ProfileService().isSupporter(_otherUserId);
    if (!mounted || !isSupporter) return;
    setState(() => _otherIsSupporter = true);
  }

  Future<void> _loadMyPlayerName() async {
    final profile = await ProfileService().getProfile();
    if (!mounted || profile == null) return;
    setState(() {
      _myPlayerName = profile['player_name'] as String? ?? 'Me';
      _myFriendId = profile['friend_id']?.toString() ?? '';
    });
  }

  @override
  void dispose() {
    // Clear active conversation tracking
    if (NotificationService().activeConversationId == _conversationId) {
      NotificationService().activeConversationId = null;
    }
    _lifecycleListener.dispose();
    if (_channel != null) _chatService.unsubscribe(_channel!);
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initChat() async {
    try {
      // Ensure cards are loaded (needed for cold start from notification)
      await CardService().getAllCards();
      if (!mounted) return;
      _cardMap = CardService().getCardMap();

      String conversationId;

      if (widget.conversationId != null) {
        // Opened from conversations list — already have an ID
        conversationId = widget.conversationId!;
      } else {
        // Opened from trade match — create or fetch conversation
        conversationId = await _chatService.getOrCreateConversation(
          widget.tradeMatch!.userId,
        );
        if (!mounted) return;
      }

      // Subscribe first so no messages are missed between fetch and subscribe
      final channel = _chatService.subscribeToMessages(
        conversationId,
        _onNewMessage,
        onUpdate: _onUpdatedMessage,
      );

      if (!mounted) {
        _chatService.unsubscribe(channel);
        return;
      }

      final messages = await _chatService.getMessages(conversationId);
      if (!mounted) {
        _chatService.unsubscribe(channel);
        return;
      }

      setState(() {
        _conversationId = conversationId;
        _messages = messages;
        _channel = channel;
        _hasMore = messages.length >= 30;
        _loading = false;
      });

      // Track active conversation to prevent duplicate notification pushes
      NotificationService().activeConversationId = conversationId;

      // Mark conversation as read
      _chatService.markConversationAsRead(conversationId).catchError(
          (e) => debugPrint('Failed to mark conversation as read: $e'));

      // Auto-send the trade proposal when opened from a trade match
      if (widget.tradeMatch case final match?) {
        await _sendTradeProposal(TradeProposal(
          offerCardId: match.send.card.id,
          offerLanguage: match.send.language,
          receiveCardId: match.receive.card.id,
          receiveLanguage: match.receive.language,
        ));
      }
    } catch (e) {
      debugPrint('ChatScreen._initChat error: $e');
      if (!mounted) return;
      setState(() {
        _error = 'Failed to load chat: $e';
        _loading = false;
      });
    }
  }

  Future<void> _checkOtherUserExists() async {
    try {
      await Supabase.instance.client
          .from('profiles')
          .select('user_id')
          .eq('user_id', _otherUserId)
          .single();
    } on PostgrestException {
      if (!mounted) return;
      setState(() => _otherUserDeleted = true);
    }
  }

  /// Re-fetch recent messages when the app resumes from background,
  /// since the realtime subscription may have missed messages.
  Future<void> _onAppResumed() async {
    if (_conversationId == null) return;
    try {
      final fresh = await _chatService.getMessages(_conversationId!);
      if (!mounted) return;
      // Batch-merge any messages we don't already have
      final toAdd = <Message>[];
      for (final msg in fresh) {
        if (!_messages.any((m) => m.id == msg.id)) {
          toAdd.add(msg);
        }
      }
      if (toAdd.isNotEmpty) {
        setState(() => _messages.insertAll(0, toAdd));
      }
      // Also mark as read since the user is looking at the chat
      _chatService.markConversationAsRead(_conversationId!).catchError(
          (e) => debugPrint('Failed to mark conversation as read: $e'));
      // Check if the other user still exists
      if (!_otherUserDeleted) await _checkOtherUserExists();
    } catch (e) {
      debugPrint('Failed to refresh messages on resume: $e');
    }
  }

  /// Sends [proposal]. On failure, offers to retry instead of leaving the
  /// user thinking it was sent.
  Future<void> _sendTradeProposal(TradeProposal proposal) async {
    if (_conversationId == null || _sendingProposal) return;
    _sendingProposal = true;
    try {
      final message = await _chatService.send(_conversationId!, proposal);
      _onNewMessage(message);
    } catch (e) {
      debugPrint('Failed to send trade proposal: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text("Couldn't send the trade proposal"),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Retry',
            textColor: AppColors.primary,
            onPressed: () => _sendTradeProposal(proposal),
          ),
        ));
    } finally {
      _sendingProposal = false;
    }
  }

  void _onNewMessage(Message message) {
    if (!mounted) return;
    // Deduplicate (own messages also arrive through realtime)
    if (_messages.any((m) => m.id == message.id)) return;
    setState(() => _messages.insert(0, message));
  }

  void _onUpdatedMessage(Message message) {
    if (!mounted) return;
    final index = _messages.indexWhere((m) => m.id == message.id);
    if (index == -1) return;
    setState(() => _messages[index] = message);
  }

  Future<void> _respondToTrade(Message msg, TradeOutcome outcome) async {
    if (_processingTradeIds.contains(msg.id)) return;
    setState(() => _processingTradeIds.add(msg.id));
    try {
      final (:proposal, :result) =
          await _chatService.respondToTradeProposal(msg.id, outcome);
      _onUpdatedMessage(proposal);
      _onNewMessage(result);
    } catch (e) {
      debugPrint('Failed to answer trade proposal: $e');
      if (mounted) {
        final verb = outcome == TradeOutcome.accepted ? 'accept' : 'deny';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to $verb trade. Please try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _processingTradeIds.remove(msg.id));
    }
  }

  void _onScroll() {
    if (_loadingMore || !_hasMore || _conversationId == null) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 100) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_loadingMore) _loadMore();
      });
    }
  }

  Future<void> _loadMore() async {
    if (_messages.isEmpty) return;
    setState(() => _loadingMore = true);

    try {
      final older = await _chatService.getMessages(
        _conversationId!,
        before: _messages.last.createdAt,
      );

      if (!mounted) return;
      setState(() {
        _messages.addAll(older);
        _hasMore = older.length >= 30;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _conversationId == null) return;

    _textController.clear();

    try {
      final message =
          await _chatService.send(_conversationId!, TextMessage(text));
      _onNewMessage(message);
    } catch (e) {
      if (!mounted) return;
      final errorMsg = e is Exception
          ? e.toString().replaceFirst('Exception: ', '')
          : 'Failed to send message';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorMsg)),
      );
    }
  }

  Future<void> _sendFriendIdMessage() async {
    if (_conversationId == null || _myFriendId.isEmpty) return;
    try {
      final message =
          await _chatService.send(_conversationId!, FriendIdShare(_myFriendId));
      _onNewMessage(message);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to send Friend ID')),
      );
    }
  }

  List<String> get _quickMessages => [
        'I sent you a friend request',
        'My in-game name is $_myPlayerName',
        'I sent you the offer',
        'Thanks for the trade!',
        'I already traded that card, sorry'
      ];

  void _showQuickMessages() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF242429),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
              vertical: ChatConstants.messageMarginVertical),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Align(
                  alignment: Alignment.center,
                  child: Text(
                    'Quick Messages',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              ..._quickMessages.map((msg) => ListTile(
                    dense: true,
                    title: Text(msg,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 14)),
                    onTap: () {
                      Navigator.pop(context);
                      _sendQuickMessage(msg);
                    },
                  )),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendQuickMessage(String text) async {
    if (_conversationId == null) return;
    try {
      final message =
          await _chatService.send(_conversationId!, TextMessage(text));
      _onNewMessage(message);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to send message')),
      );
    }
  }

  /// Whether the user can still mark [proposal] as completed: it is an
  /// accepted trade proposal they haven't marked yet.
  bool _canComplete(Message proposal) =>
      proposal.body is TradeProposal &&
      (proposal.body as TradeProposal).isAccepted &&
      !_proposalsICompleted.contains(proposal.id);

  /// Opens the Complete trade dialog for the accepted trade proposal in
  /// [proposal]. Completing posts the trade completion and re-reads the
  /// collection the server tidied.
  Future<void> _showCompleteTradeDialog(Message proposal) async {
    final userId = _currentUserId;
    if (userId == null || _completeTradeDialogOpen) return;
    _completeTradeDialogOpen = true;
    try {
      // Re-read the collection so the dialog offers only removals that are
      // still possible. If the read fails, the last known collection is used;
      // the server checks again either way.
      final store = CollectionStore();
      await store.refresh();
      if (!mounted) return;
      final completion = TradeCompletion.of(proposal,
          myUserId: userId, collection: store.collection);
      if (completion == null) return;

      await showDialog<void>(
        context: context,
        builder: (_) => CompleteTradeDialog(
          completion: completion,
          sentCardName:
              _cardMap[completion.sentCardId]?.name ?? completion.sentCardId,
          receivedCardName: _cardMap[completion.receivedCardId]?.name ??
              completion.receivedCardId,
          onComplete: ({required removeListing, required removeWishlist}) async {
            final message = await _chatService.completeTrade(
              proposal.id,
              removeListing: removeListing,
              removeWishlist: removeWishlist,
            );
            _onNewMessage(message);
            if (removeListing || removeWishlist) {
              unawaited(store.refresh());
            }
          },
        ),
      );
    } finally {
      _completeTradeDialogOpen = false;
    }
  }

  Message? _messageWithId(String id) {
    for (final m in _messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  String get _otherPlayerName =>
      widget.tradeMatch?.playerName ?? widget.otherPlayerName ?? 'Unknown';

  String? get _displayIcon => widget.tradeMatch?.icon ?? widget.otherIcon;

  String get _otherUserId =>
      widget.tradeMatch?.userId ?? widget.otherUserId ?? '';

  void _viewOtherProfile() {
    if (_otherUserId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen.otherUser(
          userId: _otherUserId,
          playerName: _otherPlayerName,
          icon: _displayIcon,
        ),
      ),
    );
  }

  Future<bool> _confirmDiscardDraft() async {
    final discard = await showAppDialog<bool>(
      context: context,
      title: 'Discard draft?',
      content: const Text('You have an unsent message. Leave anyway?'),
      cancelText: 'Keep editing',
      primaryText: 'Discard',
      onPrimaryPressed: () => true,
    );
    return discard == true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _textController,
      builder: (_, child) {
        final hasDraft = _textController.text.trim().isNotEmpty;
        return PopScope(
          canPop: !hasDraft,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop || !hasDraft) return;
            if (await _confirmDiscardDraft() && mounted) {
              _textController.clear();
              if (mounted) Navigator.of(this.context).pop();
            }
          },
          child: child!,
        );
      },
      child: _buildScaffold(context),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final userId = _currentUserId;
    _proposalsICompleted =
        userId == null ? const {} : proposalsCompletedBy(userId, _messages);
    return Scaffold(
      appBar: ChatAppBar(
        displayName: _otherPlayerName,
        displayIcon: _displayIcon,
        lastActiveAt: widget.tradeMatch?.lastActiveAt,
        onViewProfile: _viewOtherProfile,
        isSupporter: _otherIsSupporter,
      ),
      body: Column(
        children: [
          Expanded(
            child: ChatMessageArea(
              loading: _loading,
              error: _error,
              messages: _messages,
              hasMore: _hasMore,
              scrollController: _scrollController,
              messageBubbleBuilder: _buildMessageBubble,
              onLoadMore: _loadMore,
            ),
          ),
          if (_otherUserDeleted)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: const Color(0xFF2A2A30),
              child: const Text(
                'This user is no longer available',
                style: TextStyle(color: Colors.white54, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            )
          else
            ChatInputBar(
              textController: _textController,
              enabled: !_loading && _error == null,
              hasFriendId: _myFriendId.isNotEmpty,
              onSend: _sendMessage,
              onSendFriendId: _sendFriendIdMessage,
              onShowQuickMessages: _showQuickMessages,
            ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(Message msg) {
    final isMine = msg.senderId == _currentUserId;
    final senderName = isMine ? _myPlayerName : _otherPlayerName;

    switch (msg.body) {
      case TradeProposal proposal:
        return ChatTradeBubble(
          isMine: isMine,
          myPlayerName: _myPlayerName,
          displayName: _otherPlayerName,
          offerCard: _cardMap[proposal.offerCardId],
          receiveCard: _cardMap[proposal.receiveCardId],
          offerLanguage: proposal.offerLanguage,
          receiveLanguage: proposal.receiveLanguage,
          status: proposal.status.name,
          isProcessing: _processingTradeIds.contains(msg.id),
          createdAt: msg.createdAt,
          onAccept: () => _respondToTrade(msg, TradeOutcome.accepted),
          onDeny: () => _respondToTrade(msg, TradeOutcome.denied),
          onComplete: _canComplete(msg)
              ? () => _showCompleteTradeDialog(msg)
              : null,
        );

      case TradeResult result:
        final resultBubble = ChatTradeResultBubble(
          status: result.outcome.name,
          actorPlayerName: senderName,
          isMine: isMine,
          offerCard: _cardMap[result.offerCardId],
          receiveCard: _cardMap[result.receiveCardId],
          createdAt: msg.createdAt,
        );
        if (result.outcome != TradeOutcome.accepted) return resultBubble;
        final proposal = _messageWithId(result.proposalMessageId);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            resultBubble,
            ChatNextStepsBubble(
              onCompleteTrade: proposal != null && _canComplete(proposal)
                  ? () => _showCompleteTradeDialog(proposal)
                  : null,
            ),
          ],
        );

      case TradeCompleted completed:
        final proposal = switch (_messageWithId(completed.proposalMessageId)) {
          Message(body: final TradeProposal body) => body,
          _ => null,
        };
        return ChatTradeCompletedBubble(
          actorPlayerName: senderName,
          isMine: isMine,
          offerCard: _cardMap[proposal?.offerCardId],
          receiveCard: _cardMap[proposal?.receiveCardId],
        );

      case FriendIdShare share:
        return ChatFriendIdBubble(
          playerName: senderName,
          friendId: share.friendId,
          createdAt: msg.createdAt,
          isMine: isMine,
        );

      case TextMessage text:
        return ChatTextBubble(
          content: text.text,
          createdAt: msg.createdAt,
          isMine: isMine,
        );

      case UnsupportedMessage():
        return ChatTextBubble(
          content: 'Unsupported message. Update the app to see it.',
          createdAt: msg.createdAt,
          isMine: isMine,
        );
    }
  }
}
