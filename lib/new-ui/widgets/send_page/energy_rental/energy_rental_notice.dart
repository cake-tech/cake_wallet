import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class EnergyRentalNotice extends StatelessWidget {
  const EnergyRentalNotice({required this.title, required this.description, this.icon, super.key});

  final String title;
  final String description;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        spacing: 8,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child:
                icon ??
                CakeImageWidget(
                  imageUrl: "assets/new-ui/warning.svg",
                  width: 48,
                  height: 48,
                  colorFilter: ColorFilter.mode(colors.error, BlendMode.srcIn),
                ),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            style: textTheme.headlineMedium?.copyWith(color: colors.onSurface),
          ),
          Text(
            description,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
