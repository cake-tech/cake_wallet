import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/model/address_book/shorten_address.dart";
import "package:cake_wallet/new-ui/pages/address_book/alias_addresses_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_edit_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/address_book/contact_avatar.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/currency_icon_stack.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/inline_progress_indicator.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_flow.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_page_scaffold.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_top_bar.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_details/contact_details_cubit.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_edit/contact_edit_cubit.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

// TODO(serhii): localization.
const _aliasesSectionText = "Aliases";
const _manualAddressesSectionText = "Manual addresses";
const _sendText = "Send";
const _refreshText = "Refresh aliases";
const _editText = "Edit contact";

String _addressCountText(int count) => count == 1 ? "1 address" : "$count addresses";

const _headerSpacing = 20.0;
const _headerHeight = 64.0;
const _avatarSize = 40.0;
const _avatarTextSpacing = 12.0;
const _countFontSize = 12.0;
const _sendPillPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
const _sendPillRadius = 12.0;
const _sendIconSize = 16.0;
const _sendIconSpacing = 6.0;
const _maxCurrencyIcons = 4;
const _statusIndicatorSize = 14.0;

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
    listener: (context, _) => closeSheet(context),
    builder: (context, state) {
      final profile = state.profile;

      return SheetPageScaffold(
        topBar: _buildTopBar(context, state),
        body: Column(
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
                        subtitle: shortenAddress(contact.address),
                        iconPath: contact.type.iconPath,
                        copyableText: contact.address,
                        showArrow: false,
                      ),
                  ],
              },
            ),
          ],
        ),
      );
    },
  );

  Widget _buildTopBar(BuildContext context, ContactDetailsState state) {
    final cubit = context.read<ContactDetailsCubit>();

    return SheetTopBar(
      leading: SheetTopBarLeading.closeSheet,
      actions: [
        if (state.profile.aliases.isNotEmpty)
          SheetTopBarButton(
            key: ContactDetailsKeys.refresh,
            icon: Icons.refresh,
            semanticLabel: _refreshText,
            onPressed: state.isResolving ? null : cubit.resolveAliases,
          ),
        SheetTopBarButton(
          key: ContactDetailsKeys.edit,
          icon: Icons.edit_outlined,
          semanticLabel: _editText,
          onPressed: () => _openEdit(context, state.profile),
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
        AliasResolveStatus.resolving => const InlineProgressIndicator(size: _statusIndicatorSize),
        AliasResolveStatus.failed => Icon(
          Icons.error_outline,
          size: _statusIndicatorSize,
          color: Theme.of(context).colorScheme.error,
        ),
        AliasResolveStatus.resolved => CurrencyIconStack(
          currencies: selection?.addresses.keys.toList() ?? const [],
          maxIcons: _maxCurrencyIcons,
          showOverflowCount: false,
        ),
      },
      onTap: selection == null ? null : () => _openAliasAddresses(context, selection),
    );
  }

  void _openEdit(BuildContext context, ContactProfile profile) => Navigator.of(context).push(
    sheetPageRoute(
      (_) => BlocProvider<ContactEditCubit>(
        create: (_) => getIt.get<ContactEditCubit>(param1: profile),
        child: const ContactEditPage(),
      ),
    ),
  );

  void _openAliasAddresses(BuildContext context, AliasSelection selection) =>
      Navigator.of(context).push(sheetPageRoute((_) => AliasAddressesPage(alias: selection)));
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.profile, required this.addressCount, required this.onSend});

  final ContactProfile profile;
  final int addressCount;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListItemStyleWrapper(
      isFirstInSection: true,
      isLastInSection: true,
      height: _headerHeight,
      builder: (context, textStyle, labelStyle) => Row(
        children: [
          ContactAvatar(imageUrl: profile.imageUrl, size: _avatarSize),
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
