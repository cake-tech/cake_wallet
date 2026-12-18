import "dart:async";

import "package:cake_wallet/core/address_resolver/parsed_address.dart";
import "package:cake_wallet/core/address_validator.dart";
import "package:cake_wallet/core/anypay/anypay_models.dart";
import "package:cake_wallet/core/anypay/anypay_parser.dart";
import "package:cake_wallet/core/anypay/anypay_service.dart";
import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/core/execution_state.dart";
import "package:cake_wallet/core/open_crypto_pay/open_cryptopay_service.dart";
import "package:cake_wallet/entities/contact_record.dart";
import "package:cake_wallet/entities/priority_for_wallet_type.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/main.dart";
import "package:cake_wallet/monero/monero.dart";
import "package:cake_wallet/new-ui/modal_navigator.dart";
import "package:cake_wallet/new-ui/pages/coin_control_page.dart";
import "package:cake_wallet/new-ui/pages/explainers/explainer_page.dart";
import "package:cake_wallet/new-ui/pages/explainers/lightning_deposit_explainer.dart";
import "package:cake_wallet/new-ui/pages/explainers/lightning_withdraw_explainer.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_bloc.dart";
import "package:cake_wallet/new-ui/widgets/animated_dropdown.dart";
import "package:cake_wallet/new-ui/widgets/anypay/anypay_flow.dart";
import "package:cake_wallet/new-ui/widgets/anypay/recipient_network_row.dart";
import "package:cake_wallet/new-ui/widgets/anypay/select_recipient_network_sheet.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/fiat_currency_picker_sheet.dart";
import "package:cake_wallet/new-ui/widgets/hardware_wallet/connect_hardware_wallet.dart";
import "package:cake_wallet/new-ui/widgets/keyboard_hide_overlay.dart";
import "package:cake_wallet/new-ui/widgets/modern_button.dart";
import "package:cake_wallet/new-ui/widgets/new_future_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/picker.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/directional_switcher.dart";
import "package:cake_wallet/new-ui/widgets/send_page/fiat_amount_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/l2_action_wallet_selector.dart";
import "package:cake_wallet/new-ui/widgets/send_page/recipient_dot_row.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_address_input.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_amount_input.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_confirm_sheet.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_memo_input.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_syncing_indicator.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/routes.dart" show Routes;
import "package:cake_wallet/src/widgets/alert_with_one_action.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cake_wallet/src/widgets/standard_checkbox.dart";
import "package:cake_wallet/src/widgets/standard_switch.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/utils/payment_request.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:cake_wallet/view_model/contact_list/contact_list_view_model.dart";
import "package:cake_wallet/view_model/link_view_model.dart";
import "package:cake_wallet/view_model/send/output.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cake_wallet/view_model/send/send_view_model_state.dart";
import "package:cake_wallet/view_model/wallet_switcher_view_model.dart";
import "package:cw_core/amount/amount_sanitizer.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/lnurl.dart";
import "package:cw_core/payjoin_session.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/tron_token.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:mobx/mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class SendPageHelpContent {
  const SendPageHelpContent({
    required this.title,
    required this.imagePath,
    required this.description,
    this.disclaimer,
  });

  final String imagePath;
  final String title;
  final String description;
  final String? disclaimer;
}

class SendPageModes {
  const SendPageModes({
    required this.title,
    required this.showAddressField,
    this.description,
    this.confirmSheetIconPath,
    this.helpContent,
    this.explainer,
    this.popOnConfirmation = true,
  });

  final bool showAddressField;
  final String title;
  final String? description;
  final String? confirmSheetIconPath;
  final SendPageHelpContent? helpContent;
  final ExplainerPage? explainer;
  final bool popOnConfirmation;

  static final SendPageModes normal = SendPageModes(title: S.current.send, showAddressField: true);

  static final SendPageModes lightningDeposit = SendPageModes(
    title: S.current.bitcoin_lightning_deposit,
    description: S.current.to_lightning,
    showAddressField: false,
    confirmSheetIconPath: "assets/new-ui/lightning_deposit_help.svg",
    explainer: const LightningDepositExplainer(),
    popOnConfirmation: false,
  );

  static final SendPageModes lightningWithdrawal = SendPageModes(
    title: S.current.bitcoin_lightning_withdraw,
    description: S.current.to_on_chain,
    showAddressField: false,
    confirmSheetIconPath: "assets/new-ui/lightning_withdraw_help.svg",
    explainer: const LightningWithdrawExplainer(),
    popOnConfirmation: false,
  );

  static final SendPageModes mwebDeposit = SendPageModes(
    title: "${S.current.mask} Litecoin",
    showAddressField: false,
    confirmSheetIconPath: "assets/new-ui/mask.svg",
    helpContent: SendPageHelpContent(
      title: S.current.about_litecoin_privacy,
      imagePath: "assets/new-ui/mweb_help.svg",
      description: "${S.current.mweb_help_desc_1}\n\n${S.current.mweb_help_desc_2}",
      disclaimer: S.current.mweb_help_disclaimer,
    ),
    popOnConfirmation: false,
  );

  static final SendPageModes mwebWithdrawal = SendPageModes(
    title: "${S.current.unmask} Litecoin",
    showAddressField: false,
    confirmSheetIconPath: "assets/new-ui/unmask.svg",
    helpContent: SendPageHelpContent(
      title: S.current.about_litecoin_privacy,
      imagePath: "assets/new-ui/mweb_help.svg",
      description: "${S.current.mweb_help_desc_1}\n\n${S.current.mweb_help_desc_2}",
      disclaimer: S.current.mweb_help_disclaimer,
    ),
    popOnConfirmation: false,
  );

  static final all = [normal, lightningDeposit, lightningWithdrawal, mwebDeposit, mwebWithdrawal];
}

class SendPageParams {
  SendPageParams({
    this.initialPaymentRequest,
    this.initialRawInput,
    SendPageModes? mode,
    this.unspentCoinType = UnspentCoinType.any,
    this.initialCurrency,
  }) : mode = mode ?? SendPageModes.normal;

  final PaymentRequest? initialPaymentRequest;
  final String? initialRawInput;
  final SendPageModes mode;
  final CryptoCurrency? initialCurrency;
  final UnspentCoinType unspentCoinType;
}

class NewSendPage extends StatefulWidget {
  NewSendPage({
    required this.sendViewModel,
    required this.energyRentalBloc,
    required this.anyPayService,
    required this.linkViewModel,
    required this.walletSwitcherViewModel,
    required this.contactListViewModel,
    required this.authService,
    required this.settingsStore,
    required SendPageParams params,
    super.key,
  })  : initialPaymentRequest = params.initialPaymentRequest,
        initialRawInput = params.initialRawInput,
        mode = params.mode {
    if (params.initialCurrency != null) {
      sendViewModel.selectedCryptoCurrency = params.initialCurrency!;
    }
  }

