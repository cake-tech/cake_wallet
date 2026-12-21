import "package:cake_wallet/entities/nft_asset.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/nft_grid_tile.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/view_model/dashboard/nft_view_model.dart';
import "package:mobx/mobx.dart";

class NFTListingPage extends StatefulWidget {
  final NFTViewModel nftViewModel;

  const NFTListingPage({super.key, required this.nftViewModel});

  @override
  State<NFTListingPage> createState() => _NFTListingPageState();
}

class _NFTListingPageState extends State<NFTListingPage> {
  late final ReactionDisposer _walletDisposer;
  bool _showHiddenNFTs = false;

  @override
  void initState() {
    super.initState();

    _walletDisposer = reaction(
      (_) => widget.nftViewModel.appStore.wallet,
      (_) {
        widget.nftViewModel.onWalletChanged();
        setState(() => _showHiddenNFTs = false);
      },
    );

    fetchNFTsForWallet();
  }

  @override
  void dispose() {
    _walletDisposer();
    super.dispose();
  }

  Future<void> fetchNFTsForWallet() async {
    await widget.nftViewModel.getNFTAssetByWallet();
  }

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
        child: Observer(
          builder: (context) => Column(
            children: [
              const SizedBox(height: 16),
              if (widget.nftViewModel.isLoading || widget.nftViewModel.nfts.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 18, right: 18, bottom: 16),
                  child: _buildImportButton(context),
                ),
              if (widget.nftViewModel.unresolvedNFTCount > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
                  child: Text(
                    S.current.nft_some_not_loaded,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              if (widget.nftViewModel.isLoading)
                Center(
                  child: CircularProgressIndicator(
                    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                )
              else
                _buildNFTSections(context)
            ],
          ),
        ),
      );

  Widget _buildImportButton(BuildContext context) => PrimaryButton(
        text: S.current.import,
        color: Theme.of(context).colorScheme.surfaceContainer,
        textColor: Theme.of(context).colorScheme.onSecondaryContainer,
        onPressed: () => Navigator.pushNamed(
          context,
          Routes.importNFTPage,
          arguments: widget.nftViewModel,
        ),
      );

  Widget _buildNFTSections(BuildContext context) {
    final nftViewModel = widget.nftViewModel;
    final colorScheme = Theme.of(context).colorScheme;
    final visible = <NFTAsset>[];
    final hidden = <NFTAsset>[];

    for (final nft in nftViewModel.nfts) {
      (nftViewModel.isHidden(nft) ? hidden : visible).add(nft);
    }

    if (visible.isEmpty && hidden.isEmpty) {
      return Center(
        child: Text(
          S.current.noNFTYet,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(left: 18, right: 18, bottom: 64),
      child: Column(
        spacing: 25,
        children: [
          if (visible.isNotEmpty) _buildGrid(visible, isHidden: false),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              _buildImportButton(context),
              if (hidden.isNotEmpty) ...[
                NewPrimaryButton(
                  onPressed: () => setState(() => _showHiddenNFTs = !_showHiddenNFTs),
                  text: _showHiddenNFTs
                      ? S.current.nft_hide_items_below
                      : S.current.nft_show_hidden_items,
                  color: _showHiddenNFTs ? colorScheme.primary : colorScheme.surfaceContainer,
                  textColor: _showHiddenNFTs ? colorScheme.onPrimary : colorScheme.primary,
                  image: _showHiddenNFTs
                      ? null
                      : CakeImageWidget(
                          imageUrl: "assets/new-ui/warning.svg",
                          width: 16,
                          height: 16,
                          color: colorScheme.primary,
                        ),
                ),
                if (_showHiddenNFTs) ...[
                  Text(
                    S.current.nft_hidden_note,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    S.current.nft_proceed_with_caution,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: context.customColors.warningOutlineColor,
                    ),
                  ),
                ],
              ],
            ],
          ),
          if (hidden.isNotEmpty && _showHiddenNFTs) _buildGrid(hidden, isHidden: true),
        ],
      ),
    );
  }

  Widget _buildGrid(List<NFTAsset> nfts, {required bool isHidden}) => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        crossAxisCount: 2,
        mainAxisSpacing: 20,
        crossAxisSpacing: 20,
        children: [
          for (final nft in nfts)
            NFTGridTile(
              nft: nft,
              isHidden: isHidden,
              isFlagged: widget.nftViewModel.isFlagged(nft),
              nftViewModel: widget.nftViewModel,
            ),
        ],
      );
}
