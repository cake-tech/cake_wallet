import 'dart:math';

import 'package:cake_wallet/di.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/screens/receive/widgets/qr_image.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/themes/core/theme_store.dart';
import 'package:cake_wallet/view_model/wallet_address_list/wallet_address_list_view_model.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

class ReceiveQrCode extends StatelessWidget {
  ReceiveQrCode({
    super.key,
    required this.onTap,
    required this.largeQrMode,
    required this.addressListViewModel,
  });

  final VoidCallback onTap;
  final bool largeQrMode;
  final WalletAddressListViewModel addressListViewModel;

  static const double largeQrModeBottomPadding = 140;
  static const Duration animDuration = Duration(milliseconds: 500);
  final bool isLightMode = !(getIt.get<ThemeStore>().currentTheme.isDark);

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final double resolvedSize = min(screenSize.width, screenSize.height) * 0.5;
    double targetY = largeQrMode ? largeQrModeBottomPadding + 50 : 0;
    double resolvedScale = largeQrMode ? 1.7 : 1;
    bool shrinksForShortViewport = false;
    // Keep the enlarged QR clear of the address and amount rows on short
    // viewports, such as an unfolded phone in landscape.
    const double largeQrChromeHeight = 270;
    if (largeQrMode && screenSize.height < resolvedSize + targetY + largeQrChromeHeight) {
      shrinksForShortViewport = true;
      final double maxVisualHeight =
          max(resolvedSize, screenSize.height - largeQrChromeHeight - 8);
      resolvedScale = min(1.7, maxVisualHeight / resolvedSize);
      targetY = maxVisualHeight - resolvedSize;
    }

    return Stack(
      alignment: Alignment.topCenter,
      children: [
        AnimatedSlide(
          curve: Curves.easeOutCubic,
          duration: animDuration,
          offset: largeQrMode ? Offset(0, -1) : Offset.zero,
          child: AnimatedOpacity(
              duration: animDuration,
              opacity: largeQrMode ? 1 : 0,
              child: CakeImageWidget(
                imageUrl: isLightMode
                    ? "assets/new-ui/cakewallet-wordmark-light.svg"
                    : "assets/new-ui/cakewallet-wordmark.svg",
                height: 45,
              )),
        ),
        // The QR, and the payjoin badge below it, share one tap target, so they
        // are merged into a single button node named by the QR's own label
        // rather than each becoming a separate focus stop.
        MergeSemantics(
          child: Semantics(
            identifier: "receive_page_qr_code_key",
            hint: largeQrMode ? S.of(context).qr_close_fullscreen : S.of(context).qr_fullscreen,
            button: true,
            enabled: true,
            child: GestureDetector(
              onTap: onTap,
              behavior: HitTestBehavior.opaque,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: targetY),
                duration: animDuration,
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Transform.translate(
                    offset: Offset(0, value),
                    child: child,
                  );
                },
                child: Observer(
                  builder: (_) => Column(
                    children: [
                      AnimatedScale(
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.bottomCenter,
                        scale: resolvedScale,
                        duration: animDuration,
                        child: AnimatedContainer(
                          duration: animDuration,
                          curve: Curves.easeOutCubic,
                          width: resolvedSize,
                          height: resolvedSize,
                          decoration: BoxDecoration(
                            borderRadius: addressListViewModel.hasPayjoin
                                ? const BorderRadius.vertical(top: Radius.circular(20))
                                : BorderRadius.circular(20),
                            color: Colors.white,
                          ),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                              color: addressListViewModel.hasPayjoin && !largeQrMode
                                  ? Theme.of(context).colorScheme.surfaceContainer
                                  : Colors.transparent,
                            ),
                            child: ClipRRect(
                              borderRadius: addressListViewModel.hasPayjoin
                                  ? const BorderRadius.vertical(top: Radius.circular(20))
                                  : BorderRadius.circular(20),
                              child: Observer(
                                builder: (_) => QrImage(
                                  data: addressListViewModel.uri.toString(),
                                  size: resolvedSize,
                                  semanticsLabel: S.of(context).qr_code_receive_address,
                                  embeddedImagePath: addressListViewModel.tokenCurrency != null
                                      ? addressListViewModel.tokenCurrency == CryptoCurrency.btcln
                                          ? addressListViewModel.qrImage
                                          : addressListViewModel.tokenCurrency!.iconPath
                                      : addressListViewModel.qrImage,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ClipRect(
                        child: AnimatedAlign(
                          duration: animDuration,
                          curve: Curves.easeOutCubic,
                          heightFactor: addressListViewModel.hasPayjoin ? 1 : 0,
                          alignment: Alignment.center,
                          child: ExcludeSemantics(
                            excluding: !addressListViewModel.hasPayjoin,
                            child: AnimatedContainer(
                              duration: animDuration,
                              curve: Curves.easeOutCubic,
                              width: resolvedSize * resolvedScale,
                              decoration: BoxDecoration(
                                borderRadius:
                                    const BorderRadius.vertical(bottom: Radius.circular(16)),
                                color: Theme.of(context).colorScheme.surfaceContainer,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  spacing: 4,
                                  children: [
                                    const CakeImageWidget(imageUrl: "assets/new-ui/payjoin.svg"),
                                    Text(S.of(context).payjoin_enabled),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      AnimatedSize(
                        duration: animDuration,
                        curve: Curves.easeOutCubic,
                        child: SizedBox(
                            height: largeQrMode
                                ? (shrinksForShortViewport
                                    ? targetY + 8
                                    : largeQrModeBottomPadding + 40)
                                : 0),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
