import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _editAvatarText = "Edit";

const _avatarSize = 64.0;
const _avatarIconScale = 0.55;
const _photoCornerRadius = 14.0;
const _editPillSpacing = 8.0;
const _editPillPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 4);
const _editPillRadius = 12.0;

class ContactAvatarButton extends StatelessWidget {
  const ContactAvatarButton({
    required this.imageUrl, required this.onTap, super.key,
    this.buttonKey,
  });

  final String? imageUrl;
  final VoidCallback onTap;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final defaultAvatar = Container(
      width: _avatarSize,
      height: _avatarSize,
      decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
      child: Icon(Icons.person, color: colors.onPrimary, size: _avatarSize * _avatarIconScale),
    );

    final url = imageUrl;
    final avatar = url == null || url.isEmpty
        ? defaultAvatar
        : ClipRSuperellipse(
      borderRadius: BorderRadius.circular(_photoCornerRadius),
      child: CakeImageWidget(
        imageUrl: url,
        width: _avatarSize,
        height: _avatarSize,
        fit: BoxFit.cover,
        errorWidget: defaultAvatar,
      ),
    );

    return Semantics(
      button: true,
      label: _editAvatarText,
      child: GestureDetector(
        key: buttonKey,
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            avatar,
            const SizedBox(height: _editPillSpacing),
            Container(
              padding: _editPillPadding,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(_editPillRadius),
              ),
              child: ExcludeSemantics(
                child: Text(
                  _editAvatarText,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}