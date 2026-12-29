import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/new-ui/widgets/keyboard_hide_overlay.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/src/screens/nodes/widgets/node_form.dart';
import 'package:cake_wallet/src/widgets/alert_with_one_action.dart';
import 'package:cake_wallet/src/widgets/alert_with_two_actions.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/node_list/node_create_or_edit_view_model.dart';
import 'package:cw_core/node.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/scrollable_with_bottom_section.dart';

class PowNodeCreateOrEditPage extends StatefulWidget {
  PowNodeCreateOrEditPage(
      {required this.nodeCreateOrEditViewModel, this.editingNode, this.isSelected});

  final NodeCreateOrEditViewModel nodeCreateOrEditViewModel;
  final Node? editingNode;
  final bool? isSelected;

  @override
  State<PowNodeCreateOrEditPage> createState() => _PowNodeCreateOrEditPageState();
}

class _PowNodeCreateOrEditPageState extends State<PowNodeCreateOrEditPage> {
  final _formKey = GlobalKey<NodeFormState>();

  @override
  void initState() {
    super.initState();
    reaction((_) => widget.nodeCreateOrEditViewModel.connectionState, (ExecutionState state) {
      if (state is ExecutedSuccessfullyState) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          showPopUp<void>(
              context: context,
              builder: (BuildContext context) => AlertWithOneAction(
                  alertTitle: S.of(context).new_node_testing,
                  alertContent: state.payload as bool
                      ? S.of(context).node_connection_successful
                      : S.of(context).node_connection_failed,
                  buttonText: S.of(context).ok,
                  buttonAction: () => Navigator.of(context).pop()));
        });
      }

      if (state is FailureState) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          showPopUp<void>(
              context: context,
              builder: (BuildContext context) {
                return AlertWithOneAction(
                    alertTitle: S.of(context).error,
                    alertContent: state.error,
                    buttonText: S.of(context).ok,
                    buttonAction: () => Navigator.of(context).pop());
              });
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: KeyboardHideOverlay(
        child: Column(
          children: [
            ModalTopBar(
              title: widget.editingNode != null ? S.current.edit_node : S.current.node_new,
              leadingIcon: Icon(Icons.arrow_back_ios_new),
              leadingSemanticLabel: S.current.seed_alert_back,
              onLeadingPressed: Navigator.of(context).pop,
              trailingIcon: CakeImageWidget(
                imageUrl: "assets/new-ui/scan.svg",
                width: 24,
                height: 24,
                colorFilter:
                    ColorFilter.mode(Theme.of(context).colorScheme.primary, BlendMode.srcIn),
              ),
              trailingSemanticLabel: S.current.scan,
              onTrailingPressed: () =>
                  widget.nodeCreateOrEditViewModel.scanQRCodeForNewNode(context),
            ),
            Expanded(
              child: Container(
                  padding: EdgeInsets.only(left: 24, right: 24),
                  child: ScrollableWithBottomSection(
                    contentPadding: EdgeInsets.only(bottom: 24.0, top: 8) +
                        MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0),
                    content: NodeForm(
                      key: _formKey,
                      nodeViewModel: widget.nodeCreateOrEditViewModel,
                    ),
                    bottomSectionPadding: EdgeInsets.only(bottom: 24) +
                        MediaQuery.paddingOf(context).copyWith(top: 0, bottom: 0),
                    bottomSection: Observer(
                        builder: (_) => Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Flexible(
                                  child: Container(
                                    padding: EdgeInsets.only(right: 8.0),
                                    child: LoadingPrimaryButton(
                                      onPressed: () async {
                                        final confirmed = await showPopUp<bool>(
                                                context: context,
                                                builder: (BuildContext context) {
                                                  return AlertWithTwoActions(
                                                      alertTitle: S.of(context).remove_node,
                                                      alertContent:
                                                          S.of(context).remove_node_message,
                                                      rightButtonText: S.of(context).remove,
                                                      leftButtonText: S.of(context).cancel,
                                                      actionRightButton: () =>
                                                          Navigator.pop(context, true),
                                                      actionLeftButton: () =>
                                                          Navigator.pop(context, false));
                                                }) ??
                                            false;

                                        if (confirmed) {
                                          await widget.editingNode!.delete();
                                          Navigator.of(context).pop();
                                        }
                                      },
                                      text: S.of(context).delete,
                                      isDisabled: !widget.nodeCreateOrEditViewModel.isReady ||
                                          (widget.isSelected ?? false),
                                      color: Theme.of(context).colorScheme.errorContainer,
                                      textColor: Theme.of(context).colorScheme.onPrimary,
                                    ),
                                  ),
                                ),
                                Flexible(
                                    child: Container(
                                  padding: EdgeInsets.only(left: 8.0),
                                  child: PrimaryButton(
                                    onPressed: () async {
                                      if (_formKey.currentState != null &&
                                          !_formKey.currentState!.validate()) {
                                        return;
                                      }

                                      await widget.nodeCreateOrEditViewModel
                                          .save(saveAsCurrent: widget.isSelected ?? false);
                                      Navigator.of(context).pop();
                                    },
                                    text: S.of(context).save,
                                    color: Theme.of(context).colorScheme.primary,
                                    textColor: Theme.of(context).colorScheme.onPrimary,
                                    isDisabled: (!widget.nodeCreateOrEditViewModel.isReady) ||
                                        (widget.nodeCreateOrEditViewModel.connectionState
                                            is IsExecutingState),
                                  ),
                                )),
                              ],
                            )),
                  )),
            ),
          ],
        ),
      ),
    );
  }
}
