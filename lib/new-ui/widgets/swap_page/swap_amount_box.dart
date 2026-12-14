import "package:cake_wallet/entities/qr_scanner.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/bloc/swap_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_address.dart";
import "package:cake_wallet/new-ui/viewmodels/swap/util/swap_source.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/modern_button.dart";
import "package:cake_wallet/new-ui/widgets/send_page/fiat_amount_bar.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/fixed_rate_explainer.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/refund_address_modal.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_address_selection_modal.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_source_selector.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/utils/decimal_input_formatter.dart";
import "package:cake_wallet/utils/payment_request.dart";
import "package:cake_wallet/utils/permission_handler.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";
import "package:permission_handler/permission_handler.dart";

class SwapAmountBox extends StatefulWidget {
  SwapAmountBox({required this.isReceiverCard, required this.bloc, this.network})
      : title = isReceiverCard ? S.current.receive : S.current.send;

  final String title;
  final bool isReceiverCard;
  final SwapBloc bloc;
  final WalletType? network;

  @override
  State<SwapAmountBox> createState() => SwapAmountBoxState();
}

class SwapAmountBoxState extends State<SwapAmountBox> {
  final amountController = TextEditingController();
  final fiatAmountController = TextEditingController();
  final amountFocusNode = FocusNode();

  bool _fiatInputMode = false;

  static const fixedRateAnimDuration = Duration(milliseconds:300);

