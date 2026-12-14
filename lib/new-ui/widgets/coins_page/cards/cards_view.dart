import "dart:math";

import "package:cake_wallet/core/utilities.dart";
import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/bitcoin_amount_display_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/utils/responsive_layout_util.dart";
import "package:cake_wallet/view_model/dashboard/dashboard_view_model.dart";
import "package:cake_wallet/view_model/wallet_account_list/wallet_account_list_view_model.dart";
import "package:cw_core/balance_card_layout.dart";
import "package:cw_core/card_design.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:mobx/mobx.dart";

import 'package:cake_wallet/new-ui/widgets/coins_page/cards/balance_card.dart';

class CardsView extends StatefulWidget {
  const CardsView(
      {required this.dashboardViewModel,
      required this.accountListViewModel,
      required this.lightningMode,
      required this.onCompactModeBackgroundCardsTapped,
      required this.onCustomizeTapped,
      super.key});

  final DashboardViewModel dashboardViewModel;
  final WalletAccountListViewModel? accountListViewModel;
  final VoidCallback onCompactModeBackgroundCardsTapped;
  final VoidCallback onCustomizeTapped;
  final bool lightningMode;

  @override
  _CardsViewState createState() => _CardsViewState();
}

class _CardsViewState extends State<CardsView> {
  late int _selectedIndex;
  ReactionDisposer? _cardOrderReaction;

  int get _fallbackSelectedIndex => max(0, widget.dashboardViewModel.cardOrder.length - 1);

  @override
  void initState() {
    super.initState();
    _selectedIndex = _fallbackSelectedIndex;
    _cardOrderReaction = reaction(
      (_) => widget.dashboardViewModel.cardOrder.values.toList(),
      (_) {
        if (mounted) setState(() => _selectedIndex = _fallbackSelectedIndex);
      },
    );
  }

  @override
  void dispose() {
    _cardOrderReaction?.call();
    super.dispose();
  }

  static const Duration animDuration = Duration(milliseconds: 250);
  static const Curve animCurve = Curves.easeOutCubic;
  static const Duration fadeOutDuration = Duration(milliseconds: 100);
  static const Duration fadeInDuration = Duration(milliseconds: 300);
  static const Duration designSwitchDuration = Duration(milliseconds: 150);
  static const int compactModeTreshold = 4;
  static const int maxCards = 5;
  static const double compactOverlap = 5;
  static const double regularOverlap = 46;

  /// Bitcoin with multi-accounts off always renders a single card, in any mode.
  bool get _isSingleCardWallet =>
      widget.dashboardViewModel.wallet.type == WalletType.bitcoin &&
      !widget.dashboardViewModel.isMultiAccountsEnabled;

  /// No account name on the card: Lightning card, or a single-card wallet.
  bool get _hideAccountInfo => widget.lightningMode || _isSingleCardWallet;

  bool get _hideFiatBalance =>
      !widget.dashboardViewModel.hasBalance &&
      !widget.dashboardViewModel.balanceViewModel.showCombinedBalance &&
      widget.dashboardViewModel.balanceViewModel.displayMode != BalanceDisplayMode.hiddenBalance;

