import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/src/widgets/rounded_checkbox.dart';
import 'package:cake_wallet/src/widgets/section_divider.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/utils/test_id.dart";
import 'package:cake_wallet/view_model/dashboard/receive_option_view_model.dart';
import 'package:cw_core/receive_page_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart';

class ReceiveAddressTypeSelector extends StatefulWidget {
  const ReceiveAddressTypeSelector(
      {super.key, required this.receiveOptionViewModel, required this.lightningMode});

  final ReceiveOptionViewModel receiveOptionViewModel;
  final bool lightningMode;

  static const otherOptionsExpandDuration = Duration(milliseconds: 300);
  static const otherOptionsTreshold = 3;

  @override
  State<ReceiveAddressTypeSelector> createState() => _ReceiveAddressTypeSelectorState();
}

class _ReceiveAddressTypeSelectorState extends State<ReceiveAddressTypeSelector> {
  late bool _otherOptionsExpanded;

  @override
  void initState() {
    super.initState();
    _otherOptionsExpanded = !widget.receiveOptionViewModel.selectedReceiveOption.isCommon;
  }

  @override
  Widget build(BuildContext context) {
    return Observer(builder: (final _) {
    final commonOptions = widget.receiveOptionViewModel.options
        .where((element) =>
            element.isCommon ||
            widget.receiveOptionViewModel.options.length <=
                ReceiveAddressTypeSelector.otherOptionsTreshold)
        .toList();
    commonOptions.sort(
      (a, b) {
        if (widget.lightningMode && a.value.contains("Lightning")) return -1;
        if (widget.lightningMode && b.value.contains("Lightning")) return 1;
        if (!widget.lightningMode && a.value.contains("Standard")) return -1;
        if (!widget.lightningMode && b.value.contains("Standard")) return 1;
        return a.value.compareTo(b.value);
      },
    );
    final otherOptions = widget.receiveOptionViewModel.options
        .where((element) =>
            !element.isCommon &&
            widget.receiveOptionViewModel.options.length >
                ReceiveAddressTypeSelector.otherOptionsTreshold)
        .toList();

    return SafeArea(
      child: Container(
          width: MediaQuery.of(context).size.width,
          decoration: RoundedDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20), bottom: Radius.zero),
          ),
          child: ListView(
            controller: ModalScrollController.of(context),
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              ModalTopBar(
                  testId: "receive_address_type_selector_top_bar",
                  title: S.of(context).address_type,
                  leadingIcon: Icon(Icons.close),
                  leadingSemanticLabel: S.of(context).close,
                  onLeadingPressed: Navigator.of(context).pop,
                  onTrailingPressed: () {}),
              SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0),
                child: Container(
                  decoration: RoundedDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    physics: NeverScrollableScrollPhysics(),
                    itemCount: commonOptions.length,
                    itemBuilder: (context, index) {
                      final opt = commonOptions[index];

                      return ReceiveAddressTypeRow(
                        key: ValueKey("receive_address_type_common_${index}_key"),
                        option: opt,
                        roundedTop: index == 0,
                        roundedBottom: index == commonOptions.length - 1,
                        selected: widget.receiveOptionViewModel.selectedReceiveOption == opt,
                        onItemTap: () {
                          Navigator.of(context).pop(opt);
                        },
                        receiveOptionViewModel: widget.receiveOptionViewModel,
                      );
                    },
                    separatorBuilder: (context, index) {
                      if ((widget.receiveOptionViewModel.selectedReceiveOption ==
                              commonOptions[index]) ||
                          (index != commonOptions.length - 1 &&
                              widget.receiveOptionViewModel.selectedReceiveOption ==
                                  commonOptions[index + 1])) return Container();

                      return Padding(
                        padding: const EdgeInsets.only(left: 44.0, right: 36.0),
                        child: HorizontalSectionDivider(),
                      );
                    },
                  ),
                ),
              ),
              if (otherOptions.isNotEmpty) ...[
                SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Container(
                    decoration: RoundedDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      children: [
                        Material(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          shape: RoundedBorder(borderRadius: BorderRadius.vertical(
                              top: Radius.circular(20),
                              bottom: _otherOptionsExpanded ? Radius.zero : Radius.circular(20))),
                          child: MergeSemantics(
                            child: Semantics(
                              button: true,
                              expanded: _otherOptionsExpanded,
                              child: InkWell(
                                highlightColor:
                                    Theme.of(context).colorScheme.surfaceContainerHighest,
                                customBorder: RoundedBorder(borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(20),
                                    bottom: !_otherOptionsExpanded
                                        ? Radius.zero
                                        : Radius.circular(20))),
                                onTap: () {
                                  setState(() {
                                    _otherOptionsExpanded = !_otherOptionsExpanded;
                                  });
                                },
                                child: Container(
                                  height: 64.0,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 18.0),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          S.of(context).more_options,
                                          style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w400,
                                              color: Theme.of(context).colorScheme.primary),
                                        ),
                                        ExcludeSemantics(
                                          child: AnimatedRotation(
                                              duration: ReceiveAddressTypeSelector
                                                  .otherOptionsExpandDuration,
                                              turns: _otherOptionsExpanded ? 0.0 : 0.5,
                                              curve: Curves.easeOut,
                                              child: CakeImageWidget(
                                                  imageUrl: "assets/new-ui/dropdown_arrow.svg")),
                                        )
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_otherOptionsExpanded)
                          Padding(
                            padding: const EdgeInsets.only(left: 44.0, right: 36.0),
                            child: HorizontalSectionDivider(),
                          ),
                        AnimatedSize(
                          duration: ReceiveAddressTypeSelector.otherOptionsExpandDuration,
                          curve: Curves.easeOut,
                          alignment: Alignment.topCenter,
                          // Collapsed to zero height: keep the options out of
                          // the semantics tree so they cannot be focused.
                          child: ExcludeSemantics(
                            excluding: !_otherOptionsExpanded,
                            child: Container(
                              height: _otherOptionsExpanded ? null : 0,
                              child: ListView.separated(
                                shrinkWrap: true,
                                padding: EdgeInsets.zero,
                                physics: NeverScrollableScrollPhysics(),
                                itemCount: otherOptions.length,
                                itemBuilder: (context, index) {
                                  final opt = otherOptions[index];

                                  return ReceiveAddressTypeRow(
                                    key: ValueKey("receive_address_type_other_${index}_key"),
                                    option: opt,
                                    roundedTop: false,
                                    roundedBottom: index == otherOptions.length - 1,
                                    selected:
                                        widget.receiveOptionViewModel.selectedReceiveOption == opt,
                                    onItemTap: () {
                                      Navigator.of(context).pop(opt);
                                    },
                                    receiveOptionViewModel: widget.receiveOptionViewModel,
                                  );
                                },
                                separatorBuilder: (context, index) {
                                  if ((widget.receiveOptionViewModel.selectedReceiveOption ==
                                          otherOptions[index]) ||
                                      (index != otherOptions.length - 1 &&
                                          widget.receiveOptionViewModel.selectedReceiveOption ==
                                              otherOptions[index + 1])) return Container();

                                  return Padding(
                                    padding: const EdgeInsets.only(left: 44.0, right: 36.0),
                                    child: HorizontalSectionDivider(),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              SizedBox(height: 24),
            ],
          )),
    );
    });
  }
}

class ReceiveAddressTypeRow extends StatelessWidget {
  const ReceiveAddressTypeRow(
      {super.key,
      required this.option,
      required this.roundedTop,
      required this.roundedBottom,
      required this.selected,
      required this.onItemTap,
      required this.receiveOptionViewModel});

  final ReceivePageOption option;
  final bool roundedTop;
  final bool roundedBottom;
  final bool selected;
  final VoidCallback onItemTap;
  final ReceiveOptionViewModel receiveOptionViewModel;

  static const iconSize = 24.0;
  static const rowHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    String? iconPath = option.iconPath;
    if (iconPath != null &&
        receiveOptionViewModel.walletTypeString == "Litecoin" &&
        option.value.contains("Standard")) {
      iconPath = "assets/new-ui/address-type-picker-icons/litecoin.svg";
    }
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      shape: RoundedBorder(borderRadius: BorderRadius.vertical(
        top: roundedTop ? Radius.circular(20) : Radius.zero,
        bottom: roundedBottom ? Radius.circular(20) : Radius.zero,
      )),
      // The row itself carries the selection state; the checkbox next to it is
      // only a visual echo of it and must not be announced separately.
      child: MergeSemantics(
        child: Semantics(
          identifier: TestId.fromKey(key),
          selected: selected,
          inMutuallyExclusiveGroup: true,
          child: InkWell(
            onTap: onItemTap,
            child: Container(
              height: rowHeight,
              decoration: RoundedDecoration(
                  color: selected
                      ? Theme.of(context).colorScheme.surfaceContainerHighest
                      : Colors.transparent,
                  borderRadius: BorderRadius.vertical(
                    top: roundedTop ? Radius.circular(20) : Radius.zero,
                    bottom: roundedBottom ? Radius.circular(20) : Radius.zero,
                  )),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    Row(
                      children: [
                        if (iconPath != null)
                          ExcludeSemantics(
                            child: CakeImageWidget(
                              imageUrl: iconPath!,
                              width: iconSize,
                              height: iconSize,
                              colorFilter: ColorFilter.mode(
                                  Theme.of(context).colorScheme.onSurfaceVariant, BlendMode.srcIn),
                            ),
                          )
                        else
                          Container(width: iconSize, height: iconSize),
                        Padding(
                          padding: const EdgeInsets.all(10.0),
                          child: Column(
                            mainAxisSize: MainAxisSize.max,
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                option.value,
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                    color: Theme.of(context).colorScheme.onSurface),
                              ),
                              if (option.description != null)
                                Text(
                                  option.description!,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w400,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                                )
                            ],
                          ),
                        )
                      ],
                    ),
                    ExcludeSemantics(child: RoundedCheckbox(value: selected))
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
