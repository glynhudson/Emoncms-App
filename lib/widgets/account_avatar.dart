import 'package:material_ui/material_ui.dart';

import '../models/emoncms_account.dart';

/// Displays an Emoncms account's Gravatar image when available, automatically
/// falling back to the default Emoncms icon if no Gravatar is set or offline.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({
    super.key,
    required this.account,
    this.size = 40,
    this.isActive = false,
    this.useBoltDefault = false,
    this.showGravatar = true,
    this.borderRadius,
  });

  final EmoncmsAccount? account;
  final double size;
  final bool isActive;
  final bool useBoltDefault;
  final bool showGravatar;
  final BorderRadius? borderRadius;

  Widget _buildDefault(BuildContext context) {
    final theme = Theme.of(context);
    if (useBoltDefault) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFF3399FF).withValues(alpha: 0.18),
          borderRadius: borderRadius ?? BorderRadius.circular(size * 0.3),
        ),
        child: Icon(
          Icons.bolt_rounded,
          color: const Color(0xFF3399FF),
          size: size * 0.6,
        ),
      );
    }

    return CircleAvatar(
      radius: size / 2,
      backgroundColor: isActive
          ? theme.colorScheme.primary.withValues(alpha: 0.2)
          : theme.colorScheme.surfaceContainerHighest,
      child: Icon(
        isActive ? Icons.check_circle : Icons.dns_outlined,
        size: size * 0.56,
        color: isActive ? theme.colorScheme.primary : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final avatarUrl = showGravatar ? account?.gravatarUrl : null;
    final fallback = _buildDefault(context);
    if (avatarUrl == null) return fallback;

    final radius = borderRadius ??
        (useBoltDefault ? BorderRadius.circular(size * 0.3) : BorderRadius.circular(size / 2));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: isActive
            ? Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              )
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.network(
          avatarUrl.toString(),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return fallback;
          },
        ),
      ),
    );
  }
}
