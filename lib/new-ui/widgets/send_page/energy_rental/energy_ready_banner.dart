import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_step_header.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";
import "package:intl/intl.dart";

class EnergyReadyBanner extends StatelessWidget {
  const EnergyReadyBanner({required this.endsAt, required this.tokenSymbol, super.key});

  final DateTime endsAt;
  final String tokenSymbol;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final time = DateFormat.Hm(Localizations.localeOf(context).toString()).format(endsAt);

    return Column(
      spacing: 16,
      children: [
        EnergyRentalStepHeader(step: 2, label: S.of(context).energy_step_send(tokenSymbol)),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.primary.withAlpha(36),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            spacing: 10,
            children: [
              CakeImageWidget(
                imageUrl: "assets/new-ui/lightning.svg",
                width: 20,
                height: 20,
                colorFilter: ColorFilter.mode(colors.primary, BlendMode.srcIn),
              ),
              Expanded(
                child: Text(
                  S.of(context).energy_ready_send_before(time),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurface),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
