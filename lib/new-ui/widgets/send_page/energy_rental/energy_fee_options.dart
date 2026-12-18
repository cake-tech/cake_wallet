import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_bloc.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:flutter/material.dart";

class EnergyFeeOptions extends StatelessWidget {
  const EnergyFeeOptions({
    required this.bloc,
    required this.offer,
    required this.sendViewModel,
    super.key,
  });

  final EnergyRentalBloc bloc;
  final EnergyRentalOffered offer;
  final SendViewModel sendViewModel;

  int get _savedPercent =>
      ((offer.normalFee - offer.rentFee).amount * BigInt.from(100) ~/ offer.normalFee.amount)
          .toInt();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final normalOption = _EnergyFeeOption(
      key: const ValueKey("energy_fee_options_normal_key"),
      title: S.of(context).normal_fee,
      description: offer.canPayNormalFee
          ? S.of(context).sends_right_away
          : S.of(context).not_enough_trx_for_fee,
      fee: offer.normalFee,
      sendViewModel: sendViewModel,
      isSelected: !offer.isRentSelected,
      onSelected: offer.canPayNormalFee
          ? () => bloc.add(const FeeOptionSelected(isRentSelected: false))
          : null,
    );

    final rentOption = _EnergyFeeOption(
      key: const ValueKey("energy_fee_options_rent_key"),
      title: S.of(context).rent_energy,
      tag: S.of(context).save_percent(_savedPercent.toString()),
      description: S.of(context).takes_about_a_minute,
      fee: offer.rentFee,
      sendViewModel: sendViewModel,
      isSelected: offer.isRentSelected,
      onSelected: () => bloc.add(const FeeOptionSelected(isRentSelected: true)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Text(
          S.of(context).fee,
          style: textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
        Container(
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              if (offer.canPayNormalFee) normalOption else rentOption,
              Divider(
                height: 1,
                thickness: 1,
                indent: 12,
                endIndent: 12,
                color: colors.surfaceContainerHigh,
              ),
              if (offer.canPayNormalFee) rentOption else normalOption,
            ],
          ),
        ),
        Text(
          S.of(context).rent_energy_description(sendViewModel.selectedCryptoCurrencySymbol),
          style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _EnergyFeeOption extends StatelessWidget {
  const _EnergyFeeOption({
    required this.title,
    required this.description,
    required this.fee,
    required this.sendViewModel,
    required this.isSelected,
    required this.onSelected,
    this.tag,
    super.key,
  });

  final String title;
  final String description;
  final String? tag;
  final Money fee;
  final SendViewModel sendViewModel;
  final bool isSelected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isEnabled = onSelected != null;
    final fiatFee = sendViewModel.feeFiatAmountFormatted(fee);

    return MergeSemantics(
      child: Semantics(
        identifier: TestId.fromKey(key),
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        enabled: isEnabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSelected,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Row(
              spacing: 12,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    size: 22,
                    color: isSelected ? colors.primary : colors.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            title,
                            style: textTheme.titleMedium?.copyWith(color: colors.onSurface),
                          ),
                          if (tag != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: colors.primary.withAlpha(36),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                tag!,
                                style: textTheme.labelMedium?.copyWith(color: colors.primary),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        description,
                        style: textTheme.bodyMedium?.copyWith(
                          color: isEnabled ? colors.onSurfaceVariant : colors.error,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    Text(
                      sendViewModel.amountParsingProxy.asDisplayStringWithSymbol(fee),
                      style: textTheme.titleMedium?.copyWith(color: colors.onSurface),
                    ),
                    if (fiatFee.isNotEmpty)
                      Text(
                        fiatFee,
                        style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
