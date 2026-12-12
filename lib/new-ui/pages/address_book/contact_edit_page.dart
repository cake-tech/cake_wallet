import "package:cake_wallet/new-ui/model/address_book/contact_profile.dart";
import "package:cake_wallet/new-ui/pages/address_book/address_lookup_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/address_book/contact_avatar_button.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/compact_icon_button.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/inline_progress_indicator.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_flow.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_page_scaffold.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_top_bar.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/contact_edit/contact_edit_cubit.dart";
import "package:cake_wallet/new-ui/widgets/list_section_header.dart";
import "package:cake_wallet/src/screens/contact/contact_list_page.dart" show DialogService;
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_text_field_widget.dart";
import "package:cake_wallet/utils/show_bar.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";

// TODO(serhii): localization.
const _nameLabelText = "Name";
const _aliasesSectionText = "Aliases";
const _manualAddressesSectionText = "Manual addresses";
const _deleteContactText = "Delete Contact";
const _addText = "Add address or alias";
const _saveText = "Save";
const _pasteText = "Paste address";
const _removeText = "Remove";
const _saveFailedText = "Couldn't save contact";
const _deleteFailedText = "Couldn't delete contact";
const _clipboardEmptyText = "Clipboard is empty";

String _invalidAddressText(CryptoCurrency c) => "Not a valid ${c.title} address";

const _topSpacing = 8.0;
const _avatarSpacing = 20.0;
const _sectionSpacing = 20.0;
const _nameFieldHeight = 58.0;
const _currencyIconSize = 24.0;
const _currencyChevronSize = 16.0;
const _currencyPickerPadding = EdgeInsets.symmetric(horizontal: 6, vertical: 4);
const _currencyPickerRadius = 14.0;
const _addressRowPadding = EdgeInsets.symmetric(vertical: 4);
const _addressTextSpacing = 12.0;
const _currencyLabelFontSize = 11.0;
const _deleteRowHeight = 52.0;

abstract final class ContactEditKeys {
  static const avatar = ValueKey("contact_edit_avatar");
  static const add = ValueKey("contact_edit_add");
  static const save = ValueKey("contact_edit_save");
  static const name = "contact_edit_name";
  static const delete = ValueKey("contact_edit_delete");

  static String alias(int index) => "contact_edit_alias_$index";

  static ValueKey<String> address(int index) => ValueKey("contact_edit_address_$index");
}

class ContactEditPage extends StatefulWidget {
  const ContactEditPage({super.key});

  @override
  State<ContactEditPage> createState() => _ContactEditPageState();
}

class _ContactEditPageState extends State<ContactEditPage> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: context.read<ContactEditCubit>().state.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _editAvatar() {
    // TODO(serhii): avatar picker.
  }

  void _add() {
    final cubit = context.read<ContactEditCubit>();

    Navigator.of(context).push(
      sheetPageRoute(
        (routeContext) => AddressLookupPage(
          onContinue: (selection) {
            cubit.addSelection(selection);
            Navigator.of(routeContext).pop();
          },
        ),
      ),
    );
  }

  Future<void> _pasteAddress(int index, CryptoCurrency currency) async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? "";
    if (!mounted) return;

    if (text.isEmpty) {
      await showBar<void>(context, _clipboardEmptyText);
      return;
    }
    if (!context.read<ContactEditCubit>().replaceAddress(index, text)) {
      await showBar<void>(context, _invalidAddressText(currency));
    }
  }

  Future<void> _save() async {
    final saved = await context.read<ContactEditCubit>().save();
    if (!mounted) return;

    if (saved) {
      Navigator.of(context).pop();
    } else {
      await showBar<void>(context, _saveFailedText);
    }
  }

  Future<void> _delete() async {
    final confirmed = await DialogService.showAlertDialog(context);
    if (!confirmed || !mounted) return;

    final deleted = await context.read<ContactEditCubit>().delete();
    if (!mounted) return;

    if (!deleted) await showBar<void>(context, _deleteFailedText);
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ContactEditCubit, ContactEditState>(
    builder: (context, state) {
      final cubit = context.read<ContactEditCubit>();

      return SheetPageScaffold(
        topBar: SheetTopBar(
          leading: SheetTopBarLeading.closePage,
          actions: [
            SheetTopBarButton(
              key: ContactEditKeys.add,
              icon: Icons.add,
              semanticLabel: _addText,
              onPressed: state.isBusy ? null : _add,
            ),
            SheetTopBarButton(
              key: ContactEditKeys.save,
              icon: Icons.check,
              semanticLabel: _saveText,
              isLoading: state.status == ContactEditStatus.saving,
              onPressed: state.canSave ? _save : null,
            ),
          ],
        ),
        topSpacing: _topSpacing,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ContactAvatarButton(
                buttonKey: ContactEditKeys.avatar,
                imageUrl: state.imageUrl,
                onTap: _editAvatar,
              ),
            ),
            const SizedBox(height: _avatarSpacing),
            ListItemTextFieldWidget(
              keyValue: ContactEditKeys.name,
              testId: ContactEditKeys.name,
              label: _nameLabelText,
              controller: _nameController,
              onChanged: cubit.setName,
              isFirstInSection: true,
              isLastInSection: true,
              height: _nameFieldHeight,
            ),
            if (state.aliases.isNotEmpty) ...[
              const SizedBox(height: _sectionSpacing),
              const ListSectionHeader(_aliasesSectionText),
              for (var i = 0; i < state.aliases.length; i++)
                _aliasRow(context, state.aliases[i], i, state.aliases.length),
            ],
            if (state.addresses.isNotEmpty) ...[
              const SizedBox(height: _sectionSpacing),
              const ListSectionHeader(_manualAddressesSectionText),
              for (var i = 0; i < state.addresses.length; i++)
                _EditableAddressRow(
                  key: ContactEditKeys.address(i),
                  address: state.addresses[i],
                  options: cubit.currencyOptions(i),
                  isFirst: i == 0,
                  isLast: i == state.addresses.length - 1,
                  onCurrencyChanged: (c) => cubit.setAddressCurrency(i, c),
                  onPaste: () => _pasteAddress(i, state.addresses[i].currency),
                  onRemove: () => cubit.removeAddress(i),
                ),
            ],
            const SizedBox(height: _sectionSpacing),
            _DeleteContactRow(
              isLoading: state.status == ContactEditStatus.deleting,
              onTap: state.isBusy ? null : _delete,
            ),
          ],
        ),
      );
    },
  );

  Widget _aliasRow(BuildContext context, ContactAlias alias, int index, int count) =>
      ListItemRegularRowWidget(
        keyValue: ContactEditKeys.alias(index),
        testId: ContactEditKeys.alias(index),
        label: alias.source.label,
        subtitle: alias.handle,
        iconPath: alias.source.iconPath,
        showArrow: false,
        isFirstInSection: index == 0,
        isLastInSection: index == count - 1,
        trailingWidget: CompactIconButton(
          icon: Icons.delete_outline,
          tooltip: _removeText,
          color: Theme.of(context).colorScheme.error,
          onPressed: () => context.read<ContactEditCubit>().removeAlias(index),
        ),
      );
}

