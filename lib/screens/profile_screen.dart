import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:tcgp_trading_app/config/app_colors.dart';
import 'package:tcgp_trading_app/auth/profile_service.dart';
import 'package:tcgp_trading_app/utils/constants.dart';
import 'package:tcgp_trading_app/utils/set_image_url.dart';
import 'package:tcgp_trading_app/models/card.dart';
import 'package:tcgp_trading_app/models/home_mode.dart';
import 'package:tcgp_trading_app/utils/input_fields.dart';
import 'package:tcgp_trading_app/services/card_service.dart';
import 'package:tcgp_trading_app/collection/collection.dart';
import 'package:tcgp_trading_app/collection/collection_store.dart';
import 'package:tcgp_trading_app/widgets/shared/card_tile.dart';
import 'package:tcgp_trading_app/widgets/shared/supporter_mark.dart';

class ProfileScreen extends StatefulWidget {
  final VoidCallback? onProfileSaved;

  /// When non-null, shows another user's profile in read-only mode.
  final String? userId;
  final String? playerName;
  final String? icon;

  const ProfileScreen({super.key, this.onProfileSaved})
      : userId = null,
        playerName = null,
        icon = null;

  const ProfileScreen.otherUser({
    super.key,
    required String this.userId,
    this.playerName,
    this.icon,
  }) : onProfileSaved = null;

  bool get isOtherUser => userId != null;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  final _usernameController = TextEditingController();
  final _friendIdController = TextEditingController();
  final _profileService = ProfileService();
  final _collectionStore = CollectionStore();

  String? _usernameErrorMessage;
  String? _friendIdErrorMessage;
  String? _selectedIcon;
  bool _editing = false;
  bool _loading = true;
  bool _saving = false;
  bool _isSupporter = false;

  // Snapshot values to restore on cancel
  String _savedUsername = '';
  String _savedFriendId = '';
  String? _savedIcon;

  late final TabController _tabController;
  int _activeTab = 0;
  List<PocketCard> _wishlistCards = [];
  List<PocketCard> _listingCards = [];
  bool _loadingCards = false;

