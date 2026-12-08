import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/money/currency_symbol_text.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/card_design.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";

class BalanceCard extends StatelessWidget {
  const BalanceCard({
    required this.width,
    required this.design,
    required this.asset,
    this.accountBalance,
    this.balance,
    this.fiatBalance,
    this.fiatCurrency,
    this.gradient,
    this.accountIndex,
    this.accountName = "",
    this.borderRadius = 20,
    this.selected = false,
    this.designSwitchDuration = Duration.zero,
    this.onCustomizeTapped,
    this.fiatFirst = false,
    this.excludeAccountName = false,
    super.key,
  });

  final double width;
  final double borderRadius;
  final Gradient? gradient;
  final Money? accountBalance;
  final bool excludeAccountName;
  final String accountName;
  final Money? balance;
  final Money? fiatBalance;
  final CryptoCurrency asset;
  final FiatCurrency? fiatCurrency;
  final bool fiatFirst;
  final int? accountIndex;
  final bool selected;
  final CardDesign design;
  final Duration designSwitchDuration;
  final VoidCallback? onCustomizeTapped;

  @override
  Widget build(BuildContext context) {
    const Duration textFadeDuration = Duration(milliseconds: 80);
    final double iconWidth = width * 0.15;

    // Fiat amounts carry their own sign (or ISO code), so only crypto gets a
    // separate currency label next to the main balance.
    final showFiatMain = fiatFirst && fiatCurrency != null;

    final leadText = fiatFirst ? S.of(context).wallet_balance : accountName;

    final bool showText =
        accountBalance != null || leadText.isNotEmpty || balance != null || fiatBalance != null;

    final height = width * 0.62;

    return AnimatedContainer(
      duration: designSwitchDuration,
      width: width,
      height: height,
      decoration: ShapeDecoration(
        gradient: gradient ?? design.gradient,
        shape: RoundedSuperellipseBorder(
          side: const BorderSide(color: Color(0x44FFFFFF), width: 1),
          borderRadius: BorderRadiusGeometry.circular(borderRadius),
        ),
      ),
      child: Stack(
        children: [
          AnimatedSwitcher(
            duration: designSwitchDuration,
            switchInCurve: Curves.easeInOut,
            switchOutCurve: Curves.easeInOut,
            child: design.backgroundType == CardDesignBackgroundTypes.svgFull
                ? ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(borderRadius),
                    key: ValueKey(design.imagePath),
                    // Purely decorative card artwork.
                    child: ExcludeSemantics(
                      child: CakeImageWidget(
                        imageUrl: design.imagePath,
                        width: width,
                        height: height,
                        fit: BoxFit.fill,
                      ),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey("svgFullOff")),
          ),
          Padding(
            padding: EdgeInsets.all(width * 0.05),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              mainAxisSize: MainAxisSize.max,
              children: [
                if (showText)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.max,
                    children: [
                      if (leadText.isNotEmpty || accountBalance != null)
                        Row(
                          mainAxisSize: MainAxisSize.max,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              spacing: 4,
                              children: [
                                if (accountIndex != null)
                                  Opacity(
                                    opacity: 0.5,
                                    child: AnimatedDefaultTextStyle(
                                      duration: designSwitchDuration,
                                      style: Theme.of(context).textTheme.titleMedium!.copyWith(
                                        fontWeight: FontWeight.w500,
                                        color: design.colors.textColor,
                                      ),
                                      child: ExcludeSemantics(
                                        excluding: excludeAccountName && leadText == accountName,
                                        child: Text("$accountIndex."),
                                      ),
                                    ),
                                  ),
                                AnimatedDefaultTextStyle(
                                  duration: designSwitchDuration,
                                  style: Theme.of(context).textTheme.titleMedium!.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: design.colors.textColor.withAlpha(
                                      leadText == accountName ? 255 : 128,
                                    ),
                                  ),
                                  child: ExcludeSemantics(
                                    excluding: excludeAccountName && leadText == accountName,
                                    child: Text(leadText),
                                  ),
                                ),
                              ],
                            ),
                            AnimatedOpacity(
                              opacity: selected ? 0 : 1,
                              duration: textFadeDuration,
                              // Opacity alone keeps the text readable by screen
                              // readers, so drop it while it is invisible.
                              child: ExcludeSemantics(
                                excluding: selected,
                                child: MoneyText.optional(
                                  accountBalance,
                                  fractionalDigits: accountBalance?.decimals ?? 8,
                                  showSymbol: false,
                                  style: TextStyle(color: design.colors.textColor, fontSize: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      AnimatedOpacity(
                        opacity: selected ? 1 : 0,
                        duration: textFadeDuration,
                        // Only the selected card's balance is visible, so only it
                        // may be announced.
                        child: ExcludeSemantics(
                          excluding: !selected,
                          child: Semantics(
                            container: true,
                            identifier: fiatFirst
                                ? "balance_card_fiat_balance_key"
                                : "balance_card_crypto_balance_key",
                            child: AnimatedSwitcher(
                              duration: designSwitchDuration,
                              layoutBuilder: (currentChild, previousChildren) => Stack(
                                alignment: Alignment.centerLeft,
                                children: <Widget>[...previousChildren, ?currentChild],
                              ),
                              child: Row(
                                key: ValueKey(
                                  showFiatMain
                                      ? "$fiatBalance ${fiatCurrency!.title}"
                                      : "$balance ${asset.symbol.toUpperCase()}",
                                ),
                                spacing: 8,
                                children: [
                                  AnimatedDefaultTextStyle(
                                    duration: designSwitchDuration,
                                    style: DefaultTextStyle.of(context).style.copyWith(
                                      color: design.colors.textColor,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w500,
                                      letterSpacing: -0.4,
                                    ),
                                    child: !fiatFirst && balance == null
                                        ? MoneyText.optional(
                                            accountBalance,
                                            fractionalDigits: accountBalance?.decimals ?? 8,
                                            showSymbol: false,
                                          )
                                        : MoneyText.optional(
                                            fiatFirst ? fiatBalance : balance,
                                            trimZeros: !fiatFirst,
                                            showSymbol: showFiatMain,
                                          ),
                                  ),
                                  if (!showFiatMain)
                                    AnimatedDefaultTextStyle(
                                      duration: designSwitchDuration,
                                      style: DefaultTextStyle.of(context).style.copyWith(
                                        color: design.colors.textColorSecondary,
                                        fontSize: 28,
                                        fontWeight: FontWeight.w400,
                                        letterSpacing: -0.4,
                                      ),
                                      child: CurrencySymbolText(asset),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      AnimatedDefaultTextStyle(
                        duration: designSwitchDuration,
                        style: DefaultTextStyle.of(context).style.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          color: design.colors.textColorSecondary,
                        ),
                        child: Semantics(
                          container: true,
                          identifier: !selected
                              ? null
                              : fiatFirst
                              ? "balance_card_crypto_balance_key"
                              : "balance_card_fiat_balance_key",
                          child: AnimatedSwitcher(
                            duration: designSwitchDuration,
                            layoutBuilder: (currentChild, previousChildren) {
                              final currentKey = currentChild?.key;
                              return Stack(
                                alignment: Alignment.centerLeft,
                                children: <Widget>[
                                  for (final child in previousChildren)
                                    if (child.key != currentKey) child,
                                  ?currentChild,
                                ],
                              );
                            },
                            child: MoneyText.optional(
                              fiatFirst ? balance : fiatBalance,
                              withSymbolPrefix: true,
                              trimZeros: fiatFirst,
                              key: const ValueKey("balance_card_sub_balance"),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Container(),
                Row(
                  mainAxisSize: MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const SizedBox.shrink(),
                    AnimatedSwitcher(
                      duration: designSwitchDuration,
                      switchInCurve: Curves.easeInOut,
                      switchOutCurve: Curves.easeInOut,
                      child: design.backgroundType == CardDesignBackgroundTypes.svgIcon
                          // Purely decorative card artwork.
                          ? ExcludeSemantics(
                              child: _CornerSvgIcon(design: design, iconWidth: iconWidth),
                            )
                          : const SizedBox.shrink(key: ValueKey("svgIconOff")),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: AnimatedOpacity(
              duration: designSwitchDuration,
              opacity: onCustomizeTapped == null ? 0 : 1,
              // Faded out and inert: must not be a focusable phantom control.
              child: ExcludeSemantics(
                excluding: onCustomizeTapped == null,
                child: Semantics(
                  button: true,
                  label: S.of(context).wallet_menu,
                  onTap: onCustomizeTapped,
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    behavior: HitTestBehavior.opaque,
                    onTap: onCustomizeTapped,
                    child: SizedBox(
                      height: 40,
                      width: 40,
                      child: Center(
                        child: CakeImageWidget(
                          imageUrl: "assets/new-ui/3dots_vertical.svg",
                          alignment: Alignment.topRight,
                          colorFilter: ColorFilter.mode(
                            design.colors.textColorSecondary,
                            BlendMode.srcIn,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CornerSvgIcon extends StatelessWidget {
  const _CornerSvgIcon({required this.design, required this.iconWidth});

  final CardDesign design;
  final double iconWidth;

  @override
  Widget build(BuildContext context) => CakeImageWidget(
    imageUrl: design.imagePath,
    key: ValueKey(design.imagePath),
    height: iconWidth,
    width: iconWidth,
    colorFilter: design.preColoredIcon
        ? null
        : ColorFilter.mode(
            design.colors.backgroundImageColor.withValues(alpha: 0.33),
            BlendMode.dstIn,
          ),
  );
}
