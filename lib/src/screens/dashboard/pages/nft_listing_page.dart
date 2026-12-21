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
  Widget build(BuildContext context) => Observer(
        builder: (context) => SliverMainAxisGroup(
          slivers: [
            if (widget.nftViewModel.isLoading || widget.nftViewModel.nfts.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                  child: _buildImportButton(context),
                ),
              ),
            if (widget.nftViewModel.isLoading)
              SliverToBoxAdapter(
                child: Center(
                  child: CircularProgressIndicator(
                    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              )
            else
              _buildNFTSections(context)
          ],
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
      return SliverToBoxAdapter(
        child: Center(
          child: Text(
            S.current.noNFTYet,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      );
    }

    const gap = SliverToBoxAdapter(child: SizedBox(height: 25));

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 64),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (visible.isNotEmpty) ...[_buildGrid(visible, isHidden: false), gap],
          SliverToBoxAdapter(
            child: Column(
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
          ),
          if (hidden.isNotEmpty && _showHiddenNFTs) ...[
            gap,
            _buildGrid(hidden, isHidden: true),
          ],
        ],
      ),
    );
  }

  Widget _buildGrid(List<NFTAsset> nfts, {required bool isHidden}) => SliverGrid.count(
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