  @override
  void initState() {
    super.initState();
    amountFocusNode.addListener(() {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<SwapBloc, SwapState>(
    listener: (context, state) {
      if (state is SwapStateWithInputs) {
        final amount = widget.isReceiverCard ? state.payoutAmount : state.depositAmount;

        final changed = _fiatInputMode
            ? double.tryParse(amount.fiatAmount.toString()) != double.tryParse(fiatAmountController.text)
            : double.tryParse(amount.cryptoAmount.toString()) != double.tryParse(amountController.text);

        if (changed) {
          amountController.text = amount.cryptoAmount.isZero ? "" : amount.cryptoAmount.toString();
          fiatAmountController.text = amount.fiatAmount.isZero ? "" : amount.fiatAmount.toString();
        }
      }
    },
    bloc: widget.bloc,
    builder: (context, state) {
      if (state is! SwapStateWithInputs) {
        return const SizedBox.shrink();
      }

      final amount = widget.isReceiverCard ? state.payoutAmount : state.depositAmount;
      final hasSwapAll = state is SwapInputState && state.hasSwapAll && !widget.bloc.spendingBalance.isZero;
      final isDepositSwapAll = !widget.isReceiverCard && state.isSwapAll;
      final swapAllLabel = Text(
        S.of(context).all,
        softWrap: false,
        style: const TextStyle(fontSize: 28),
      );
      final Currency inputCurrency = _fiatInputMode ? widget.bloc.fiat : amount.currency;
      final isHighlighted = widget.isReceiverCard == state.isFixedRate;

      return Column(
        spacing: 12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing:8,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              AnimatedOpacity(
                duration: fixedRateAnimDuration,
                curve: Curves.easeOutCubic,
                opacity: (state.isFixedRate && widget.isReceiverCard) ? 1 : 0,
                child: GestureDetector(
                  onTap: (state.isFixedRate && widget.isReceiverCard) ? showFixedRateExplainer : null,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99999),
                      border: Border.all(color:Theme.of(context).colorScheme.primary)
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8,vertical: 4),
                      child: Text(S.of(context).fixed_rate,style: TextStyle(color: Theme.of(context).colorScheme.primary,fontSize: 10,fontWeight: .w500),),
                    ),
                  ),
                ),
              )
            ],
          ),
          Stack(
            children: [
              Container(
                decoration: ShapeDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(24)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    spacing: 12,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: amountFocusNode.requestFocus,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          spacing: 4,
                          children: [
                            Expanded(
                              child: Row(
                                spacing: 4,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: IntrinsicWidth(
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          TestId.container(
                                              widget.isReceiverCard
                                                  ? "swap_page_receive_amount_field_key"
                                                  : "swap_page_deposit_amount_field_key",
                                              child: TextFormField(
                                            key: ValueKey(widget.isReceiverCard
                                                    ? "swap_page_receive_amount_field_key"
                                                    : "swap_page_deposit_amount_field_key"),
                                                keyboardType: const TextInputType.numberWithOptions(
                                              signed: false,
                                              decimal: true,
                                            ),
                                            controller: _fiatInputMode
                                                ? fiatAmountController
                                                : amountController,
                                            onChanged: (value) {
                                              final newAmount = value.isEmpty
                                                  ? Money.zero(inputCurrency)
                                                  : Money.tryParse(value, inputCurrency);
                                              if(newAmount != null) {
                                                widget.bloc.add(
                                                  widget.isReceiverCard
                                                      ? PayoutAmountChanged(newAmount)
                                                      : DepositAmountChanged(newAmount),
                                                );
                                              }
                                            },
                                            inputFormatters: [
                                              DecimalInputFormatter(
                                                  maxDecimals: inputCurrency.decimals),
                                            ],
                                            focusNode: amountFocusNode,
                                            style: const TextStyle(
                                              fontSize: 28,
                                            ),
                                            decoration: const InputDecoration(
                                              contentPadding: EdgeInsets.zero,
                                              isDense: true,
                                              hintText: "0",
                                              fillColor: Colors.transparent,
                                              hoverColor: Colors.transparent,
                                              focusedBorder: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                            ),
                                          )),
                                          if (isDepositSwapAll)
                                        Visibility(
                                          visible: false,
                                          maintainSize: true,
                                          maintainAnimation: true,
                                          maintainState: true,
                                          child: swapAllLabel,
                                        ),Positioned.fill(
                                            child: IgnorePointer(
                                              child: AnimatedOpacity(
                                                duration: const Duration(milliseconds: 150),
                                                opacity: isDepositSwapAll && ! amountFocusNode.hasFocus

                                                    ? 1
                                                : 0,
                                                child: ExcludeSemantics(
                                                  child: ColoredBox(
                                                    color: Theme.of(context).colorScheme.surfaceContainer,
                                                    child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                      alignment: Alignment.centerLeft,
                                                      child: swapAllLabel,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (_fiatInputMode)
                                    Center(
                                      child: Text(
                                        widget.bloc.fiat.title,
                                        style: TextStyle(
                                          fontSize: 16,
                                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            TestId.merge(
                              widget.isReceiverCard
                                  ? "swap_amount_box_receive_currency_button_key"
                                  : "swap_amount_box_deposit_currency_button_key",
                              child: GestureDetector(
                              key: ValueKey(widget.isReceiverCard
                                      ? "swap_amount_box_receive_currency_button_key"
                                      : "swap_amount_box_deposit_currency_button_key"),onTap: _presentCurrencyPicker,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.surface,
                                  borderRadius: BorderRadius.circular(999999),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 4, bottom: 4, left: 4, right: 4),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      CakeImageWidget(
                                        imageUrl: amount.currency.iconPath ?? "",
                                        width: 28,
                                        height: 28,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(amount.currency.symbol, textAlign: TextAlign.center),
                                      if (amount.currency.chainIconPath != null) ...[
                                        const SizedBox(width: 4),
                                        CakeImageWidget(
                                          imageUrl: amount.currency.chainIconPath,
                                          width: 12,
                                          height: 12,
                                          colorFilter: ColorFilter.mode(
                                            Theme.of(context).colorScheme.onSurfaceVariant,
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                      ] else
                                        const SizedBox(width: 10),
                                      Container(
                                        width: 16,
                                        height: 16,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(9999999999),
                                          color: Theme.of(context).colorScheme.surfaceContainerHigh,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: RotatedBox(
                                            quarterTurns: 2,
                                            child: CakeImageWidget(
                                              imageUrl: "assets/new-ui/dropdown_arrow.svg",
                                              width: 4,
                                              height: 4,
                                              colorFilter: ColorFilter.mode(
                                                Theme.of(context).colorScheme.primary,
                                                BlendMode.srcIn,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                  ),
                                ),
                              ),
                            )),
                          ],
                        ),
                      ),
                      Observer(builder: (_) => FiatAmountBar(
                        foregroundElementColor: Theme.of(context).colorScheme.surfaceContainerHigh,
                        textColor: Theme.of(context).colorScheme.onSurfaceVariant,
                        fiatInputMode: _fiatInputMode,
                        onSwitchButtonPressed: () => setState(() => _fiatInputMode = !_fiatInputMode),
                        allAmount: widget.isReceiverCard || state.isExternalSend
                            ? null
                            : widget.bloc.spendingBalance,
                        allAmountColor: hasSwapAll ? Theme
                            .of(context)
                            .colorScheme
                            .surfaceContainerHigh : Colors.transparent,
                        allAmountTextColor: hasSwapAll ? Theme
                            .of(context)
                            .colorScheme
                            .primary : Theme
                            .of(context)
                            .colorScheme
                            .onSurfaceVariant,
                        onAllButtonPressed: (){
                          if(hasSwapAll) {
                            widget.bloc.add(const SwapAllEnabled());
                          }
                        },
                        cryptoAmount: amount.cryptoAmount,
                        fiatAmount: amount.fiatAmount,
                      )),
                      Row(
                        spacing: 8,
                        children: [
                          Flexible(
                            child: GestureDetector(
                              onTap: _presentWalletPicker,
                              child: Container(
                                height: 36,
                                decoration: BoxDecoration(
                                  color: (state.payoutAddress == null && widget.isReceiverCard)
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context).colorScheme.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(9999),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        spacing: 8,
                                        mainAxisSize: MainAxisSize.max,
                                        children: [
                                          Text(
                                            widget.isReceiverCard
                                                ? (state.payoutAddress == null
                                                    ? S.of(context).select_receiver
                                                    : S.of(context).to)
                                                : S.of(context).from,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: (state.payoutAddress == null && widget.isReceiverCard)
                                                  ? Theme.of(context).colorScheme.onPrimary
                                                  : Theme.of(context).colorScheme.onSurface,
                                            ),
                                          ),
                                          Text(
                                            widget.isReceiverCard
                                                ? state.payoutAddress?.displayName ?? ""
                                                : state.source.displayName,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                      RotatedBox(
                                        quarterTurns: 2,
                                        child: CakeImageWidget(
                                          imageUrl: "assets/new-ui/dropdown_arrow.svg",
                                          colorFilter: ColorFilter.mode(
                                            (state.payoutAddress == null && widget.isReceiverCard)
                                                ? Theme.of(context).colorScheme.onPrimary
                                                : Theme.of(context).colorScheme.onSurface,
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (!widget.isReceiverCard &&
                              state.source is ExternalSwapSource &&
                              (state.source as ExternalSwapSource).refundAddress.isEmpty)
                            ModernButton.svg(
                              svgPath: "assets/new-ui/refund_address.svg",
                              onPressed: askForRefundAddress,
                              size: 36,
                              iconSize: 18,
                              semanticLabel: S.of(context).refund_address,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,),
                          if (widget.isReceiverCard && state.payoutAddress == null) ...[
                            ModernButton.svg(
                              svgPath: "assets/new-ui/paste.svg",
                              onPressed: () async {
                                final text = (await Clipboard.getData("text/plain"))?.text;
                                if (text != null) {
                                  widget.bloc.add(PayoutAddressChanged(ExternalSwapAddress(text)));
                                }
                              },

                              size: 36,
                              iconSize: 20,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                              semanticLabel: S.of(context).paste,),
                            ModernButton.svg(
                              svgPath: "assets/new-ui/scan.svg",
                              onPressed: () => _presentQRScanner(context),
                              size: 36,
                              iconSize: 20,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,semanticLabel: S.of(context).scan,
                            ),
                          ],
                        ],
                      ),

                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: isHighlighted ? 1.0 : 0.0,
                    duration:fixedRateAnimDuration,
                    curve: Curves.easeOutCubic,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: RoundedSuperellipseBorder(side: BorderSide(   color: Theme.of(context).colorScheme.primary,), borderRadius: BorderRadius.circular(24)),

                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );

  void _presentCurrencyPicker() {
    if (widget.bloc.state case final SwapStateWithInputs s) {
      final walletNetwork =
          cryptoCurrencyOrTokenToWalletType(widget.bloc.wallet.currency) ?? widget.bloc.wallet.type;
      if (!widget.isReceiverCard) {
        final otherAssets = CurrencyPickerArgs(
          items: widget.bloc.currencyStore.depositCurrencies,
          selected: s.depositAmount.currency,
          currentNetwork: walletNetwork,
          recentsSource: RecentsSource.trades,
          onSelected: (currency) =>
              widget.bloc.add(DepositCurrencyChanged(currency, selectSource: true)),
          symbolResolver: (curr) => curr.symbol,
        );
        CurrencyPickerSheet.show(
          context: context,
          args: s.isExternalSend
              ? otherAssets
              : walletAssetsPickerArgs(widget.bloc, s.depositAmount.currency, otherAssets: otherAssets),
        );
        return;
      }

      final currencies = widget.bloc.currencyStore.receiveCurrencies
          .where(
            (c) => widget.network == null || cryptoCurrencyOrTokenToWalletType(c) == widget.network,
          )
          .toList();
      if (currencies.length <= 1) {
        return;
      }
      CurrencyPickerSheet.show(
        context: context,
        args: CurrencyPickerArgs(
          items: currencies,
          selected: s.payoutAmount.currency,
          currentNetwork: walletNetwork,
          recentsSource: RecentsSource.trades,
          onSelected: (currency) => widget.bloc.add(PayoutCurrencyChanged(currency)),
          symbolResolver: (curr) => curr.symbol,
        ),
      );
    }
  }

  Future<void> _presentQRScanner(BuildContext context) async {
    final isCameraPermissionGranted = await PermissionHandler.checkPermission(
      Permission.camera,
      context,
    );
    if (!isCameraPermissionGranted) {
      return;
    }
    final code = await presentQRScanner(context);
    if (code == null) {
      return;
    }
    if (code.isEmpty) {
      return;
    }

    try {
      final uri = Uri.parse(code);
      widget.bloc.add(
        PayoutAddressChanged(ExternalSwapAddress(PaymentRequest.fromUri(uri).address)),
      );
    } catch (_) {}
  }

  void _presentWalletPicker() {
    showMaterialModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
        child: SwapAddressSelectionModal(
          isSelectingReceiver: widget.isReceiverCard,
          bloc: widget.bloc,
        ),
      ),
    );
  }

  Future<void> askForRefundAddress() async {
    if (widget.bloc.state case final SwapStateWithInputs s) {
      final refundAddress = await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => RefundAddressModal(
          selectedCurrency: s.depositAmount.currency,
          isFromWalletSelection: true,
        ),
      );
      if (refundAddress != null && refundAddress is String) {
        widget.bloc.add(SourceChanged(ExternalSwapSource(refundAddress)));
      } else {
        widget.bloc.add(const SourceChanged(ExternalSwapSource("")));
      }
    }
  }


  void showFixedRateExplainer() =>
      showCupertinoModalBottomSheet(
          context: context, useRootNavigator: true, builder: (context) => Material(color:Colors.transparent,child: const FixedRateExplainer()));
}
