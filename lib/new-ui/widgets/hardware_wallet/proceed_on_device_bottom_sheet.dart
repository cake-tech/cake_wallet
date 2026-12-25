import "package:cake_wallet/entities/hardware_wallet/hardware_wallet_device.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cw_core/wallet_info.dart";
import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class ProceedOnDeviceSheet extends StatelessWidget {
  const ProceedOnDeviceSheet({required this.hardwareWalletType, super.key});

  final HardwareWalletType hardwareWalletType;

  static CupertinoModalBottomSheetRoute<void> route(
    BuildContext context, {
    required HardwareWalletType hardwareWalletType,
  }) =>
      CupertinoModalBottomSheetRoute<void>(
        expanded: true,
        isDismissible: false,
        enableDrag: false,
        modalBarrierColor: Colors.black12,
        transitionBackgroundColor: Colors.black,
        barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        containerBuilder: (context, _, child) => Padding(
          padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 10),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          ),
        ),
        builder: (_) => ProceedOnDeviceSheet(hardwareWalletType: hardwareWalletType),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            top: false,
            child: SizedBox.expand(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  spacing: 12,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CakeImageWidget(
                      imageUrl: hardwareWalletType.hardwareWalletIcon,
                      width: 100,
                      colorFilter: ColorFilter.mode(
                        Theme.of(context).colorScheme.onSurfaceVariant,
                        BlendMode.srcIn,
                      ),
                    ),
                    Text(
                      S.of(context).proceed_on_device,
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 20,
                      ),
                    ),
                    Text(
                      S.of(context).proceed_on_device_description,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
