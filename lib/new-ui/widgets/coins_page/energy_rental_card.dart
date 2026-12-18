import "package:cake_wallet/core/tron_energy/energy_rental.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_card_cubit.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";
import "package:intl/intl.dart";

class EnergyRentalCard extends StatelessWidget {
  const EnergyRentalCard({required this.cubit, required this.onFinish, super.key});

  final EnergyRentalCardCubit cubit;
  final ValueChanged<EnergyRental> onFinish;

  @override
  Widget build(BuildContext context) => BlocBuilder<EnergyRentalCardCubit, EnergyRentalCardState>(
    bloc: cubit,
    builder: (context, state) {
      if (state is! EnergyRentalCardShown) {
        return const SizedBox.shrink();
      }

      final colors = Theme.of(context).colorScheme;
      final textTheme = Theme.of(context).textTheme;
      final time = DateFormat.Hm(
        Localizations.localeOf(context).toString(),
      ).format(state.rental.endsAt);

      return Padding(
        padding: const EdgeInsets.only(left: 18, right: 18, top: 24),
        child: MergeSemantics(
          child: Semantics(
            button: true,
            identifier: "home_page_energy_rental_card_key",
            child: GestureDetector(
              onTap: () => onFinish(state.rental),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.primary),
                ),
                child: Row(
                  spacing: 12,
                  children: [
                    CakeImageWidget(
                      imageUrl: "assets/new-ui/lightning.svg",
                      width: 24,
                      height: 24,
                      colorFilter: ColorFilter.mode(colors.primary, BlendMode.srcIn),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            state.isEnergyReady
                                ? S.of(context).your_energy_is_ready
                                : S.of(context).waiting_for_energy,
                            style: textTheme.labelLarge?.copyWith(color: colors.onSurface),
                          ),
                          Text(
                            S.of(context).finish_your_send_before(time),
                            style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 16, color: colors.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
