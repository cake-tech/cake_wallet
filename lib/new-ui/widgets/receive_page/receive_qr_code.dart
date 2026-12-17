import "dart:math";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/screens/receive/widgets/qr_image.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";

class ReceiveQrCode extends StatelessWidget {
  const ReceiveQrCode({
    required this.qrData,
    required this.embeddedIconAsset,
    required this.hasPayjoin,
    required this.largeQrMode,
    required this.onTap,
    this.isFetching = false,
    super.key,
  });

  final String qrData;
  final String embeddedIconAsset;
  final bool hasPayjoin;
  final bool largeQrMode;
  final VoidCallback onTap;
  final bool isFetching;

  static const double largeQrModeBottomPadding = 140;
  static const Duration animationDuration = Duration(milliseconds: 500);

  @override
  Widget build(BuildContext context) {
    final isLightMode = Theme.of(context).brightness == Brightness.light;
    final targetY = largeQrMode ? largeQrModeBottomPadding + 50.0 : 0.0;
    final qrSize = min(MediaQuery.of(context).size.width, MediaQuery.of(context).size.height) * 0.5;
    final qrScale = largeQrMode ? 1.7 : 1.0;

    return Stack(
      alignment: Alignment.topCenter,
      children: [
        AnimatedSlide(
          curve: Curves.easeOutCubic,
          duration: animationDuration,
          offset: largeQrMode ? const Offset(0, -1) : Offset.zero,
          child: AnimatedOpacity(
            duration: animationDuration,
            opacity: largeQrMode ? 1 : 0,
            child: CakeImageWidget(
              imageUrl: isLightMode
                  ? "assets/new-ui/cakewallet-wordmark-light.svg"
                  : "assets/new-ui/cakewallet-wordmark.svg",
              height: 45,
            ),
          ),
        ),
        MergeSemantics(
          child: Semantics(
            identifier: "receive_page_qr_code_key",
            button: true,
            label: largeQrMode ? S.of(context).close : S.of(context).qr_fullscreen,
            child: GestureDetector(
              onTap: onTap,
              behavior: HitTestBehavior.opaque,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: targetY),
                duration: animationDuration,
                curve: Curves.easeOutCubic,
                builder: (context, value, child) => Transform.translate(
                  offset: Offset(0, value),
                  child: child,
                ),
                child: Column(
                  children: [
                    AnimatedScale(
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.bottomCenter,
                      scale: qrScale,
                      duration: animationDuration,
                      child: AnimatedContainer(
                        duration: animationDuration,
                        curve: Curves.easeOutCubic,
                        width: qrSize,
                        height: qrSize,
                        decoration: BoxDecoration(
                          borderRadius: hasPayjoin
                              ? const BorderRadius.vertical(top: Radius.circular(20))
                              : BorderRadius.circular(20),
                          color: Colors.white,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                            color: hasPayjoin && !largeQrMode
                                ? Theme.of(context).colorScheme.surfaceContainer
                                : Colors.transparent,
                          ),
                          child: ClipRRect(
                            borderRadius: hasPayjoin
                                ? const BorderRadius.vertical(top: Radius.circular(20))
                                : BorderRadius.circular(20),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                AnimatedOpacity(
                                  duration: animationDuration,
                                  opacity: isFetching ? 0.35 : 1,
                                  child: QrImage(
                                    data: qrData,
                                    size: qrSize,
                                    semanticsLabel: S.of(context).qr_code_receive_address,
                                    embeddedImagePath: embeddedIconAsset,
                                  ),
                                ),
                                if (isFetching) const CupertinoActivityIndicator(radius: 14),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    ClipRect(
                      child: AnimatedAlign(
                        duration: animationDuration,
                        curve: Curves.easeOutCubic,
                        heightFactor: hasPayjoin ? 1 : 0,
                        alignment: Alignment.center,
                        child: ExcludeSemantics(
                          excluding: !hasPayjoin,
                          child: AnimatedContainer(
                            duration: animationDuration,
                            curve: Curves.easeOutCubic,
                            width: qrSize * qrScale,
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
                      duration: animationDuration,
                      curve: Curves.easeOutCubic,
                      child: SizedBox(height: largeQrMode ? largeQrModeBottomPadding + 40 : 0),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
