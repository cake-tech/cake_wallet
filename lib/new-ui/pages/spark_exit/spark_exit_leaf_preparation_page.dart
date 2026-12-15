import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/spark_exit/spark_exit_controller.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_leaf_picker.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_merge_card.dart";
import "package:flutter/material.dart";

class SparkExitLeafPreparationPage extends StatelessWidget {
  const SparkExitLeafPreparationPage({required this.controller, super.key});

  final SparkExitController controller;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ModalTopBar(
        testId: "spark_exit_leaf_preparation_page_top_bar",
        title: S.of(context).spark_exit_leaf_preparation,
        leadingIcon: const Icon(Icons.arrow_back_ios_new),
        leadingSemanticLabel: S.of(context).seed_alert_back,
        onLeadingPressed: Navigator.of(context).pop,
      ),
      Expanded(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final fullQuote = controller.fullQuote;
            final beforeMerge = controller.beforeMerge;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: SafeArea(
                top: false,
                child: Column(
                  spacing: 16,
                  children: [
                    if (beforeMerge != null)
                      SparkExitMergeCard(
                        status: controller.mergeStatus,
                        before: beforeMerge.quote,
                        after: controller.afterMerge,
                        feeRate: beforeMerge.feeRate,
                        onMerge: () {},
                      )
                    else if (controller.canOfferMerge)
                      SparkExitMergeCard(
                        status: controller.mergeStatus,
                        before: fullQuote!,
                        after: null,
                        feeRate: controller.feeRate(),
                        onMerge: controller.merge,
                      ),
                    if (!controller.isMerging && fullQuote != null)
                      SparkExitLeafPicker(
                        leaves: controller.availableLeaves,
                        selectedLeafIds: controller.selectedLeafIds,
                        skipped: fullQuote.skipped,
                        onLeafToggled: controller.toggleLeaf,
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}
