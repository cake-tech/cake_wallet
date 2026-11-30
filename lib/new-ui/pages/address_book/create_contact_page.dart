import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/address_book/address_lookup_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_flow.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/new_contact/contact_draft_cubit.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_text_field_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/utils/show_bar.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

// TODO(serhii): localization.
const _nameLabelText = "Name";
const _manualAddressesText = "Manual Addresses";
const _aliasesText = "Aliases";
const _addAnotherAddressText = "Add another address";
const _createContactText = "Create Contact";
const _editAvatarText = "Edit";
const _saveFailedText = "Couldn't save the contact. Please try again.";

const _contentPadding = EdgeInsets.symmetric(horizontal: 18);
const _topSpacing = 8.0;
const _avatarSize = 56.0;
const _photoCornerRadius = 14.0;
const _editPillSpacing = 8.0;
const _editPillPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 2);
const _editPillRadius = 12.0;
const _avatarToNameSpacing = 26.0;
const _nameToSectionsSpacing = 26.0;
const _aliasesToAddAnotherSpacing = 26.0;
const _bottomPadding = EdgeInsets.fromLTRB(18, 12, 18, 12);

const _addressHeadLength = 12;
const _addressTailLength = 8;

abstract final class CreateContactKeys {
  static const avatar = ValueKey("create_contact_avatar");
  static const name = ValueKey("create_contact_name");
  static const addAddress = "create_contact_add_address";
  static const createButton = ValueKey("create_contact_create_button");

  static String address(int index) => "create_contact_address_$index";

  static String alias(int index) => "create_contact_alias_$index";
}

class CreateContactPage extends StatefulWidget {
  const CreateContactPage({super.key});

  @override
  State<CreateContactPage> createState() => _CreateContactPageState();
}

class _CreateContactPageState extends State<CreateContactPage> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: context.read<ContactDraftCubit>().state.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context, rootNavigator: true).pop();

  void _openHelp() {
    // TODO: help sheet.
  }

  void _editAvatar() {
    // TODO: avatar picker (icon / color / photo).
  }

  void _addAddress() {
    final draft = context.read<ContactDraftCubit>();
    Navigator.of(context).push(
      sheetPageRoute(
        (routeContext) => AddressLookupPage(
          onContinue: (selection) {
            draft.addSelection(selection);
            Navigator.of(routeContext).pop();
          },
        ),
      ),
    );
  }

  Future<void> _save() async {
    final saved = await context.read<ContactDraftCubit>().save();
    if (!mounted) return;

    if (saved) {
      Navigator.of(context, rootNavigator: true).pop();
    } else {
      await showBar<void>(context, _saveFailedText);
    }
  }

  static String _shorten(String address) =>
      address.length <= _addressHeadLength + _addressTailLength + 1
      ? address
      : "${address.substring(0, _addressHeadLength)}…"
            "${address.substring(address.length - _addressTailLength)}";

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return BlocConsumer<ContactDraftCubit, ContactDraftState>(
      listenWhen: (previous, current) => previous.name != current.name,
      listener: (context, state) {
        if (_nameController.text.isEmpty && state.name.isNotEmpty) {
          _nameController.text = state.name;
        }
      },
      builder: (context, state) => Column(
        children: [
          ModalTopBar(
            title: "",
            leadingIcon: const Icon(Icons.close),
            leadingSemanticLabel: S.of(context).close,
            onLeadingPressed: _close,
            trailingIcon: const Icon(Icons.question_mark),
            trailingSemanticLabel: S.of(context).help,
            onTrailingPressed: _openHelp,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: _contentPadding,
              child: Column(
                children: [
                  const SizedBox(height: _topSpacing),
                  _AvatarButton(imageUrl: state.imageUrl, onTap: _editAvatar),
                  const SizedBox(height: _avatarToNameSpacing),
                  ListItemTextFieldWidget(
                    key: CreateContactKeys.name,
                    keyValue: CreateContactKeys.name.value,
                    testId: CreateContactKeys.name.value,
                    label: _nameLabelText,
                    controller: _nameController,
                    onChanged: context.read<ContactDraftCubit>().setName,
                    onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
                    isFirstInSection: true,
                    isLastInSection: true,
                    textInputAction: TextInputAction.done,
                    unfocusOnTapOutside: true,
                  ),
                  const SizedBox(height: _nameToSectionsSpacing),
                  NewListSections(
                    showHeader: true,
                    sectionSpacing: _aliasesToAddAnotherSpacing,
                    sections: {
                      if (state.aliases.isNotEmpty)
                        _aliasesText: [
                          for (var i = 0; i < state.aliases.length; i++)
                            ListItemRegularRow(
                              keyValue: CreateContactKeys.alias(i),
                              testId: CreateContactKeys.alias(i),
                              label: state.aliases[i].source.label,
                              subtitle: state.aliases[i].handle,
                              iconPath: state.aliases[i].source.iconPath,
                              showArrow: false,
                            ),
                        ],
                      if (state.addresses.isNotEmpty)
                        _manualAddressesText: [
                          for (var i = 0; i < state.addresses.length; i++)
                            ListItemRegularRow(
                              keyValue: CreateContactKeys.address(i),
                              testId: CreateContactKeys.address(i),
                              label:
                                  state.addresses[i].currency.fullName ??
                                  state.addresses[i].currency.title,
                              secondaryLabel: state.addresses[i].currency.tag,
                              subtitle: _shorten(state.addresses[i].address),
                              iconPath: state.addresses[i].currency.iconPath,
                              showArrow: false,
                            ),
                        ],
                      "": [
                        ListItemRegularRow(
                          keyValue: CreateContactKeys.addAddress,
                          height: 48,
                          testId: CreateContactKeys.addAddress,
                          label: _addAnotherAddressText,
                          foregroundColor: theme.colorScheme.primary,
                          showArrow: false,
                          onTap: _addAddress,
                        ),
                      ],
                    },
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: _bottomPadding,
            child: NewPrimaryButton(
              key: CreateContactKeys.createButton,
              onPressed: _save,
              disabled: !state.canSave,
              isLoading: state.isSaving,
              text: _createContactText,
              color: theme.colorScheme.primary,
              textColor: theme.colorScheme.onPrimary,
            ),
          ),
        ],
      ),
    );
  }
}



class _AvatarButton extends StatelessWidget {
  const _AvatarButton({required this.imageUrl, required this.onTap});

  final String? imageUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final defaultAvatar = Container(
      width: _avatarSize,
      height: _avatarSize,
      decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
      child: Icon(Icons.person, color: colors.onPrimary, size: _avatarSize * 0.55),
    );

    final avatar = imageUrl == null
        ? defaultAvatar
        : ClipRSuperellipse(
      borderRadius: BorderRadius.circular(_photoCornerRadius),
      child: CakeImageWidget(
        imageUrl: imageUrl,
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
        key: CreateContactKeys.avatar,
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
