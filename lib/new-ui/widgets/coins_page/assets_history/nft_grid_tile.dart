import "dart:async";

import "package:cake_wallet/entities/nft_asset.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/nft_details_modal.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/nft_image.dart";
import "package:cake_wallet/view_model/dashboard/nft_view_model.dart";
import "package:flutter/material.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class NFTGridTile extends StatelessWidget {
  const NFTGridTile({
    required this.nft,
    required this.isHidden,
    required this.isFlagged,
    required this.nftViewModel,
    super.key,
  });

  final NFTAsset nft;
  final bool isHidden;
  final bool isFlagged;
  final NFTViewModel nftViewModel;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          button: true,
          label: nft.displayName,
          child: GestureDetector(
            onTap: () {
              unawaited(nftViewModel.loadDescription(nft));

              showMaterialModalBottomSheet<void>(
                backgroundColor: Colors.transparent,
                context: context,
                builder: (context) => FractionallySizedBox(
                  heightFactor: 0.9,
                  child: NFTDetailsModal(nft: nft, nftViewModel: nftViewModel),
                ),
              );
            },
            child: NFTImage(
              imageUrl: nft.imageUrl,
              isHidden: isHidden,
              isFlagged: isFlagged,
              borderRadius: 24,
              badgeIconSize: 24,
            ),
          ),
        ),
      );
}