  static const _profileIcons = [
    'pikachu.png',
    'eevee.png',
    'charizard.png',
    'blastoise.png',
    'venusaur.png',
    'mewtwo.png',
    'mew.png',
    'snorlax.png',
    'slowpoke.png',
    'meowth.png',
    'gardevoir.png',
    'electrode.png',
    'piplup.png',
    'turtwig.png',
    'chimchar.png',
    'erika.png',
    'giovanni.png',
    'blue.png',
    'pokeball.png',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) {
        setState(() => _activeTab = _tabController.index);
      }
    });
    if (widget.isOtherUser) {
      _loadOtherProfile();
    } else {
      _usernameController.addListener(_onFieldChanged);
      _friendIdController.addListener(_onFieldChanged);
      _loadProfile();
      _collectionStore.addListener(_onCardsChanged);
    }
  }

  void _onCardsChanged() {
    if (!mounted || _editing) return;
    _showCollection().catchError(
        (Object e) => debugPrint('Failed to show the collection: $e'));
  }

  void _onFieldChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await _profileService.getProfile();
      if (profile?['user_id'] case final String userId) {
        _loadSupporterStatus(userId);
      }
      if (profile != null && mounted) {
        if (_usernameController.text.isEmpty) {
          _usernameController.text = profile['player_name'] ?? '';
        }
        if (_friendIdController.text.isEmpty) {
          _friendIdController.text = profile['friend_id']?.toString() ?? '';
        }
        _selectedIcon = profile['icon'] as String?;
      } else if (mounted) {
        _editing = true;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to load profile')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;
    if (!_editing) await _loadCards();
  }

  Future<void> _loadCards() async {
    if (!mounted) return;
    setState(() => _loadingCards = true);
    try {
      await _collectionStore.ensureLoaded();
      await _showCollection();
    } catch (e) {
      debugPrint('Failed to load cards: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to load your cards')),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingCards = false);
    }
  }

  /// Shows the user's own collection as it is in the store now.
  Future<void> _showCollection() async {
    final allCards = await CardService().getAllCards();
    if (!mounted) return;
    setState(() => _setCollectionCards(_collectionStore.collection, allCards));
  }

  /// Shows the supporter mark when the player with [userId] is a Supporter.
  Future<void> _loadSupporterStatus(String userId) async {
    final isSupporter = await _profileService.isSupporter(userId);
    if (!mounted || !isSupporter) return;
    setState(() => _isSupporter = true);
  }

  Future<void> _loadOtherProfile() async {
    _loadSupporterStatus(widget.userId!);
    try {
      final profile = await _profileService.getOtherUserProfile(widget.userId!);
      if (profile != null && mounted) {
        _usernameController.text = profile['player_name'] ?? '';
        _selectedIcon = profile['icon'] as String?;
      } else if (mounted) {
        _usernameController.text = widget.playerName ?? 'Unknown';
        _selectedIcon = widget.icon;
      }
    } catch (e) {
      if (mounted) {
        _usernameController.text = widget.playerName ?? 'Unknown';
        _selectedIcon = widget.icon;
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    if (!mounted) return;
    await _loadOtherCards();
  }

  Future<void> _loadOtherCards() async {
    if (!mounted) return;
    setState(() => _loadingCards = true);
    try {
      final collection =
          await _collectionStore.fetchCollectionOf(widget.userId!);
      final allCards = await CardService().getAllCards();
      if (!mounted) return;
      setState(() {
        _setCollectionCards(collection, allCards);
        _loadingCards = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loadingCards = false);
    }
  }

  void _setCollectionCards(Collection collection, List<PocketCard> allCards) {
    _wishlistCards =
        allCards.where((c) => collection.isWishlisted(c.id)).toList();
    _listingCards = allCards.where((c) => collection.isListed(c.id)).toList();
  }

  @override
  void dispose() {
    if (!widget.isOtherUser) {
      _collectionStore.removeListener(_onCardsChanged);
      _usernameController.removeListener(_onFieldChanged);
      _friendIdController.removeListener(_onFieldChanged);
    }
    _tabController.dispose();
    _usernameController.dispose();
    _friendIdController.dispose();
    super.dispose();
  }

  bool _validateInputs() {
    final username = _usernameController.text.trim();
    final friendId = _friendIdController.text.trim();

    String? usernameErr;
    String? friendIdErr;

    if (username.isEmpty) {
      usernameErr = "Player Name cannot be empty.";
    } else if (username.length > 14) {
      usernameErr = "Max 14 characters.";
    }

    if (friendId.isEmpty) {
      friendIdErr = "Friend ID cannot be empty.";
    } else if (!RegExp(r'^\d{12}$').hasMatch(friendId)) {
      friendIdErr = "Friend ID must be exactly 12 digits.";
    }

    setState(() {
      _usernameErrorMessage = usernameErr;
      _friendIdErrorMessage = friendIdErr;
    });

    return usernameErr == null && friendIdErr == null;
  }

  Future<void> _saveProfile() async {
    if (!_validateInputs()) return;
    setState(() => _saving = true);
    try {
      await _profileService.saveProfile(
        playerName: _usernameController.text.trim(),
        friendId: _friendIdController.text.trim(),
        icon: _selectedIcon,
      );
      if (mounted) {
        setState(() => _editing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile saved')),
        );
        await _loadCards();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to save profile: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _enterEditMode() {
    setState(() {
      _savedUsername = _usernameController.text;
      _savedFriendId = _friendIdController.text;
      _savedIcon = _selectedIcon;
      _editing = true;
    });
  }

  void _cancelEdit() {
    setState(() {
      _usernameController.text = _savedUsername;
      _friendIdController.text = _savedFriendId;
      _selectedIcon = _savedIcon;
      _usernameErrorMessage = null;
      _friendIdErrorMessage = null;
      _editing = false;
    });
  }

  void _showIconPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFF141418),
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 8),
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Align(
                      alignment: Alignment.center,
                      child: Text(
                        'Select Icon',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GridView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 16,
                        crossAxisSpacing: 16,
                      ),
                      itemCount: _profileIcons.length,
                      itemBuilder: (context, index) {
                        final icon = _profileIcons[index];
                        return GestureDetector(
                          onTap: () {
                            setState(() => _selectedIcon = icon);
                            Navigator.pop(context);
                          },
                          child: CircleAvatar(
                            radius: 36,
                            backgroundImage: AssetImage('images/profile/$icon'),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final formValid = _usernameErrorMessage == null &&
        _friendIdErrorMessage == null &&
        _usernameController.text.trim().length >= 2 &&
        _usernameController.text.trim().length <= 14 &&
        _friendIdController.text.trim().length == 12;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.isOtherUser,
        title: Text(widget.isOtherUser ? 'Player Profile' : 'Profile'),
        actions: [
          if (!widget.isOtherUser && !_loading && !_editing)
            IconButton(
              icon: PhosphorIcon(PhosphorIcons.notePencil()),
              onPressed: _enterEditMode,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _editing
                  ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _buildEditMode(formValid),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _buildProfileHeader(),
                        ),
                        const SizedBox(height: 16),
                        _buildCardTabs(),
                      ],
                    ),
            ),
    );
  }

  Widget _buildProfileHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        CircleAvatar(
          radius: 48,
          backgroundColor: const Color(0xFF2A2A2E),
          backgroundImage: _selectedIcon != null
              ? AssetImage('images/profile/$_selectedIcon')
              : null,
          child: _selectedIcon == null
              ? Text(
                  _usernameController.text.trim().isNotEmpty
                      ? _usernameController.text.trim()[0].toUpperCase()
                      : '?',
                  style: const TextStyle(fontSize: 40, color: Colors.white70),
                )
              : null,
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _usernameController.text,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_isSupporter) ...[
              const SizedBox(width: 8),
              const SupporterMark(size: 18),
            ],
          ],
        ),
        if (!widget.isOtherUser && _friendIdController.text.length == 12) ...[
          const SizedBox(height: 8),
          Text(
            '${_friendIdController.text.substring(0, 4)}-${_friendIdController.text.substring(4, 8)}-${_friendIdController.text.substring(8, 12)}',
            style: TextStyle(color: Colors.grey[600]),
          ),
        ],
      ],
    );
  }

  Widget _buildCardTabs() {
    return Expanded(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: TabBar(
              controller: _tabController,
              indicator: UnderlineTabIndicator(
                borderSide: BorderSide(
                  color:
                      _activeTab == 0 ? AppColors.primary : AppColors.secondary,
                  width: 2,
                ),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerHeight: 0,
              labelColor:
                  _activeTab == 0 ? AppColors.primary : AppColors.secondary,
              unselectedLabelColor: Colors.white60,
              labelStyle:
                  const TextStyle(fontWeight: FontWeight.w400, fontSize: 14),
              unselectedLabelStyle:
                  const TextStyle(fontWeight: FontWeight.w400, fontSize: 14),
              splashFactory: NoSplash.splashFactory,
              overlayColor: WidgetStateProperty.all(Colors.transparent),
              tabs: [
                Tab(
                  height: 36,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      PhosphorIcon(PhosphorIcons.heartStraight(), size: 16),
                      SizedBox(width: 6),
                      Text('Wishlist'),
                    ],
                  ),
                ),
                Tab(
                  height: 36,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      PhosphorIcon(PhosphorIcons.checkCircle(), size: 16),
                      SizedBox(width: 6),
                      Text('Listings'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loadingCards
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildCardGrid(_wishlistCards, CollectionItemKind.wishlist),
                      _buildCardGrid(_listingCards, CollectionItemKind.listing),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  String _langLabel(Set<String> langs) {
    if (langs.isEmpty) return '';
    if (langs.contains('ANY')) return 'ANY';
    final list = langs.toList();
    if (list.length == 1) return list.first;
    if (list.length == 2) return '${list[0]}, ${list[1]}';
    return '${list[0]}, +${list.length - 1}';
  }

  Widget _buildCardGrid(List<PocketCard> cards, CollectionItemKind kind) {
    if (cards.isEmpty) {
      return Center(
        child: Text(
          kind == CollectionItemKind.wishlist
              ? 'No wishlisted cards'
              : 'No listed cards',
          style: const TextStyle(color: Colors.white38),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = (constraints.maxWidth ~/ 180).clamp(3, 4);
        return GridView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: 0.7,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: cards.length,
          itemBuilder: (context, index) {
            final card = cards[index];
            final langs = widget.isOtherUser
                ? <String>{}
                : _collectionStore.collection.languagesOf(card.id, kind);
            final langLabel = _langLabel(langs);
            return Stack(
              children: [
                CardTile(
                  card: card,
                  mode: HomeMode.browse,
                  isPendingWishlist: false,
                  isPendingListing: false,
                  pendingLanguages: const {},
                  heroTag: 'profile-card-hero-${card.id}',
                  onWishlistToggle: () {},
                  onListingToggle: () {},
                  onLanguagesChanged: (_, __) {},
                ),
                if (langLabel.isNotEmpty)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color:
                            Colors.black.withOpacity(UIConstants.buttonOpacity),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: Text(
                        langLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color:
                          Colors.black.withOpacity(UIConstants.buttonOpacity),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: CachedNetworkImage(
                      imageUrl: setImageUrl(card.set),
                      height: 20,
                      memCacheHeight: 60,
                      fit: BoxFit.contain,
                      errorWidget: (_, __, ___) => const SizedBox.shrink(),
                      placeholder: (_, __) =>
                          const SizedBox(height: 20, width: 20),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildEditMode(bool formValid) {
    return Column(
      children: [
        GestureDetector(
          onTap: _showIconPicker,
          child: Stack(
            children: [
              CircleAvatar(
                radius: 48,
                backgroundColor: const Color(0xFF2A2A2E),
                backgroundImage: _selectedIcon != null
                    ? AssetImage('images/profile/$_selectedIcon')
                    : null,
                child: _selectedIcon == null
                    ? Text(
                        _usernameController.text.trim().isNotEmpty
                            ? _usernameController.text.trim()[0].toUpperCase()
                            : '?',
                        style: const TextStyle(
                            fontSize: 40, color: Colors.white70),
                      )
                    : null,
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: Color(0xFF2A2A2E),
                    shape: BoxShape.circle,
                  ),
                  child: PhosphorIcon(PhosphorIcons.notePencil(),
                      size: 20, color: Colors.white70),
                ),
              ),
              if (_selectedIcon != null)
                Positioned(
                  bottom: 0,
                  left: 0,
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedIcon = null),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Color(0xFF2A2A2E),
                        shape: BoxShape.circle,
                      ),
                      child: PhosphorIcon(PhosphorIcons.x(),
                          size: 20, color: Colors.white70),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        PlayerNameField(
          controller: _usernameController,
          errorText: _usernameErrorMessage,
        ),
        const SizedBox(height: 20),
        FriendIdField(
          controller: _friendIdController,
          errorText: _friendIdErrorMessage,
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : _cancelEdit,
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: _saving ? null : (formValid ? _saveProfile : null),
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
