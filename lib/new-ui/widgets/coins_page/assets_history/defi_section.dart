import "package:cake_wallet/new-ui/widgets/everstake/everstake_defi_tile.dart";
import "package:cake_wallet/new-ui/widgets/morpho/morpho_defi_tile.dart";
import "package:flutter/material.dart";

class DefiSection extends StatelessWidget {
  const DefiSection({super.key});

  @override
  Widget build(BuildContext context) => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 18, 18, 64),
          child: Column(
            spacing: 12,
            children: [
              EverstakeDefiTile(),
              MorphoDefiTile(),
            ],
          ),
        ),
      );
}
