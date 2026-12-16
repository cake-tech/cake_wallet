import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class EvmNetworksImage extends StatelessWidget {
  const EvmNetworksImage({required this.width, required this.height, super.key});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Stack(
      children: [
        CakeImageWidget(
          imageUrl: "assets/new-ui/evm_network.svg",
          width: width,
          height: height,
          colorFilter: ColorFilter.mode(colors.onSurfaceVariant, BlendMode.srcIn),
        ),
        CakeImageWidget(
          imageUrl: "assets/new-ui/evm_network_nodes.svg",
          width: width,
          height: height,
          colorFilter: ColorFilter.mode(colors.onSurface, BlendMode.srcIn),
        ),
      ],
    );
  }
}