  final SendViewModel sendViewModel;
  final EnergyRentalBloc energyRentalBloc;
  final AnyPayService anyPayService;
  final LinkViewModel linkViewModel;
  final WalletSwitcherViewModel walletSwitcherViewModel;
  final ContactListViewModel contactListViewModel;
  final AuthService authService;
  final SettingsStore settingsStore;
  final PaymentRequest? initialPaymentRequest;
  final String? initialRawInput;
  final SendPageModes mode;

  @override
  State<NewSendPage> createState() => _NewSendPageState();
}

class _NewSendPageState extends State<NewSendPage> {
  int _selectedOutput = 0;

  final _amountControllers = <TextEditingController>[];
  final _addressControllers = <TextEditingController>[];
  final _memoControllers = <TextEditingController>[];
  final _formKey = GlobalKey<FormState>();
  final _addressFocusNode = FocusNode();
  final _disposers = <ReactionDisposer>[];
  StreamSubscription<Uri>? _deepLinkSubscription;
  late final StreamSubscription<EnergyRentalState> _energyRentalSubscription;
  late final StreamSubscription<EnergyRentalPresentationEvent> _energyRentalEventSubscription;
  late final AnyPayFlow _anyPayFlow;
  ContactRecord? newContactAddress;

  bool _justHandledPasteButton = false;

