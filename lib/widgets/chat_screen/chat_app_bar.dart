import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:tcgp_trading_app/utils/activity_utils.dart';
import 'package:tcgp_trading_app/widgets/shared/supporter_mark.dart';

class ChatAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String displayName;
  final String? displayIcon;
  final DateTime? lastActiveAt;
  final VoidCallback? onViewProfile;

  /// Whether the other player is a Supporter, which shows the supporter mark.
  final bool isSupporter;

  const ChatAppBar({
    super.key,
    required this.displayName,
    this.displayIcon,
    this.lastActiveAt,
    this.onViewProfile,
    this.isSupporter = false,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      titleSpacing: 0,
      actions: [
        PopupMenuButton<String>(
          icon: PhosphorIcon(PhosphorIcons.dotsThreeVertical()),
          color: const Color(0xFF242429),
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          position: PopupMenuPosition.under,
          onSelected: (value) {
            if (value == 'view_profile') {
              onViewProfile?.call();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              height: 44,
              value: 'view_profile',
              child: Row(
                children: [
                  PhosphorIcon(PhosphorIcons.user(),
                      size: 20, color: Colors.white70),
                  SizedBox(width: 12),
                  Text('View profile', style: TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            PopupMenuItem(
              height: 44,
              value: 'block',
              child: Row(
                children: [
                  PhosphorIcon(PhosphorIcons.prohibit(),
                      size: 20, color: Colors.white70),
                  SizedBox(width: 12),
                  Text('Block user', style: TextStyle(color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ],
      title: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: const Color(0xFF2A2A30),
            backgroundImage: displayIcon != null
                ? AssetImage('images/profile/$displayIcon')
                : null,
            child: displayIcon == null
                ? Text(
                    displayName.isNotEmpty ? displayName[0].toUpperCase() : '?',
                    style: const TextStyle(fontSize: 16, color: Colors.white70),
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        displayName,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isSupporter) ...[
                      const SizedBox(width: 6),
                      const SupporterMark(size: 14),
                    ],
                  ],
                ),
                if (lastActiveAt != null) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activityColor(lastActiveAt),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        activityLabel(lastActiveAt),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white54,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
