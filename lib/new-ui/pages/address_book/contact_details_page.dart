import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/pages/address_book/alias_addresses_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_edit_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_flow.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_details/contact_details_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_edit/contact_edit_cubit.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

// TODO(serhii): localization.
const _aliasesSectionText = "Aliases";
const _manualAddressesSectionText = "Manual addresses";
const _sendText = "Send";
const _refreshText = "Refresh aliases";
const _editText = "Edit contact";

String _addressCountText(int count) => count == 1 ? "1 address" : "$count addresses";

const _contentPadding = EdgeInsets.fromLTRB(18, 0, 18, 18);
const _topSpacing = 18.0;
const _headerSpacing = 20.0;
const _headerHeight = 64.0;
const _avatarSize = 40.0;
const _avatarIconScale = 0.55;
const _avatarTextSpacing = 12.0;
const _countFontSize = 12.0;
const _sendPillPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
const _sendPillRadius = 12.0;
const _sendIconSize = 16.0;
const _sendIconSpacing = 6.0;
const _topBarTrailingPadding = 18.0;
const _topBarIconSize = 20.0;
const _topBarIconSpacing = 4.0;
const _currencyIconSize = 18.0;
const _currencyIconOverlap = 6.0;
const _maxCurrencyIcons = 4;
const _statusIndicatorSize = 14.0;
const _statusIndicatorStroke = 2.0;
const _addressHead = 12;
const _addressTail = 8;

abstract final class ContactDetailsKeys {
  static const send = ValueKey("contact_details_send");
  static const refresh = ValueKey("contact_details_refresh");
  static const edit = ValueKey("contact_details_edit");

  static String alias(ContactAlias alias) => "contact_details_alias_${alias.id}";

  static String address(int contactId) => "contact_details_address_$contactId";
}

