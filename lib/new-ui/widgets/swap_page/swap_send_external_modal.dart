import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/copy_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_modal_header.dart";
import "package:cake_wallet/src/screens/receive/widgets/qr_image.dart";
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/utils/address_formatter.dart";
import "package:cake_wallet/utils/clipboard_util.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/payment_uris.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";

class SwapSendExternalModal extends StatefulWidget {
  const SwapSendExternalModal({
    required this.address,
    required this.amount,
    required this.uri,
    required this.from,
    required this.to,
    super.key,
    this.extraId,
    this.title,
    this.pop=true,
  });

  final CryptoCurrency from;
  final CryptoCurrency to;
  final String address;
  final String amount;
  final PaymentURI? uri;
  final String? extraId;
  final bool pop;

  /// Header text; defaults to "Swap".
  final String? title;

  @override
  State<SwapSendExternalModal> createState() => _SwapSendExternalModalState();
}

class _SwapSendExternalModalState extends State<SwapSendExternalModal> {
  bool largeQrMode = false;
  static const warningTextColor = Color(0xFFFFB84E);
  static const warningBackgroundColor = Color(0xFF8E5800);

  @override
  Widget build(BuildContext context) {
    if (widget.address.isEmpty) {
      return const SizedBox.shrink();
    }
    final resolvedSize = MediaQuery.of(context).size.width * (largeQrMode ? 0.8 : 0.54);

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if(widget.pop)
        Navigator.of(context, rootNavigator: true).pop();
      },
      child: SafeArea(
        bottom:false,
        child: Container(
          decoration: RoundedDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: SafeArea(
            top:false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ModalTopBar(
                  testId: "swap_send_external_modal_top_bar",
                  title: "",
                  leadingWidget: SwapModalHeader(
                      fromIconPath: widget.from.iconPath ?? "",
                      toIconPath: widget.to.iconPath ?? "",
                      title: widget.title),
                  trailingIcon: const Icon(Icons.close),
                  trailingSemanticLabel: S.of(context).close,
                  onTrailingPressed: Navigator.of(context).pop,
                ),
                Flexible(child: SingleChildScrollView(child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    spacing: 24,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Text(
                            S.of(context).send_exactly,
                            style: TextStyle(
                                fontSize: 16,
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.w500),
                          ),
                          Container(
                              decoration: RoundedDecoration(
                                  color: Theme.of(context).colorScheme.surfaceContainer,
                                  borderRadius: BorderRadius.circular(12)),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 8,
                                  children: [
                                    Text(
                                      widget.amount,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w500,
                                          fontSize: 16,
                                          color: Theme.of(context).colorScheme.primary),
                                    ),
                                    Text(
                                      widget.from.title,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w400,
                                          fontSize: 16,
                                          color: Theme.of(context).colorScheme.primary),
                                    ),
                                  ],
                                ),
                              )),
                          Text(
                            "${S.of(context).network_prefix_on} ${chainNameForCurrency(widget.from)}",
                            style: TextStyle(
                                fontSize: 16,
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.w500),
                          ),
                          Text("${S.of(context).to.toLowerCase()}:",
                              style: TextStyle(
                                  fontSize: 16,
                                  color: Theme.of(context).colorScheme.onSurface,
                                  fontWeight: FontWeight.w500))
                        ],
                      ),
                      if (widget.uri != null)
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              largeQrMode = !largeQrMode;
                            });
                          },
                          child: TweenAnimationBuilder<double>(
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeOutCubic,
                            tween: Tween<double>(
                              begin: resolvedSize,
                              end: resolvedSize,
                            ),
                            builder: (context, animatedSize, child) => SizedBox(
                              width: animatedSize,
                              height: animatedSize,
                              child: RoundedClip(
                                borderRadius: BorderRadius.circular(16),
                                child: QrImage(
                                  size: animatedSize,
                                  embeddedImagePath: widget.from.iconPath,
                                  data: widget.uri!.toString(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      AddressFormatter.buildSegmentedAddress(
                          address: widget.address,
                          evenTextStyle: TextStyle(color: Theme
                              .of(context)
                              .colorScheme
                              .onSurface, fontFamily: "IBM Plex Mono", fontSize: 16),
                          textAlign: TextAlign.center),
                      Container(
                          decoration: RoundedDecoration(
                            color: warningBackgroundColor,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              S.of(context).send_external_desc,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: warningTextColor, fontSize: 14, fontWeight: FontWeight.w500),
                            ),
                          )),
                      if (widget.extraId != null)
                        CopyWrapper(
                          data: ClipboardData(
                              text: widget.extraId!),
                          builder: (context, copied) => Container(
                            width: double.infinity,
                            decoration: RoundedDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 8,
                                children: [
                                  Text(
                                    widget.from.memoLabelType == MemoLabelType.destinationTag
                                        ? S.of(context).destination_tag
                                        : S.of(context).memo,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w500,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    spacing: 8,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          widget.extraId!,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w600,
                                              color: Theme.of(context).colorScheme.primary),
                                        ),
                                      ),
                                      AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 200),
                                        child: Icon(
                                          copied ? Icons.check : Icons.copy,
                                          key: ValueKey(copied),
                                          // Only the icon changes here, so label
                                          // the copied state for CopyWrapper's
                                          // live region to announce.
                                          semanticLabel: copied ? S.of(context).copied : null,
                                          size: 18,
                                          color: Theme.of(context).colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Row(
                        spacing: 8,
                        children: [
                          Flexible(
                            child: NewPrimaryButton(
                                onPressed: () =>
                                    ClipboardUtil.copyToClipboard(context, widget.address),
                                text: S.of(context).copy,
                                color: Theme.of(context).colorScheme.primary,
                                textColor: Theme.of(context).colorScheme.onPrimary),
                          ),
                          Flexible(
                            child: NewPrimaryButton(
                                onPressed: Navigator.of(context).pop,
                                text: S.of(context).sent_the_funds,
                                color: Theme.of(context).colorScheme.surfaceContainer,
                                textColor: Theme.of(context).colorScheme.primary),
                          ),
                        ],
                      ),
                      const SizedBox()
                    ],
                  ),
                ))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
