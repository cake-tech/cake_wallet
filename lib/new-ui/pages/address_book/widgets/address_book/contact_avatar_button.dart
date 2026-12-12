import "package:cake_wallet/new-ui/pages/address_book/widgets/address_book/contact_avatar.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _editAvatarText = "Edit";

const _avatarSize = 60.0;
const _editPillSpacing = 8.0;
const _editPillPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 2);
const _editPillRadius = 12.0;

class ContactAvatarButton extends StatelessWidget {
  const ContactAvatarButton({
    required this.imageUrl,
    required this.onTap,
    super.key,
    this.buttonKey,
    this.shape = ContactAvatarShape.circle,
  });

  final String? imageUrl;
  final VoidCallback onTap;
  final Key? buttonKey;
  final ContactAvatarShape shape;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
            ContactAvatar(imageUrl: imageUrl, size: _avatarSize, shape: shape),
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