  Widget _buildCard(int visualIndex, int realIndex, int numCards, double parentWidth,
      bool compactMode, double overlapAmount) {
    final baseTop = overlapAmount * (numCards - 1);
    final scaleFactor = compactMode ? 1 : 0.96;

    final howFarBehind = (_selectedIndex - visualIndex + numCards) % numCards;

    // In Lightning mode every card is full size so the background cards hide
    // exactly behind the front card instead of showing stepped edges.
    final scale = widget.lightningMode ? 1.0 : pow(scaleFactor, howFarBehind).toDouble();

    final top = baseTop - (howFarBehind * overlapAmount);
    final left = (parentWidth - effectiveCardWidth) / 2.0;

    final isSelected = _selectedIndex == visualIndex;

    // In Lightning mode the account stack collapses behind the front card.
    final isCollapsedAway = widget.lightningMode && !isSelected;

    final accounts = widget.accountListViewModel?.accounts;
    final account = accounts?.firstWhereOrNull((account) => account.id == realIndex);
    final cardLabel = !_hideAccountInfo && account != null ? account.label : S.of(context).balance;

    Future<void> onCardTap() async {
      if (widget.lightningMode) return;
      if (compactMode && visualIndex != 0) {
        widget.onCompactModeBackgroundCardsTapped();
      } else if (!compactMode) {
        if (account != null && !_hideAccountInfo) {
          await widget.accountListViewModel!.select(account);
        }
        if (mounted) setState(() => _selectedIndex = visualIndex);
      }
    }

    void onCardLongPress() {
      if (_selectedIndex == visualIndex) {
        widget.dashboardViewModel.balanceViewModel.switchBalanceValue();
      }
      HapticFeedback.heavyImpact();
    }

    return AnimatedPositioned(
      key: ValueKey("$visualIndex $realIndex"),
      duration: animDuration,
      curve: animCurve,
      top: top,
      left: left,
      child: IgnorePointer(
        ignoring: isCollapsedAway,
        child: ExcludeSemantics(
          excluding: isCollapsedAway,
          child: AnimatedOpacity(
            // Fast fade-out going into Lightning, slower fade-in coming back.
            duration: isCollapsedAway ? fadeOutDuration : fadeInDuration,
            curve: isCollapsedAway ? Curves.easeOut : Curves.easeIn,
            opacity: isCollapsedAway ? 0 : 1,
            child: AnimatedScale(
              duration: animDuration,
              curve: animCurve,
              scale: scale,
              // The card is the tap target; the balances and the card's own buttons stay
              // reachable as children of this node.
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                identifier: "home_page_balance_card_${realIndex}_key",
                button: true,
                selected: isSelected,
                label: cardLabel,
                hint: isSelected
                    ? (widget.dashboardViewModel.balanceViewModel.displayMode ==
                            BalanceDisplayMode.hiddenBalance
                        ? S.of(context).long_press_show_balance
                        : S.of(context).long_press_hide_balance)
                    : null,
                onTap: onCardTap,
                onLongPress: isSelected ? onCardLongPress : null,
                child: GestureDetector(
                  excludeFromSemantics: true,
                  onTap: onCardTap,
                  onLongPress: onCardLongPress,
                  child: Observer(builder: (_) {
                    final account = widget.accountListViewModel?.accounts
                        .firstWhereOrNull((account) => account.id == realIndex);

                    // The second balance should always be the lightning balance
                    final walletBalanceRecord = widget.dashboardViewModel.balanceViewModel
                        .getMainBalanceRecord(widget.lightningMode);

                    late final String walletBalance;
                    late final String walletFiatBalance;
                    if (widget.dashboardViewModel.mwebEnabled &&
                        widget.dashboardViewModel.hasMweb) {
                      if (widget.dashboardViewModel.balanceViewModel.displayMode ==
                          BalanceDisplayMode.hiddenBalance) {
                        walletBalance = '●●●●●●';
                        walletFiatBalance = '●●●●●●';
                      } else {
                        walletBalance = walletBalanceRecord?.combinedAvailableBalance ?? "0";
                        walletFiatBalance =
                            walletBalanceRecord?.combinedFiatAvailableBalance ?? "0.00";
                      }
                    } else if (widget.dashboardViewModel.balanceViewModel.showCombinedBalance) {
                      walletBalance = "";
                      walletFiatBalance =
                          widget.dashboardViewModel.balanceViewModel.combinedFiatBalance;
                    } else {
                      walletBalance = walletBalanceRecord?.availableBalance ?? "0";
                      walletFiatBalance = walletBalanceRecord?.fiatAvailableBalance ?? "0.00";
                    }

                    // the card designs is empty if widget gets built before it loads.
                    // should get populated before user sees anything
                    final designIndex = widget.dashboardViewModel.cardAccountIndices.indexOf(
                      widget.lightningMode ? -2 : realIndex,
                    );
                    final cardDesign = designIndex < 0 ||
                            designIndex >= widget.dashboardViewModel.cardDesigns.length
                        ? CardDesign.genericDefault
                        : widget.dashboardViewModel.cardDesigns[designIndex];

                    final showAccount = account != null && !_hideAccountInfo;
                    final accountName = showAccount ? account.label : "";
                    final accountBalance = showAccount ? account.balance : null;

                    final assetName = widget.dashboardViewModel.balanceViewModel.showCombinedBalance
                        ? ""
                        : walletBalanceRecord?.formattedAssetTitle ?? assetTitleFallback;

                    return BalanceCard(
                      excludeAccountName: true,
                      width: effectiveCardWidth,
                      accountName: accountName,
                      accountBalance: accountBalance,
                      designSwitchDuration: designSwitchDuration,
                      assetName: assetName,
                      capitalizeAssetName: _shouldCapitalizeAssetName(),
                      balance: walletBalance,
                      fiatCurrencyTitle: walletBalanceRecord?.fiatCurrency?.title ??
                          widget.dashboardViewModel.settingsStore.fiatCurrency.title,
                      fiatFirst: widget.dashboardViewModel.balanceViewModel.showCombinedBalance,
                      fiatBalance: _hideFiatBalance ? "" : walletFiatBalance,
                      selected: isSelected,
                      onCustomizeTapped: isSelected ? widget.onCustomizeTapped : null,
                      design: cardDesign,
                    );
                  }),
                ),
              ),
            ),

          ),
        ),
      ),
    );
  }

  String get assetTitleFallback =>
      widget.dashboardViewModel.appStore.amountParsingProxy.getCryptoSymbol(
          widget.lightningMode ? CryptoCurrency.btcln : widget.dashboardViewModel.wallet.currency);

  bool _shouldCapitalizeAssetName() {
    if (widget.dashboardViewModel.wallet.type != WalletType.bitcoin) {
      return true;
    }

    switch (widget.dashboardViewModel.settingsStore.displayAmountsInSatoshi) {
      case BitcoinAmountDisplayMode.satoshi:
        return false;
      case BitcoinAmountDisplayMode.satoshiForLightning:
        return !widget.lightningMode;
      case BitcoinAmountDisplayMode.bitcoin:
        return true;
      default:
        return true;
    }
  }

  double get effectiveCardWidth => min(
        MediaQuery.sizeOf(context).width * 0.878,
        responsiveLayoutUtil.shouldRenderMobileUI ? 768 : 512,
      );

  double _getBoxHeight(int numCards, double overlapAmount) =>
      (2 / 3.2) * effectiveCardWidth + overlapAmount * (numCards - 1);

  int? _visualIndexForSelectedAccount(Map<int, int> order) {
    final vm = widget.accountListViewModel;
    if (vm == null || _hideAccountInfo) return null;

    final selectedId = vm.selectedAccount?.id;
    for (final entry in order.entries) {
      if (entry.value == selectedId) return entry.key;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Observer(builder: (context) {
        final parentWidth = MediaQuery.sizeOf(context).width;
        final children = <Widget>[];

        // The account stack stays built in Lightning mode so it can animate
        // in and out instead of being swapped for a separate single card.
        final stack = _isSingleCardWallet
            ? const [0]
            : BalanceCardLayout.stackFromOrder(widget.dashboardViewModel.cardOrder);
        if (stack.isEmpty) return const SizedBox.shrink();

        final numCards = stack.length;
        if (_selectedIndex < 0 || _selectedIndex >= numCards) {
          _selectedIndex = numCards - 1;
        }
        final order = {for (int i = 0; i < stack.length; i++) i: stack[i]};

        final followIndex = _visualIndexForSelectedAccount(order);
        if (followIndex != null) _selectedIndex = followIndex;

        final compactMode = numCards >= compactModeTreshold;
        // Zero overlap in Lightning mode: all cards slide to the top and the
        // box height animates down to a single card.
        final overlapAmount =
            widget.lightningMode ? 0.0 : (compactMode ? compactOverlap : regularOverlap);

        for (int i = min(numCards - 1, maxCards); i >= 0; i--) {
          final visualIndex = (_selectedIndex - i + numCards) % numCards;
          final realIndex = order[visualIndex]!;

          children.add(_buildCard(
              visualIndex, realIndex, numCards, parentWidth, compactMode, overlapAmount));
        }

        return AnimatedContainer(
          duration: animDuration,
          curve: animCurve,
          width: double.infinity,
          height: _getBoxHeight(numCards, overlapAmount),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: children,
          ),
        );
      });
}