class _EditableAddressRow extends StatelessWidget {
  const _EditableAddressRow({
    required this.address,
    required this.options,
    required this.isFirst,
    required this.isLast,
    required this.onCurrencyChanged,
    required this.onPaste,
    required this.onRemove,
    super.key,
  });

  final EditAddress address;
  final List<CryptoCurrency> options;
  final bool isFirst;
  final bool isLast;
  final ValueChanged<CryptoCurrency> onCurrencyChanged;
  final VoidCallback onPaste;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListItemStyleWrapper(
      isFirstInSection: isFirst,
      isLastInSection: isLast,
      builder: (context, textStyle, labelStyle) => Padding(
        padding: _addressRowPadding,
        child: Row(
          children: [
            _CurrencyPicker(
              current: address.currency,
              options: options,
              onSelected: onCurrencyChanged,
            ),
            const SizedBox(width: _addressTextSpacing),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    address.currency.fullName ?? address.currency.title,
                    style: labelStyle.copyWith(fontSize: _currencyLabelFontSize),
                  ),
                  Text(address.address, style: textStyle),
                ],
              ),
            ),
            CompactIconButton(
              icon: Icons.content_paste,
              tooltip: _pasteText,
              color: colors.primary,
              onPressed: onPaste,
            ),
            CompactIconButton(
              icon: Icons.delete_outline,
              tooltip: _removeText,
              color: colors.error,
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

class _CurrencyPicker extends StatelessWidget {
  const _CurrencyPicker({required this.current, required this.options, required this.onSelected});

  final CryptoCurrency current;
  final List<CryptoCurrency> options;
  final ValueChanged<CryptoCurrency> onSelected;

  Widget _icon(CryptoCurrency currency) => currency.iconPath != null
      ? CakeImageWidget(
          imageUrl: currency.iconPath,
          width: _currencyIconSize,
          height: _currencyIconSize,
        )
      : const SizedBox.square(dimension: _currencyIconSize);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final canChange = options.length > 1;

    final pill = Container(
      padding: _currencyPickerPadding,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(_currencyPickerRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _icon(current),
          if (canChange)
            Icon(
              Icons.keyboard_arrow_down,
              size: _currencyChevronSize,
              color: colors.onSurfaceVariant,
            ),
        ],
      ),
    );

    if (!canChange) return pill;

    return PopupMenuButton<CryptoCurrency>(
      initialValue: current,
      onSelected: onSelected,
      padding: EdgeInsets.zero,
      itemBuilder: (_) => [
        for (final option in options)
          PopupMenuItem(
            value: option,
            child: Row(
              children: [
                _icon(option),
                const SizedBox(width: _addressTextSpacing),
                Text(option.fullName ?? option.title),
              ],
            ),
          ),
      ],
      child: pill,
    );
  }
}

class _DeleteContactRow extends StatelessWidget {
  const _DeleteContactRow({required this.isLoading, this.onTap});

  final bool isLoading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListItemStyleWrapper(
      key: ContactEditKeys.delete,
      isFirstInSection: true,
      isLastInSection: true,
      height: _deleteRowHeight,
      onTap: onTap,
      builder: (context, textStyle, _) => Row(
        children: [
          Expanded(
            child: Text(_deleteContactText, style: textStyle.copyWith(color: colors.error)),
          ),
          if (isLoading) const InlineProgressIndicator(),
        ],
      ),
    );
  }
}