class ContactDetailsPage extends StatelessWidget {
  const ContactDetailsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocConsumer<ContactDetailsCubit, ContactDetailsState>(
    listenWhen: (prev, curr) => !prev.isDeleted && curr.isDeleted,
    listener: (context, _) => Navigator.of(context, rootNavigator: true).pop(),
    builder: (context, state) {
      final profile = state.profile;

      return Column(
        children: [
          _buildTopBar(context, state),
          const SizedBox(height: _topSpacing),
          Expanded(
            child: SingleChildScrollView(
              padding: _contentPadding,
              child: Column(
                children: [
                  _ProfileHeader(
                    profile: profile,
                    addressCount: state.addressCount,
                    onSend: () {
                      // TODO(serhii): open send prefilled with this contact.
                    },
                  ),
                  const SizedBox(height: _headerSpacing),
                  NewListSections(
                    showHeader: true,
                    sections: {
                      if (profile.aliases.isNotEmpty)
                        _aliasesSectionText: [
                          for (final alias in profile.aliases) _aliasRow(context, state, alias),
                        ],
                      if (profile.addresses.isNotEmpty)
                        _manualAddressesSectionText: [
                          for (final contact in profile.addresses)
                            ListItemRegularRow(
                              keyValue: ContactDetailsKeys.address(contact.id),
                              testId: ContactDetailsKeys.address(contact.id),
                              label: contact.type.fullName ?? contact.type.title,
                              subtitle: _shorten(contact.address),
                              iconPath: contact.type.iconPath,
                              copyableText: contact.address,
                              showArrow: false,
                            ),
                        ],
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _buildTopBar(BuildContext context, ContactDetailsState state) {
    final cubit = context.read<ContactDetailsCubit>();

    // TODO(serhii): move the trailing buttons into ModalTopBar if it gets a trailing slot.
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        ModalTopBar(
          title: "",
          leadingIcon: const Icon(Icons.close),
          leadingSemanticLabel: S.of(context).close,
          onLeadingPressed: () => Navigator.of(context, rootNavigator: true).pop(),
        ),
        Padding(
          padding: const EdgeInsets.only(right: _topBarTrailingPadding),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state.profile.aliases.isNotEmpty) ...[
                _TopBarIcon(
                  key: ContactDetailsKeys.refresh,
                  icon: Icons.refresh,
                  tooltip: _refreshText,
                  onTap: state.isResolving ? null : cubit.resolveAliases,
                ),
                const SizedBox(width: _topBarIconSpacing),
              ],
              _TopBarIcon(
                key: ContactDetailsKeys.edit,
                icon: Icons.edit_outlined,
                tooltip: _editText,
                onTap: () => Navigator.of(context).push(
                  sheetPageRoute(
                    (_) => BlocProvider<ContactEditCubit>(
                      create: (_) => getIt.get<ContactEditCubit>(param1: state.profile),
                      child: const ContactEditPage(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  ListItem _aliasRow(BuildContext context, ContactDetailsState state, ContactAlias alias) {
    final selection = state.resolved[alias.id];

    return ListItemRegularRow(
      keyValue: ContactDetailsKeys.alias(alias),
      testId: ContactDetailsKeys.alias(alias),
      label: alias.source.label,
      subtitle: alias.handle,
      iconPath: alias.source.iconPath,
      showArrow: false,
      trailingWidget: switch (state.statusOf(alias)) {
        AliasResolveStatus.resolving => const SizedBox.square(
          dimension: _statusIndicatorSize,
          child: CircularProgressIndicator(strokeWidth: _statusIndicatorStroke),
        ),
        AliasResolveStatus.failed => Icon(
          Icons.error_outline,
          size: _statusIndicatorSize,
          color: Theme.of(context).colorScheme.error,
        ),
        AliasResolveStatus.resolved => _CurrencyIcons(
          currencies: selection?.addresses.keys.toList() ?? const [],
        ),
      },
      onTap: selection == null ? null : () => _openAliasAddresses(context, selection),
    );
  }

  void _openAliasAddresses(BuildContext context, AliasSelection selection) {
    Navigator.of(context).push(sheetPageRoute((_) => AliasAddressesPage(alias: selection)));
  }

  static String _shorten(String address) => address.length <= _addressHead + _addressTail + 3
      ? address
      : "${address.substring(0, _addressHead)}...${address.substring(address.length - _addressTail)}";
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile, required this.addressCount, required this.onSend});

  final ContactProfile profile;
  final int addressCount;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final fallback = Container(
      width: _avatarSize,
      height: _avatarSize,
      decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
      child: Icon(Icons.person, color: colors.onPrimary, size: _avatarSize * _avatarIconScale),
    );

    final imageUrl = profile.imageUrl;
    final avatar = imageUrl == null || imageUrl.isEmpty
        ? fallback
        : ClipOval(
            child: CakeImageWidget(
              imageUrl: imageUrl,
              width: _avatarSize,
              height: _avatarSize,
              fit: BoxFit.cover,
              errorWidget: fallback,
            ),
          );

    return ListItemStyleWrapper(
      isFirstInSection: true,
      isLastInSection: true,
      height: _headerHeight,
      builder: (context, textStyle, labelStyle) => Row(
        children: [
          avatar,
          const SizedBox(width: _avatarTextSpacing),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(profile.name, style: textStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  _addressCountText(addressCount),
                  style: labelStyle.copyWith(fontSize: _countFontSize),
                ),
              ],
            ),
          ),
          Material(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(_sendPillRadius),
            child: InkWell(
              key: ContactDetailsKeys.send,
              borderRadius: BorderRadius.circular(_sendPillRadius),
              onTap: onSend,
              child: Padding(
                padding: _sendPillPadding,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.send, size: _sendIconSize, color: colors.primary),
                    const SizedBox(width: _sendIconSpacing),
                    Text(_sendText, style: textStyle.copyWith(color: colors.primary)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrencyIcons extends StatelessWidget {
  const _CurrencyIcons({required this.currencies});

  final List<CryptoCurrency> currencies;

  @override
  Widget build(BuildContext context) {
    final shown = currencies.where((c) => c.iconPath != null).take(_maxCurrencyIcons).toList();
    if (shown.isEmpty) return const SizedBox.shrink();

    const step = _currencyIconSize - _currencyIconOverlap;
    return SizedBox(
      width: _currencyIconSize + step * (shown.length - 1),
      height: _currencyIconSize,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: step * i,
              child: CakeImageWidget(
                imageUrl: shown[i].iconPath,
                width: _currencyIconSize,
                height: _currencyIconSize,
              ),
            ),
        ],
      ),
    );
  }
}

class _TopBarIcon extends StatelessWidget {
  const _TopBarIcon({required this.icon, required this.tooltip, super.key, this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: _topBarIconSize),
      color: colors.primary,
      disabledColor: colors.onSurfaceVariant,
      style: IconButton.styleFrom(backgroundColor: colors.surfaceContainer),
    );
  }
}
