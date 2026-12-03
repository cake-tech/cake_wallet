import "package:cake_wallet/core/wallet_name_validator.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/image_widgets/wallet_icon_widget.dart";
import "package:cake_wallet/new-ui/widgets/wallet_icon_editor.dart";
import "package:cake_wallet/src/screens/base_page.dart";
import "package:cake_wallet/src/widgets/base_text_form_field.dart";
import "package:cake_wallet/src/widgets/primary_button.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:cake_wallet/view_model/wallet_list/wallet_group_edit/wallet_group_edit_bloc.dart";
import "package:cake_wallet/view_model/wallet_list/wallet_group_edit/wallet_group_edit_event.dart";
import "package:cake_wallet/view_model/wallet_list/wallet_group_edit/wallet_group_edit_state.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

abstract final class _Strings {
  static String deleteConfirmation(String name) => "Do you want to delete the wallet $name?";
}

abstract final class _Keys {
  static const deleteButton = ValueKey("wallet_edit_page_delete_button_key");
  static const confirmDeleteButton = ValueKey("wallet_edit_page_confirm_delete_button_key");
  static const cancelDeleteButton = ValueKey("wallet_edit_page_cancel_delete_button_key");
}

class WalletEditPage extends BasePage {
  WalletEditPage()
      : _formKey = GlobalKey<FormState>(),
        _labelController = TextEditingController();

  final GlobalKey<FormState> _formKey;
  final TextEditingController _labelController;

  @override
  String get title => S.current.wallet_list_edit_wallet;

  Future<void> _confirmDelete(BuildContext context, WalletEditState state) async {
    final bloc = context.read<WalletEditBloc>();
    var confirmed = false;

    await showPopUp<void>(
      context: context,
      builder: (dialogContext) => AlertWithTwoActions(
        alertRightActionButtonKey: _Keys.confirmDeleteButton,
        alertLeftActionButtonKey: _Keys.cancelDeleteButton,
        alertTitle: S.of(dialogContext).delete_wallet,
        alertContent: _Strings.deleteConfirmation(state.displayName),
        leftButtonText: S.of(dialogContext).cancel,
        rightButtonText: S.of(dialogContext).delete,
        actionLeftButton: () => Navigator.of(dialogContext).pop(),
        actionRightButton: () {
          confirmed = true;
          Navigator.of(dialogContext).pop();
        },
      ),
    );

    if (confirmed) bloc.add(WalletEditDeleteConfirmed());
  }

  @override
  Widget body(BuildContext context) => MultiBlocListener(
        listeners: [
          BlocListener<WalletEditBloc, WalletEditState>(
            listenWhen: (prev, curr) =>
                prev.group?.groupName == null && curr.group?.groupName != null,
            listener: (context, state) => _labelController.text = state.group!.groupName!,
          ),
          BlocListener<WalletEditBloc, WalletEditState>(
            listenWhen: (prev, curr) => prev.error != curr.error,
            listener: (context, state) => _formKey.currentState?.validate(),
          ),
          BlocListener<WalletEditBloc, WalletEditState>(
            listenWhen: (prev, curr) => !prev.closeRequested && curr.closeRequested,
            listener: (context, state) => Navigator.of(context).pop(),
          ),
          BlocListener<WalletEditBloc, WalletEditState>(
            listenWhen: (prev, curr) =>
                prev.deleteConfirmationRequests != curr.deleteConfirmationRequests,
            listener: _confirmDelete,
          ),
          BlocListener<WalletEditBloc, WalletEditState>(
            listenWhen: (prev, curr) =>
                prev.deleteResult != curr.deleteResult &&
                curr.deleteResult == WalletEditDeleteResult.success,
            listener: (context, state) => Navigator.of(context).pop(),
          ),
        ],
        child: Form(
          key: _formKey,
          child: Container(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BlocBuilder<WalletEditBloc, WalletEditState>(
                            buildWhen: (p, c) =>
                                p.group?.displayIcon != c.group?.displayIcon ||
                                p.canEditIcon != c.canEditIcon,
                            builder: (context, state) => state.canEditIcon
                                ? WalletIconEditor(
                                    icon: state.group?.displayIcon,
                                    emojiOnly: true,
                                    onChanged: (icon) => context
                                        .read<WalletEditBloc>()
                                        .add(WalletEditIconChanged(icon)),
                                  )
                                : Center(
                                    child: WalletIconAvatar(
                                      icon: state.group?.displayIcon,
                                      contentSize: 80,
                                    ),
                                  ),
                          ),
                          BlocBuilder<WalletEditBloc, WalletEditState>(
                            buildWhen: (p, c) =>
                                p.error != c.error || p.deleteErrorMessage != c.deleteErrorMessage,
                            builder: (context, state) {
                              final message = switch (state.error) {
                                WalletEditError.iconFailed => S.of(context).unknown_error,
                                WalletEditError.deleteFailed => S
                                    .of(context)
                                    .wallet_list_failed_to_remove(
                                      state.displayName,
                                      state.deleteErrorMessage ?? "",
                                    ),
                                _ => null,
                              };
                              if (message == null) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  message,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                        color: Theme.of(context).colorScheme.error,
                                      ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 32),
                          BaseTextFormField(
                            key: const ValueKey("wallet_edit_page_name_input_key"),
                            controller: _labelController,
                            hintText: S.of(context).wallet_list_wallet_name,
                            validator: (value) {
                              final localError = WalletNameValidator()(value);
                              if (localError != null) return localError;

                              return switch (context.read<WalletEditBloc>().state.error) {
                                WalletEditError.nameTaken => S.of(context).wallet_name_exists,
                                WalletEditError.renameFailed => S.of(context).unknown_error,
                                _ => null,
                              };
                            },
                            onChanged: (value) =>
                                context.read<WalletEditBloc>().add(WalletEditNameChanged(value)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                BlocBuilder<WalletEditBloc, WalletEditState>(
                  buildWhen: (prev, curr) =>
                      prev.canSubmitRename != curr.canSubmitRename ||
                      prev.canDelete != curr.canDelete ||
                      prev.isDeleting != curr.isDeleting,
                  builder: (context, state) => Row(
                    spacing: 16,
                    children: [
                      Flexible(
                        child: LoadingPrimaryButton(
                          key: _Keys.deleteButton,
                          isDisabled: !state.canDelete,
                          isLoading: state.isDeleting,
                          onPressed: () =>
                              context.read<WalletEditBloc>().add(WalletEditDeleteRequested()),
                          text: S.of(context).delete,
                          color: Theme.of(context).colorScheme.errorContainer,
                          textColor: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                      Flexible(
                        child: LoadingPrimaryButton(
                          key: const ValueKey("wallet_edit_page_save_button_key"),
                          isDisabled: !state.canSubmitRename || state.isDeleting,
                          onPressed: () {
                            if (_formKey.currentState?.validate() ?? false) {
                              context.read<WalletEditBloc>().add(WalletEditRenameSubmitted());
                            }
                          },
                          text: S.of(context).save,
                          color: Theme.of(context).colorScheme.primary,
                          textColor: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
