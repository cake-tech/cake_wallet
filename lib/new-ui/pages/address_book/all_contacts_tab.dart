import "package:cake_wallet/di.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/all_contacts/all_contacts_cubit.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

// TODO(serhii): localization.
const _myContactOverlineText = "My Contact";
const _createYourContactText = "Create your contact";
const _emptyText = "No contacts yet";
const _loadFailedText = "Couldn't load contacts";

const _horizontalPadding = 16.0;
const _topPadding = 24.0;
const _bottomPadding = 128.0;
const _sectionSpacing = 28.0;
const _rowHeight = 60.0;
const _myContactRowHeight = 62.0;
const _avatarSize = 40.0;
const _avatarIconScale = 0.55;
const _avatarTextSpacing = 12.0;
const _overlineFontSize = 11.0;
const _chevronSize = 20.0;
const _statusPadding = 24.0;

abstract final class AllContactsKeys {
  static const myContact = ValueKey("all_contacts_my_contact");

  static ValueKey<String> entry(ContactEntry entry) => ValueKey(switch (entry) {
    ProfileEntry(:final profile) => "all_contacts_profile_${profile.id}",
    LegacyContactEntry(:final contact) => "all_contacts_legacy_${contact.id}",
  });
}

class AllContactsTab extends StatelessWidget {
  const AllContactsTab({super.key, this.onEntryTap, this.onMyContactTap});

  final ValueChanged<ContactEntry>? onEntryTap;
  final VoidCallback? onMyContactTap;

  @override
  Widget build(BuildContext context) => BlocProvider<AllContactsCubit>(
    create: (_) => getIt.get<AllContactsCubit>()..load(),
    child: BlocBuilder<AllContactsCubit, AllContactsState>(
      builder: (context, state) => ListView(
        padding: const EdgeInsets.fromLTRB(
          _horizontalPadding,
          _topPadding,
          _horizontalPadding,
          _bottomPadding,
        ),
        children: [
          _MyContactCard(onTap: onMyContactTap),
          const SizedBox(height: _sectionSpacing),
          ..._buildEntries(context, state),
        ],
      ),
    ),
  );

  List<Widget> _buildEntries(BuildContext context, AllContactsState state) {
    switch (state.status) {
      case AllContactsStatus.loading:
        return const [
          Padding(
            padding: EdgeInsets.all(_statusPadding),
            child: Center(child: CircularProgressIndicator()),
          ),
        ];
      case AllContactsStatus.failed:
        return [const _StatusText(_loadFailedText)];
      case AllContactsStatus.ready:
        if (state.entries.isEmpty) return [const _StatusText(_emptyText)];
        return [
          for (var i = 0; i < state.entries.length; i++)
            _ContactRow(
              key: AllContactsKeys.entry(state.entries[i]),
              entry: state.entries[i],
              isFirst: i == 0,
              isLast: i == state.entries.length - 1,
              onTap: onEntryTap == null ? null : () => onEntryTap!(state.entries[i]),
            ),
        ];
    }
  }
}

class _MyContactCard extends StatelessWidget {
  const _MyContactCard({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListItemStyleWrapper(
      key: AllContactsKeys.myContact,
      isFirstInSection: true,
      isLastInSection: true,
      height: _myContactRowHeight,
      onTap: onTap,
      builder: (context, textStyle, labelStyle) => Row(
        children: [
          Container(
            width: _avatarSize,
            height: _avatarSize,
            decoration: BoxDecoration(color: colors.surfaceContainerHigh, shape: BoxShape.circle),
            child: Icon(
              Icons.person_outline,
              color: colors.primary,
              size: _avatarSize * _avatarIconScale,
            ),
          ),
          const SizedBox(width: _avatarTextSpacing),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _myContactOverlineText,
                  style: labelStyle.copyWith(fontSize: _overlineFontSize),
                ),
                Text(_createYourContactText, style: textStyle),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: colors.onSurfaceVariant, size: _chevronSize),
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.entry,
    required this.isFirst,
    required this.isLast,
    super.key,
    this.onTap,
  });

  final ContactEntry entry;
  final bool isFirst;
  final bool isLast;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListItemStyleWrapper(
    isFirstInSection: isFirst,
    isLastInSection: isLast,
    height: _rowHeight,
    onTap: onTap,
    builder: (context, textStyle, labelStyle) => Row(
      children: [
        _ContactAvatar(entry: entry),
        const SizedBox(width: _avatarTextSpacing),
        Expanded(
          child: Text(entry.name, style: textStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );
}

class _ContactAvatar extends StatelessWidget {
  const _ContactAvatar({required this.entry});

  final ContactEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final fallback = Container(
      width: _avatarSize,
      height: _avatarSize,
      decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
      child: Icon(Icons.person, color: colors.onPrimary, size: _avatarSize * _avatarIconScale),
    );

    return switch (entry) {
      ProfileEntry(:final imageUrl) when imageUrl != null && imageUrl.isNotEmpty => ClipOval(
        child: CakeImageWidget(
          imageUrl: imageUrl,
          width: _avatarSize,
          height: _avatarSize,
          fit: BoxFit.cover,
          errorWidget: fallback,
        ),
      ),
      ProfileEntry() => fallback,
      LegacyContactEntry(:final contact) =>
        (contact.type.iconPath?.isNotEmpty ?? false)
            ? CakeImageWidget(
                imageUrl: contact.type.iconPath!,
                width: _avatarSize,
                height: _avatarSize,
              )
            : fallback,
    };
  }
}

class _StatusText extends StatelessWidget {
  const _StatusText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(_statusPadding),
      child: Center(
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