  @override
  void initState() {
    super.initState();
    _anyPayFlow = AnyPayFlow(
      anyPayService: widget.anyPayService,
      sendViewModel: widget.sendViewModel,
      authService: widget.authService,
      walletSwitcherViewModel: widget.walletSwitcherViewModel,
    );
    _addInputControllers();

    EnergyRentalState previousRentalState = widget.energyRentalBloc.state;
    _energyRentalSubscription = widget.energyRentalBloc.stream.listen((state) {
      final hasEnergyArrived =
          previousRentalState is EnergyRentalWaiting && state is EnergyRentalReady;
      previousRentalState = state;

      if (hasEnergyArrived || state is EnergyRentalEnded) {
        unawaited(_rebuildTransaction());
      }
    });
    _energyRentalEventSubscription =
        widget.energyRentalBloc.presentation.listen(_showEnergyRentalError);

    _disposers.add(
      reaction((_) => widget.sendViewModel.outputs[_selectedOutput].sendAll, (all) {
        if (all) {
          widget.sendViewModel.outputs[_selectedOutput].isFiatEntry = false;
          _amountControllers[_selectedOutput].text = S.current.all;
        }
      }),
    );

    _disposers.add(
      reaction((_) => widget.sendViewModel.outputs[_selectedOutput].address, (address) {
        if (_addressControllers[_selectedOutput].text != address) {
          _addressControllers[_selectedOutput].text = address;
        }
      }),
    );

    _disposers.add(
      reaction((_) => widget.sendViewModel.outputs[_selectedOutput].memo, (memo) {
        if (memo != _memoControllers[_selectedOutput].text) {
          _memoControllers[_selectedOutput].text = memo;
        }
      }),
    );

    _disposers.add(
      reaction(
        (_) => widget.sendViewModel.lnurlRecipient(widget.sendViewModel.outputs.first),
        (lnurl) {
          widget.sendViewModel.outputs.first.memo = "";
          _memoControllers.first.text = "";
          widget.sendViewModel.loadLnurlCommentLimit(lnurl);
        },
      ),
    );

    if (widget.initialRawInput != null || widget.initialPaymentRequest != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) {
          return;
        }
        await _runAnyPayFlow(
          rawInput: widget.initialRawInput,
          paymentRequest: widget.initialPaymentRequest,
        );
      });
    }

    if (widget.mode.explainer != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.mode.explainer!.showIfNeeded(context, widget.settingsStore),
      );
    }

    if (widget.mode == SendPageModes.normal) {
      _deepLinkSubscription = widget.linkViewModel.incomingPaymentLinks.listen((link) async {
        if (!mounted) {
          return;
        }

        final state = widget.sendViewModel.state;
        if (_anyPayFlow.isSwitchingWallet ||
            state is IsExecutingState ||
            state is TransactionCommitting) {
          printV("dropping incoming payment link while the send flow is busy");
          return;
        }

        final route = ModalRoute.of(context);
        if (route != null && !route.isCurrent) {
          Navigator.of(context).popUntil((r) => r == route);
        }

        await _runAnyPayFlow(rawInput: link.toString());
      });
    }

    _addressFocusNode.addListener(() async {
      if (!_addressFocusNode.hasFocus && _addressControllers[_selectedOutput].text.isNotEmpty) {
        final output = widget.sendViewModel.outputs[_selectedOutput];
        await _resolveAddressForOutput(output);
      }
    });
  }

  @override
  void dispose() {
    _deepLinkSubscription?.cancel();
    unawaited(_energyRentalSubscription.cancel());
    unawaited(_energyRentalEventSubscription.cancel());
    unawaited(widget.energyRentalBloc.close());
    for (final disposer in _disposers) {
      disposer();
    }
    for (final controller in _amountControllers) {
      controller.dispose();
    }
    for (final controller in _addressControllers) {
      controller.dispose();
    }
    for (final controller in _memoControllers) {
      controller.dispose();
    }
    _addressFocusNode.dispose();
    super.dispose();
  }

  Future<void> _resolveAddressForOutput(Output output) async {
    final result = await widget.sendViewModel.resolveAddressForOutput(output);
    if (result == null || !mounted) {
      return;
    }

    final confirmed = await showParsedAddressConfirmationAlert(context, result);

    if (confirmed) {
      output.applyAddressLookupResult(result);
    } else {
      output.resetParsedAddress();
      return;
    }

    final outputIndex = widget.sendViewModel.outputs.indexOf(output);
    if (outputIndex >= 0 &&
        outputIndex < _addressControllers.length &&
        output.extractedAddress.isNotEmpty &&
        _addressControllers[outputIndex].text != output.extractedAddress) {
      _addressControllers[outputIndex].text = output.extractedAddress;
    }
  }

  @override
  Widget build(BuildContext context) => Observer(
        builder: (_) {
          final output = widget.sendViewModel.outputs[_selectedOutput];
          final invoiceMemo = widget.sendViewModel.lightningInvoiceMemo(output);
          final recipientChain = widget.sendViewModel.isEVMWallet
              ? evm!.getChainInfoByChainId(_currentEvmChainIdOrMainnet())
              : null;
          return SafeArea(
            bottom: false,
            child: KeyboardHideOverlay(
              unfocusOnTap: true,
              child: Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: SafeArea(
                  child: Column(
                    spacing: 12,
                    mainAxisSize: MainAxisSize.max,
                    children: [
                      ModalTopBar(
                        testId: "send_page_top_bar",
                        title: widget.mode.title,
                        subtitle: widget.mode.description,
                        leadingIcon: const Icon(Icons.close),
                        leadingSemanticLabel: S.of(context).close,
                        onLeadingPressed: Navigator.of(context, rootNavigator: true).pop,
                        trailingWidget: Observer(
                          builder: (_) => Row(
                            spacing: 8,
                            children: [
                              if (widget.sendViewModel.outputs.length > 1)
                                ModernButton(
                                  size: 36,
                                  icon: CakeImageWidget(
                                    imageUrl: "assets/new-ui/remove_recipient.svg",
                                    colorFilter: ColorFilter.mode(
                                      Theme.of(context).colorScheme.primary,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                  semanticLabel: S.of(context).remove,
                                  onPressed: () {
                                    final outputIndex = _selectedOutput;
                                    if (_selectedOutput != 0) {
                                      _setOutput(_selectedOutput - 1);
                                    } else {
                                      _setOutput(1);
                                    }
                                    _removeInputControllers(outputIndex);
                                    widget.sendViewModel.removeOutput(output);
                                    if (outputIndex == 0) {
                                      _setOutput(0);
                                    }
                                  },
                                ),
                              if (widget.mode == SendPageModes.normal &&
                                  widget.sendViewModel.hasMultiRecipient)
                                ModernButton(
                                  size: 36,
                                  icon: const Icon(Icons.add),
                                  semanticLabel: S.of(context).add_receiver,
                                  onPressed: () {
                                    _addInputControllers();
                                    widget.sendViewModel.addOutput();
                                    _setOutput(widget.sendViewModel.outputs.length - 1);
                                  },
                                ),
                              if (widget.mode.explainer != null || widget.mode.helpContent != null)
                                ModernButton(
                                  size: 36,
                                  icon: CakeImageWidget(
                                    imageUrl: "assets/new-ui/help.svg",
                                    colorFilter: ColorFilter.mode(
                                      Theme.of(context).colorScheme.primary,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                                  semanticLabel: S.of(context).help,
                                  onPressed: () => widget.mode.explainer != null
                                      ? widget.mode.explainer!.show(context)
                                      : Navigator.of(context).push(
                                          CupertinoPageRoute(
                                            builder: (context) => Material(
                                              child: SendHelpPage(content: widget.mode.helpContent!),
                                            ),
                                          ),
                                        ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              Form(
                                key: _formKey,
                                child: DirectionalAnimatedSwitcher(
                                  duration: const Duration(milliseconds: 300),
                                  child: Column(
                                    key: ValueKey(_selectedOutput),
                                    spacing: 24,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (widget.mode.showAddressField)
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          spacing: 12,
                                          children: [
                                            // NewSendAddressInput merges this label onto its
                                            // own text-field node, so announcing the caption
                                            // as well would read it twice.
                                            ExcludeSemantics(
                                              child: Text(S.of(context).address_or_alias),
                                            ),
                                            NewSendAddressInput(
                                              key: ValueKey("send_page_address_input_key"),
                                              displayName: output.displayName,
                                              validator: output.isParsedAddress
                                                  ? widget.sendViewModel.textValidator
                                                  : widget.sendViewModel.addressValidator,
                                              addressController:
                                                  _addressControllers[_selectedOutput],
                                              focusNode: _addressFocusNode,
                                              onURIScanned: (uri) async {
                                                output.resetParsedAddress();
                                                await _resolveAddressForOutput(output);

                                                await _runAnyPayFlow(rawInput: uri.toString());
                                              },
                                              onEditingComplete: _addressFocusNode.unfocus,
                                              onPushAddressBookButton: (_) {
                                                output.resetParsedAddress();
                                              },
                                              onSelectedContact: (contact) {
                                                output.loadContact(contact);
                                              },
                                              onPushPasteButton: (context) async {
                                                if (_justHandledPasteButton) {
                                                  return;
                                                }
                                                _justHandledPasteButton = true;
                                                try {
                                                  output.resetParsedAddress();
                                                  await _resolveAddressForOutput(output);

                                                  final address = output.isParsedAddress
                                                      ? output.extractedAddress
                                                      : output.address;

                                                  await _runAnyPayPaste(address);
                                                } finally {
                                                  _justHandledPasteButton = false;
                                                }

                                                _handleLightningInvoicePaste();
                                              },
                                              selectedCurrency:
                                                  widget.sendViewModel.selectedCryptoCurrency,
                                            ),
                                            if (widget.sendViewModel.isEVMWallet &&
                                                _hasEvmRecipient(output) &&
                                                recipientChain != null)
                                              RecipientNetworkSelector(
                                                networkName: recipientChain.name,
                                                networkIconPath: symbolIconPathForWalletType(
                                                      widget.sendViewModel.wallet.type,
                                                    ) ??
                                                    "",
                                                onTap: () => _presentRecipientNetworkPicker(
                                                  recipientChain,
                                                ),
                                              ),
                                          ],
                                        ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        spacing: 12,
                                        children: [
                                          // This caption is the amount field's accessible name
                                          // and must stay in the semantics tree:
                                          // NewSendAmountInput deliberately carries no label of
                                          // its own, because labelling the field made Android
                                          // announce the amount twice. Covered by
                                          // test/new-ui/widgets/send_page/send_amount_input_test.dart.
                                          Text(S.of(context).amount),
                                          NewSendAmountInput(
                                            key: ValueKey("send_page_amount_input_key"),
                                            validator: output.sendAll
                                                ? widget.sendViewModel.allAmountValidator
                                                : widget.sendViewModel.amountValidator(output),
                                            amountController: _amountControllers[_selectedOutput],
                                            currency: output.isFiatEntry
                                                ? widget.sendViewModel.fiatCurrency.title
                                                : widget.sendViewModel.selectedCryptoCurrencySymbol,
                                            currencyIconPath: output.isFiatEntry
                                                ? ""
                                                : widget.sendViewModel.selectedCryptoCurrency
                                                        .iconPath ??
                                                    "",
                                            hasPicker: output.isFiatEntry ||
                                                widget.sendViewModel.hasMultipleTokens,
                                            onPickerClicked: () => _presentCurrencyPicker(context),
                                            maxDecimals: output.isFiatEntry
                                                ? widget.sendViewModel.fiatCurrency.decimals
                                                : widget.sendViewModel.useBaseUnits
                                                    ? 0
                                                    : widget.sendViewModel.selectedCryptoCurrency
                                                        .decimals,
                                          ),
                                          FiatAmountBar(
                                            fiatInputMode: output.isFiatEntry,
                                            onSwitchButtonPressed: _onFiatSwitchPressed,
                                            fiatAmount: output.fiatAmountMoney,
                                            cryptoAmount: output.cryptoAmountMoney,
                                            allAmount: widget.sendViewModel.availableBalance,
                                            onAllButtonPressed: () async {
                                              output.setSendAll(
                                                await widget.sendViewModel.sendingBalance,
                                              );
                                              await output.calculateEstimatedFee();
                                            },
                                          ),
                                        ],
                                      ),
                                      if (widget.sendViewModel.isMwebAvailable &&
                                          widget.mode == SendPageModes.normal)
                                        StandardCheckbox(
                                          caption: S.of(context).litecoin_mweb_allow_coins,
                                          captionColor: Theme.of(context).colorScheme.onSurface,
                                          borderColor: Theme.of(context).colorScheme.primary,
                                          iconColor: Theme.of(context).colorScheme.primary,
                                          value: [UnspentCoinType.any, UnspentCoinType.mweb]
                                              .contains(widget.sendViewModel.coinTypeToSpendFrom),
                                          onChanged: (value) =>
                                              widget.sendViewModel.setAllowMwebCoins(value),
                                        ),
                                      if (widget.sendViewModel.hasMemoFor(output))
                                        Observer(
                                          builder: (_) => NewSendMemoInput(
                                            memoController: _memoControllers[_selectedOutput],
                                            maxMemoLength:
                                                widget.sendViewModel.maxMemoLengthFor(output),
                                            memoLength: output.memo.length,
                                          ),
                                        ),
                                      if (invoiceMemo.isNotEmpty)
                                        NewSendInvoiceMemo(memo: invoiceMemo),
                                      if (widget.sendViewModel.hasPayjoinOption)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          child: Row(
                                            spacing: 12,
                                            children: [
                                              CakeImageWidget(
                                                imageUrl: "assets/new-ui/payjoin.svg",
                                                width: 24,
                                                height: 24,
                                                color:
                                                    Theme.of(context).colorScheme.onSurfaceVariant,
                                              ),
                                              Expanded(
                                                child: Text(
                                                  S.of(context).payjoin_use_for_tx,
                                                  style: TextStyle(
                                                    fontSize: 14,
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                                ),
                                              ),
                                              StandardSwitch(
                                                value: widget.sendViewModel.hasActivePayjoin,
                                                backgroundColorActive:
                                                    const Color.fromARGB(255, 247, 83, 148),
                                                onTapped: () =>
                                                    widget.sendViewModel.setPayjoinEnabled(
                                                  !widget.sendViewModel.hasActivePayjoin,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (widget.sendViewModel.reusedPayjoinEndpoint != null)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text(
                                            _reusedPayjoinEndpointMessage(
                                              widget.sendViewModel.reusedPayjoinEndpoint!,
                                            ),
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: Theme.of(context).colorScheme.error,
                                            ),
                                          ),
                                        ),
                                      if (widget.sendViewModel.hasCoinControl ||
                                          widget.sendViewModel.hasFees)
                                        AnimatedDropdown(
                                          dropdownText: S.of(context).advanced_settings,
                                          content: Column(
                                            children: [
                                              if (widget.sendViewModel.hasFees)
                                                ListItemRegularRowWidget(
                                                  keyValue: "",
                                                  testId: "send_page_fee_row_key",
                                                  label: S.of(context).fees,
                                                  subtitle:
                                                      "~${output.estimatedFee} ${widget.sendViewModel.currencySymbol} (${output.estimatedFeeFiatAmount} ${widget.sendViewModel.fiatCurrency})",
                                                  // Without fee priorities the row does nothing,
                                                  // so it must not be announced as interactive or
                                                  // show a tappable arrow.
                                                  showArrow: widget
                                                      .sendViewModel.feesViewModel.hasFeesPriority,
                                                  onTap: widget.sendViewModel.feesViewModel
                                                          .hasFeesPriority
                                                      ? () =>
                                                          pickTransactionPriority(context, output)
                                                      : null,
                                                ),
                                              if (widget.sendViewModel.hasCoinControl)
                                                ListItemRegularRowWidget(
                                                  keyValue: "",
                                                  testId: "send_page_coin_control_row_key",
                                                  label: S.of(context).coin_control,
                                                  onTap: () {
                                                    showCupertinoModalBottomSheet(
                                                      enableDrag: false,
                                                      useRootNavigator: true,
                                                      isDismissible: false,
                                                      context: context,
                                                      builder: (context) => NewCoinControlPage(
                                                        unspentCoinsListViewModel: widget
                                                            .sendViewModel
                                                            .unspentCoinsListViewModel,
                                                        canEdit: true,
                                                      ),
                                                    );
                                                  },
                                                ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              Observer(
                                builder: (_) => Column(
                                  spacing: 12,
                                  children: [
                                    if (!widget.sendViewModel.isReadyForSend)
                                      SendSyncingIndicator(
                                        status: widget.sendViewModel.wallet.syncStatus,
                                      ),
                                    if (widget.sendViewModel.outputs.length > 1)
                                      RecipientDotRow(
                                        numDots: widget.sendViewModel.outputs.length,
                                        onSelected: _setOutput,
                                        selectedDot: _selectedOutput,
                                      ),
                                    Observer(
                                      builder: (_) => NewFuturePrimaryButton(
                                        key: const ValueKey("send_page_send_button_key"),
                                        onPressed: () async {
                                          //Request dummy node to get the focus out of the text fields
                                          FocusScope.of(context).requestFocus(FocusNode());

                                          if (widget.sendViewModel.state is IsExecutingState) {
                                            return;
                                          }

                                          if (widget.mode == SendPageModes.normal) {
                                            await _handleSend();
                                          } else if (widget.mode ==
                                                  SendPageModes.lightningDeposit ||
                                              widget.mode == SendPageModes.mwebDeposit) {
                                            await Navigator.of(context).push(
                                              CupertinoPageRoute(
                                                builder: (context) => Material(
                                                  child: L2ActionWalletSelector(
                                                    showOtherWallets: false,
                                                    action: L2Actions.deposit,
                                                    sendViewModel: widget.sendViewModel,
                                                    contactListViewModel:
                                                        widget.contactListViewModel,
                                                    walletSwitcherViewModel:
                                                        widget.walletSwitcherViewModel,
                                                    onSendInitiated: _handleSend,
                                                  ),
                                                ),
                                              ),
                                            );
                                          } else if (widget.mode ==
                                                  SendPageModes.lightningWithdrawal ||
                                              widget.mode == SendPageModes.mwebWithdrawal) {
                                            await Navigator.of(context).push(
                                              CupertinoPageRoute(
                                                builder: (context) => Material(
                                                  child: L2ActionWalletSelector(
                                                    showOtherWallets: false,
                                                    action: L2Actions.withdraw,
                                                    sendViewModel: widget.sendViewModel,
                                                    contactListViewModel:
                                                        widget.contactListViewModel,
                                                    walletSwitcherViewModel:
                                                        widget.walletSwitcherViewModel,
                                                    onSendInitiated: _handleSend,
                                                  ),
                                                ),
                                              ),
                                            );
                                          }
                                        },
                                        text: S.of(context).continue_text,
                                        color: Theme.of(context).colorScheme.primary,
                                        textColor: Theme.of(context).colorScheme.onPrimary,
                                        disabled: !widget.sendViewModel.isReadyForSend ||
                                            widget.sendViewModel.state is ExecutedSuccessfullyState,
                                      ),
                                    ),
                                    const SizedBox(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );

  void _onFiatSwitchPressed() {
    final output = widget.sendViewModel.outputs[_selectedOutput];
    widget.sendViewModel.outputs[_selectedOutput].isFiatEntry = !output.isFiatEntry;

    final amount = output.isFiatEntry ? output.fiatAmount : output.displayCryptoAmount;
    _amountControllers[_selectedOutput].text = amount.startsWith("<") ? "0" : amount;
  }

  void _setOutput(int index) {
    setState(() {
      _selectedOutput = index;
    });
    // final output = widget.sendViewModel.outputs[index];
    // _amountController.text = _fiatInputMode ? output.fiatAmount : output.cryptoAmount;
    // _addressController.text = output.address;
  }

  void _addInputControllers() {
    _amountControllers.add(TextEditingController());
    _addressControllers.add(TextEditingController());
    _memoControllers.add(TextEditingController());

    _amountControllers[_amountControllers.length - 1].addListener(() {
      if (_selectedOutput > widget.sendViewModel.outputs.length - 1) {
        printV(
          "_selectedOutput > widget.sendViewModel.outputs.length - 1! this should NOT happen!",
        );
        return;
      }

      final amount = _amountControllers[_selectedOutput].text.sanitized();
      final output = widget.sendViewModel.outputs[_selectedOutput];

      if (output.isFiatEntry) {
        if (amount != output.fiatAmount) {
          output.sendAll = false;
          output.setFiatAmount(amount);
        }
      } else {
        final isAll = mounted && amount != S.of(context).all;
        if (output.sendAll && isAll) {
          output.sendAll = false;
        }

        if (S.current.all.contains(amount)) {
          return;
        }

        final cAmount = widget.sendViewModel.amountParsingProxy.getDisplayCryptoAmount(
          output.cryptoAmount,
          widget.sendViewModel.selectedCryptoCurrency,
        );
        if (amount != cAmount) {
          final newAmount = widget.sendViewModel.amountParsingProxy
              .getCanonicalCryptoAmount(amount, widget.sendViewModel.selectedCryptoCurrency);
          output.setCryptoAmount(newAmount);
        }
      }
    });

    _addressControllers[_amountControllers.length - 1].addListener(() {
      if (_selectedOutput > widget.sendViewModel.outputs.length - 1) {
        printV(
          "_selectedOutput > widget.sendViewModel.outputs.length - 1! this should NOT happen!",
        );
        return;
      }

      final address = _addressControllers[_selectedOutput].text;
      final output = widget.sendViewModel.outputs[_selectedOutput];

      if (output.address != address && output.extractedAddress != address) {
        output.resetParsedAddress();
        output.address = address;
      }
    });

    _memoControllers[_amountControllers.length - 1].addListener(() {
      if (_selectedOutput > widget.sendViewModel.outputs.length - 1) {
        printV(
          "_selectedOutput > widget.sendViewModel.outputs.length - 1! this should NOT happen!",
        );
        return;
      }
      final memo = _memoControllers[_selectedOutput].text;
      final output = widget.sendViewModel.outputs[_selectedOutput];

      if (memo != output.memo && memo.length <= widget.sendViewModel.maxMemoLength) {
        output.memo = memo;
      }
    });
  }

  Future<void> _handleSend() async {
    //TODO(malik1004x): refactor this action. code was copied over from old ui. i don't like it.

    for (var i = 0; i < widget.sendViewModel.outputs.length; i++) {
      if (i < _amountControllers.length && !widget.sendViewModel.outputs[i].sendAll) {
        if (widget.sendViewModel.outputs[i].isFiatEntry) {
          widget.sendViewModel.outputs[i].setFiatAmount(_amountControllers[i].text);
        } else {
          final amount = widget.sendViewModel.amountParsingProxy.getCanonicalCryptoAmount(
            _amountControllers[i].text.sanitized(),
            widget.sendViewModel.selectedCryptoCurrency,
          );
          widget.sendViewModel.outputs[i].setCryptoAmount(amount);
        }
      }
    }

    for (final output in widget.sendViewModel.outputs) {
      if (!widget.sendViewModel.hasMemoFor(output)) {
        output.memo = "";
      }
    }

    if (_formKey.currentState != null && !_formKey.currentState!.validate()) {
      if (widget.sendViewModel.outputs.length > 1) {
        showErrorValidationAlert(context);
      }

      return;
    }

    final notValidItems = widget.sendViewModel.outputs
        .where((item) => item.address.isEmpty || (!item.sendAll && item.cryptoAmount.isEmpty))
        .toList();

    if (notValidItems.isNotEmpty) {
      showErrorValidationAlert(context);
      return;
    }

    if (widget.sendViewModel.wallet.isHardwareWallet &&
        !await connectHardwareWallet(
          context,
          widget.sendViewModel.wallet,
          widget.sendViewModel.hardwareWalletViewModel!,
        )) {
      return;
    }

    if (widget.sendViewModel.wallet.type == WalletType.monero) {
      var amount = Money.zero(widget.sendViewModel.wallet.currency);
      for (final item in widget.sendViewModel.outputs) {
        amount += item.cryptoAmountMoney;
      }
      if (monero!.hasUnknownKeyImages(widget.sendViewModel.wallet) && mounted) {
        await Navigator.of(context).pushNamed(
          Routes.syncKeyImagesDevices,
          arguments: monero!.exportOutputsUR(widget.sendViewModel.wallet),
        );
        await Future.delayed(const Duration(seconds: 1)); // wait for monero to refresh the state
      }
      if (monero!.needExportOutputs(widget.sendViewModel.wallet, amount)) {
        return;
      }
    }

    final check = widget.sendViewModel.shouldDisplayTotp();
    widget.authService.authenticateAction(
      navigatorKey.currentContext ?? context,
      conditionToDetermineIfToUse2FA: check,
      onAuthSuccess: (value) async {
        if (value) {
          if (!widget.mode.popOnConfirmation && mounted && Navigator.canPop(context)) {
            Navigator.of(context, rootNavigator: true).pop();
          }
          showModalBottomSheet(
            isScrollControlled: true,
            isDismissible: false,
            enableDrag: false,
            context: navigatorKey.currentContext ?? context,
            backgroundColor: Colors.transparent,
            builder: (context) => SendConfirmSheet(
              title: widget.mode.title,
              iconPath: widget.mode.helpContent?.imagePath ?? widget.mode.confirmSheetIconPath,
              sendViewModel: widget.sendViewModel,
              energyRentalBloc: widget.energyRentalBloc,
            ),
          ).then((value) {
            if (!widget.energyRentalBloc.isClosed) {
              widget.energyRentalBloc.add(
                SendSheetClosed(
                  isTokenSent: widget.sendViewModel.state is TransactionCommitted &&
                      widget.sendViewModel.selectedCryptoCurrency is TronToken,
                ),
              );
            }
            if (widget.sendViewModel.state is TransactionCommitted &&
                widget.mode.popOnConfirmation) {
              if (!mounted) {
                return;
              }
              Navigator.of(context, rootNavigator: true).pop();
            }
            widget.sendViewModel.dismissTransaction();
          });

          await _createTransaction();
        }
      },
    );
  }

  Future<void> _createTransaction() async {
    await widget.sendViewModel.createTransaction();

    final shortage = widget.sendViewModel.tronEnergyShortage;
    final token = widget.sendViewModel.selectedCryptoCurrency;
    if (token is! TronToken || widget.energyRentalBloc.isClosed) {
      return;
    }

    if (shortage == null) {
      if (widget.sendViewModel.pendingTransaction != null) {
        widget.energyRentalBloc.add(const EnergyCovered());
      }
      return;
    }

    final output = widget.sendViewModel.outputs.first;
    widget.energyRentalBloc.add(
      EnergyShortageFound(
        shortage: shortage,
        recipient: output.isParsedAddress ? output.extractedAddress : output.address,
        amount: output.sendAll ? output.cryptoFullBalance : output.cryptoAmount,
        tokenContract: token.contractAddress,
      ),
    );
  }

  Future<void> _rebuildTransaction() async {
    final state = widget.sendViewModel.state;
    if (state is TransactionCommitting || state is TransactionCommitted) {
      return;
    }
    await _createTransaction();
  }

  void _showEnergyRentalError(EnergyRentalPresentationEvent event) {
    showPopUp<void>(
      context: navigatorKey.currentContext ?? context,
      builder: (context) => AlertWithOneAction(
        alertTitle: S.of(context).error,
        alertContent: switch (event) {
          EnergyOrderFailed() => S.of(context).energy_order_failed,
          EnergyPaymentNotConfirmed() => S.of(context).energy_payment_not_confirmed,
        },
        buttonText: S.of(context).ok,
        buttonAction: () => Navigator.of(context).pop(),
      ),
    );
  }

  void _removeInputControllers(int index) {
    _amountControllers.removeAt(index);
    _addressControllers.removeAt(index);
    _memoControllers.removeAt(index);
  }

  void _presentCurrencyPicker(BuildContext context) {
    final output = widget.sendViewModel.outputs[_selectedOutput];

    if (!output.isFiatEntry && !widget.sendViewModel.hasMultipleTokens) {
      return;
    }

    if (output.isFiatEntry) {
      FiatCurrencyPickerSheet.show(
        context: context,
        selected: widget.sendViewModel.fiatCurrency,
        onSelected: (cur) async {
          widget.sendViewModel.setFiatCurrency(cur);
          await output.calculateEstimatedFee();
        },
      );
      return;
    }

    final isFiatDisabled = widget.sendViewModel.isFiatDisabled;
    final balanceByAsset = <CryptoCurrency, CurrencyPickerBalance>{
      for (final r in widget.sendViewModel.balanceViewModel.formattedBalances)
        r.asset: CurrencyPickerBalance(
          amount: "${r.availableBalance} ${r.formattedAssetTitle}",
          fiat: isFiatDisabled ? null : "${r.fiatAvailableBalanceRaw} ${r.fiatCurrency?.symbol}",
          fiatValue: isFiatDisabled ? null : double.tryParse(r.fiatAvailableBalanceRaw),
        ),
    };

    CurrencyPickerSheet.show(
      context: context,
      args: CurrencyPickerArgs(
        items: widget.sendViewModel.currencies,
        selected: widget.sendViewModel.selectedCryptoCurrency,
        filterByNetwork: widget.sendViewModel.walletType,
        balanceByAsset: balanceByAsset,
        useSingleNetworkLayout: true,
        symbolResolver: widget.sendViewModel.amountParsingProxy.getCryptoSymbol,
        onSelected: (currency) {
          widget.sendViewModel.selectedCryptoCurrency = currency;
          output.calculateEstimatedFee();
        },
      ),
    );
  }

  void _handleLightningInvoicePaste() {
    try {
      final lnAmount = getBolt11Amount(_addressControllers[_selectedOutput].text) ??
          Money.zero(CryptoCurrency.btcln);
      if (!lnAmount.isZero) {
        _amountControllers[_selectedOutput].text =
            widget.sendViewModel.amountParsingProxy.asDisplayString(lnAmount);
      }
    } catch (_) {}
  }

  static final RegExp _evmAddressRegExp = RegExp(r"^0x[0-9a-fA-F]{40}$");

  bool _hasEvmRecipient(Output output) {
    final address = output.isParsedAddress ? output.extractedAddress : output.address;
    return _evmAddressRegExp.hasMatch(address.trim());
  }

  Future<void> _presentRecipientNetworkPicker(ChainInfo currentChain) async {
    if (evm == null) {
      return;
    }

    final chains = evm!.getAllChains();
    final networks = chains.map((chain) {
      final walletType =
          evm!.getWalletTypeByChainId(chain.chainId) ?? widget.sendViewModel.wallet.type;
      return RecipientNetworkItem(
        chainId: chain.chainId,
        name: chain.name,
        iconPath: symbolIconPathForWalletType(walletType) ?? "",
      );
    }).toList();

    final selectedChainId = await SelectRecipientNetworkSheet.show(
      context: context,
      networks: networks,
      currentChainId: currentChain.chainId,
    );

    if (selectedChainId == null || selectedChainId == currentChain.chainId) {
      return;
    }

    final target = chains.firstWhere(
      (chain) => chain.chainId == selectedChainId,
      orElse: () => currentChain,
    );
    if (target.chainId == currentChain.chainId) {
      return;
    }

    await _handleManualNetworkSelection(target);
  }

  Future<void> _handleManualNetworkSelection(ChainInfo target) async {
    final output = widget.sendViewModel.outputs[_selectedOutput];
    final address = output.isParsedAddress
        ? output.extractedAddress
        : _addressControllers[_selectedOutput].text.trim();
    final note = _memoControllers[_selectedOutput].text;
    final isTokenSelected = widget.sendViewModel.selectedCryptoCurrency is Erc20Token;
    final amount = isTokenSelected ? "" : _amountControllers[_selectedOutput].text;
    final request =
        AnyPayParser.fromPaymentRequest(PaymentRequest(address, amount, note, "", null));

    final evaluation = await widget.anyPayService.evaluateForEvmChain(request, target.chainId);
    if (!mounted) {
      return;
    }
    await _handleEvaluation(evaluation, fallbackCurrency: target.currency);
  }

  int _currentEvmChainIdOrMainnet() {
    final wallet = widget.sendViewModel.wallet;
    if (isEVMCompatibleChain(wallet.type)) {
      return evm!.getSelectedChainId(wallet) ?? evm!.getChainIdByWalletType(wallet.type);
    }
    return 1;
  }

  Future<bool> _handleIfOpenCryptoPay(String input) async {
    if (!OpenCryptoPayService.isOpenCryptoPayQR(input) ||
        widget.sendViewModel.selectedCryptoCurrency == CryptoCurrency.btcln) {
      return false;
    }

    if (_selectedOutput != 0) {
      setState(() => _selectedOutput = 0);
    }

    final request = await widget.sendViewModel.getOpenCryptoPayRequest(input);
    if (request != null && mounted) {
      _applyPaymentRequest(request);
    }
    return true;
  }

  Future<void> _runAnyPayFlow({String? rawInput, PaymentRequest? paymentRequest}) async {
    assert(rawInput != null || paymentRequest != null);

    final evaluation = rawInput != null
        ? await widget.anyPayService.evaluateRawInput(rawInput)
        : await widget.anyPayService.evaluatePaymentRequest(paymentRequest!);

    if (!mounted) {
      return;
    }

    if (await _handleIfOpenCryptoPay(evaluation.request.rawInput)) {
      return;
    }

    await _handleEvaluation(evaluation);
  }

  Future<void> _runAnyPayPaste(String pasted) async {
    if (await _handleIfOpenCryptoPay(pasted)) {
      return;
    }

    final parsed = PaymentRequest.fromString(pasted);
    final parsedAmount = parsed.amount == "0" ? "" : parsed.amount;
    final merged = parsed.copyWith(
      amount: parsedAmount.isNotEmpty ? parsedAmount : _typedCryptoAmount(),
      note: parsed.note.isNotEmpty ? parsed.note : _memoControllers[_selectedOutput].text,
    );

    await _runAnyPayFlow(paymentRequest: merged);
  }

  String _typedCryptoAmount() {
    final output = widget.sendViewModel.outputs[_selectedOutput];
    if (output.isFiatEntry) {
      return "";
    }

    final typed = _amountControllers[_selectedOutput].text;
    if (output.sendAll) {
      return typed;
    }

    return widget.sendViewModel.amountParsingProxy.getCanonicalCryptoAmount(
      typed.sanitized(),
      widget.sendViewModel.selectedCryptoCurrency,
    );
  }

  Future<void> _handleEvaluation(
    AnyPayEvaluation evaluation, {
    CryptoCurrency? fallbackCurrency,
  }) async {
    final evaluationResult = await _anyPayFlow.handleEvaluation(
      context,
      evaluation,
      fallbackCurrency: fallbackCurrency,
    );
    if (evaluationResult == null || !mounted) {
      return;
    }

    try {
      await _applyIntent(
        evaluationResult.request,
        token: evaluationResult.token,
        fallbackCurrency: evaluationResult.fallbackCurrency,
        amountOverride: evaluationResult.amountOverride,
      );
    } catch (e) {
      printV("Payment flow error: $e");
      _applyPaymentRequest(evaluationResult.request.paymentRequest);
    }

    for (final output in widget.sendViewModel.outputs) {
      if (output.estimatedFee.currency != widget.sendViewModel.currency) {
        await output.calculateEstimatedFee();
      }
    }
  }

  Future<void> _applyIntent(
    AnyPayRequest request, {
    CryptoCurrency? token,
    CryptoCurrency? fallbackCurrency,
    String? amountOverride,
  }) async {
    final currency = token ?? fallbackCurrency;
    if (currency != null) {
      widget.sendViewModel.applyAnyPayCurrency(currency);
    }

    if (token == null && fallbackCurrency != null && request.amount.isEmpty) {
      widget.sendViewModel.outputs[_selectedOutput].setCryptoAmount("");
      _amountControllers[_selectedOutput].clear();
    }

    _applyPaymentRequest(request.paymentRequest, amountOverride: amountOverride);
  }

  String _reusedPayjoinEndpointMessage(PayjoinEndpointUse use) {
    switch (use) {
      case PayjoinEndpointUse.pending:
        return S.of(context).payjoin_endpoint_pending;
      case PayjoinEndpointUse.paid:
        return S.of(context).payjoin_endpoint_paid;
      case PayjoinEndpointUse.cancelled:
        return S.of(context).payjoin_endpoint_cancelled;
    }
  }

  void _applyPaymentRequest(PaymentRequest paymentRequest, {String? amountOverride}) {
    if (widget.sendViewModel.usePayjoin) {
      widget.sendViewModel.setPayjoinUri(paymentRequest.pjUri);
    }
    _addressControllers[_selectedOutput].text = paymentRequest.address;
    final amountToApply = amountOverride ?? paymentRequest.amount;
    if (amountToApply.isNotEmpty) {
      try {
        _amountControllers[_selectedOutput].text =
            widget.sendViewModel.amountParsingProxy.getDisplayCryptoAmount(
          amountToApply,
          widget.sendViewModel.selectedCryptoCurrency,
        );
      } catch (e) {
        printV('applyPaymentRequest: failed to parse amount "$amountToApply": $e');
      }
    }
    // _memoControllers[_selectedOutput].text = paymentRequest.note;

    _applyNote(paymentRequest.note, _selectedOutput);
  }

  void showErrorValidationAlert(BuildContext context) {
    int emptyAddressIndex = -1;
    for (int i = 0; i < widget.sendViewModel.outputs.length; i++) {
      if (widget.sendViewModel.outputs[i].address.isEmpty) {
        emptyAddressIndex = i;
        break;
      }
    }

    showPopUp<void>(
      context: context,
      builder: (context) => AlertWithOneAction(
        alertTitle: S.of(context).error,
        alertContent: emptyAddressIndex == -1
            ? S.of(context).check_receiver_forms
            : S.of(context).enter_recipient_address,
        buttonText: S.of(context).ok,
        buttonAction: () => Navigator.of(context).pop(),
      ),
    );
    if (emptyAddressIndex != -1) {
      _setOutput(emptyAddressIndex);
    }
  }

  bool isRegularElectrumAddress(String address) {
    final supportedTypes = [CryptoCurrency.btc, CryptoCurrency.ltc, CryptoCurrency.bch];
    final excludedPatterns = [
      RegExp(AddressValidator.silentPaymentAddressPatternMainnet),
      RegExp(AddressValidator.silentPaymentAddressPatternTestnet),
      RegExp(AddressValidator.mWebAddressPattern),
      RegExp(AddressValidator.bolt11InvoiceMatcher),
    ];

    final trimmed = address.trim();

    bool isValid = false;
    for (final type in supportedTypes) {
      final addressPattern = AddressValidator.getAddressFromStringPattern(type);
      if (addressPattern != null) {
        final regex = RegExp("^$addressPattern\$");
        if (regex.hasMatch(trimmed)) {
          isValid = true;
          break;
        }
      }
    }

    for (final pattern in excludedPatterns) {
      if (pattern.hasMatch(trimmed)) {
        return false;
      }
    }

    return isValid;
  }

  Future<void> pickTransactionPriority(BuildContext pageContext, Output output) async {
    final items = priorityForWalletType(widget.sendViewModel.walletType);
    final selectedItem = items.indexOf(widget.sendViewModel.feesViewModel.transactionPriority);
    final customItemIndex = widget.sendViewModel.feesViewModel.getCustomPriorityIndex(items);
    final isBitcoinWallet = widget.sendViewModel.walletType == WalletType.bitcoin;
    final maxCustomFeeRate = widget.sendViewModel.feesViewModel.maxCustomFeeRate?.toDouble();

    FocusManager.instance.primaryFocus?.unfocus();

    await showCupertinoModalBottomSheet(
      context: pageContext,
      expand: false,
      builder: (modalContext) {
        int selectedIdx = selectedItem;
        return Observer(
          builder: (context) {
            final customFeeRate = isBitcoinWallet
                ? widget.sendViewModel.feesViewModel.customBitcoinFeeRate.toDouble()
                : null;
            return StatefulBuilder(
              builder: (context, setState) => IntrinsicHeight(
                // height: MediaQuery.of(context).size.height*0.4,
                child: ModalNavigator(
                  parentContext: modalContext,
                  heightMode: ModalHeightModes.natural,
                  rootPage: Material(
                    child: NewPicker(
                      title: S.of(context).set_fees,
                      description: S.of(context).set_fees_desc,
                      sliderPageTitle: S.of(context).custom_fee,
                      sliderInitialValue: customFeeRate,
                      sliderMaxValue: maxCustomFeeRate,
                      sliderValueDescription: "sat/byte",
                      items: items
                          .map(
                            (item) => PickerItem<TransactionPriority>(
                              title: item.title,
                              subtitle: item.description,
                              hint: item.hint,
                              value: item,
                              isSliderItem: items.indexOf(item) == customItemIndex,
                            ),
                          )
                          .toList(),
                      onItemSelected: (priority) async {
                        widget.sendViewModel.feesViewModel.setTransactionPriority(priority);
                        setState(() => selectedIdx = items.indexOf(priority));
                        await output.calculateEstimatedFee();
                      },
                      onSliderChanged: (value) {
                        widget.sendViewModel.feesViewModel.customBitcoinFeeRate = value.round();
                      },
                      selectedIndex: selectedIdx,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // TODO: make a separate variable for memo in payment request model
  void _applyNote(String note, int selectedOutput) {
    if (widget.sendViewModel.hasMemos && note.length <= widget.sendViewModel.maxMemoLength) {
      widget.sendViewModel.outputs[selectedOutput].memo = note;
    } else {
      widget.sendViewModel.outputs[selectedOutput].note = note;
    }
  }
}

class SendHelpPage extends StatelessWidget {
  const SendHelpPage({required this.content, super.key});

  final SendPageHelpContent content;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ModalTopBar(
              testId: "send_help_page_top_bar",
              title: content.title,
              leadingIcon: const Icon(Icons.arrow_back_ios_new),
              leadingSemanticLabel: S.of(context).seed_alert_back,
              onLeadingPressed: Navigator.of(context).pop,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                spacing: 12,
                mainAxisSize: MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CakeImageWidget(imageUrl: content.imagePath),
                  Text(
                    content.description,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  if (content.disclaimer != null) ...[
                    const SizedBox(),
                    const SizedBox(),
                    Text(
                      content.disclaimer!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w400,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: NewPrimaryButton(
                onPressed: Navigator.of(context).pop,
                text: S.of(context).i_understand,
                color: Theme.of(context).colorScheme.primary,
                textColor: Theme.of(context).colorScheme.onPrimary,
              ),
            ),
          ],
        ),
      );
}

Future<bool> showParsedAddressConfirmationAlert(
  BuildContext context,
  ParsedAddress parsedAddress,
) async {
  final confirmed = await showPopUp<bool>(
    context: context,
    builder: (context) => AlertWithOneAction(
      alertTitle: S.of(context).address_detected,
      headerTitleText: parsedAddress.profileName.isEmpty ? null : parsedAddress.profileName,
      headerImageProfileUrl: parsedAddress.profileImageUrl.isEmpty
          ? parsedAddress.addressSource.iconPath
          : parsedAddress.profileImageUrl,
      alertContent: S.of(context).extracted_address_content(
            "${parsedAddress.handle} (${parsedAddress.addressSource.label})",
          ),
      buttonText: S.of(context).ok,
      buttonAction: () => Navigator.of(context).pop(true),
    ),
  );

  return confirmed ?? false;
}
