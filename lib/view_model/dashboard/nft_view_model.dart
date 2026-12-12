import "dart:async";

import "package:cake_wallet/core/nft_service.dart";
import "package:cake_wallet/entities/nft_asset.dart";
import "package:cake_wallet/entities/saved_nfts.dart";
import 'package:cake_wallet/entities/solana_nft_asset_model.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import "package:cake_wallet/solana/solana.dart";
import 'package:cake_wallet/src/screens/wallet_connect/services/bottom_sheet_service.dart';
import 'package:cake_wallet/src/screens/wallet_connect/widgets/bottom_sheet/bottom_sheet_message_display_widget.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/utils/debounce.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/imported_nft.dart";
import "package:cw_core/nft_visibility.dart";
import "package:cw_core/utils/ipfs_url.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import 'package:cw_core/wallet_type.dart';
import 'package:mobx/mobx.dart';

import 'package:cake_wallet/entities/wallet_nft_response.dart';
import 'package:cake_wallet/store/app_store.dart';

part 'nft_view_model.g.dart';

class NFTMetadataException extends CakeException {
  NFTMetadataException(super.message);
}

class NFTViewModel = NFTViewModelBase with _$NFTViewModel;

abstract class NFTViewModelBase with Store {
  NFTViewModelBase(this.appStore, this.bottomSheetService)
      : isLoading = false,
        isImportNFTLoading = false,
        nftAssetByWalletModels = ObservableList(),
        solanaNftAssetModels = ObservableList(),
        _hiddenByIdentifier = ObservableMap(),
        _flaggedIdentifiers = ObservableSet(),
        _descriptionByMint = ObservableMap() {
    if (isEVMCompatibleChain(appStore.wallet!.type)) {
      reaction((_) {
        final wallet = appStore.wallet;
        if (wallet != null) return wallet.chainId;

        return null;
      }, (_) => _fetchDebounce.run(() => getNFTAssetByWallet()));
    }
  }

  final AppStore appStore;
  bool _nftErrorPopupShown = false;
  final BottomSheetService bottomSheetService;
  final Debounce _fetchDebounce = Debounce(const Duration(milliseconds: 500));

  Future<void> _lastFetch = Future.value();
  String? _loadedWalletAddress;
  Completer<void>? _queuedFetch;

  final SavedNFTs _savedNFTs = SavedNFTs();
  final NFTService _nftService = NFTService();
  int _currentRefreshId = 0;

  static const _maxIndexerPages = 3; // same limit as for tokens
  static const _runDeadline = Duration(minutes: 2);

  @observable
  bool isLoading;

  @observable
  bool isImportNFTLoading;

  ObservableList<NFTAssetModel> nftAssetByWalletModels;

  ObservableList<SolanaNFTAssetModel> solanaNftAssetModels;

  final ObservableMap<String, bool> _hiddenByIdentifier;

  final ObservableSet<String> _flaggedIdentifiers;

  final ObservableMap<String, String?> _descriptionByMint;

  bool get isSolanaWallet => appStore.wallet?.type == WalletType.solana;

  String? get currentWalletName => appStore.wallet?.name;

  List<NFTAsset> get nfts => isSolanaWallet ? solanaNftAssetModels : nftAssetByWalletModels;

  bool isHidden(NFTAsset nft) => _hiddenByIdentifier[nft.identifier] ?? isFlagged(nft);

  // A saved hide or show replaces the automatic flag
  bool isFlagged(NFTAsset nft) =>
      !_hiddenByIdentifier.containsKey(nft.identifier) &&
      _flaggedIdentifiers.contains(nft.identifier);

  String? descriptionOf(NFTAsset nft) => nft.description ?? _descriptionByMint[nft.identifier];

  @action
  void onWalletChanged() {
    nftAssetByWalletModels.clear();
    solanaNftAssetModels.clear();
    _hiddenByIdentifier.clear();
    _flaggedIdentifiers.clear();
    _nftErrorPopupShown = false;
    _fetchDebounce.run(getNFTAssetByWallet);
  }

  @action
  Future<void> getNFTAssetByWallet() {
    final queued = _queuedFetch;

    if (queued != null) {
      return queued.future;
    }

    final done = Completer<void>();
    _queuedFetch = done;

    final waitFor = _lastFetch;
    _lastFetch = done.future;

    unawaited(_fetchAfterPreviousRun(waitFor, done));

    return done.future;
  }

  Future<void> _fetchAfterPreviousRun(Future<void> waitFor, Completer<void> done) async {
    await waitFor;

    if (identical(_queuedFetch, done)) {
      _queuedFetch = null;
    }

    try {
      final wallet = appStore.wallet!;

      if (!isNFTACtivatedChain(wallet.type, chainId: wallet.chainId)) {
        return;
      }

      final walletAddress = wallet.walletInfo.address;
      final chainName = getChainNameBasedOnWalletType(wallet.type, chainId: wallet.chainId);
      isLoading = true;

      final refreshId = ++_currentRefreshId;

      if (isSolanaWallet) {
        await _getSolanaNFTAssets(wallet, walletAddress, chainName, refreshId)
            .timeout(_runDeadline);
      } else {
        await _getEvmNFTAssets(wallet.name, walletAddress, chainName, refreshId);
      }

      _nftErrorPopupShown = false;
    } catch (e) {
      printV("Fetching wallet NFTs failed: ${e.toString()}");
      if (!_nftErrorPopupShown) {
        _nftErrorPopupShown = true;
        bottomSheetService.queueBottomSheet(
          isModalDismissible: true,
          widget: BottomSheetMessageDisplayWidget(
            message: S.current.moralis_nft_error,
          ),
        );
      }
    } finally {
      isLoading = false;
      done.complete();
    }
  }

  Future<void> _getEvmNFTAssets(
    String walletName,
    String walletAddress,
    String chainName,
    int refreshId,
  ) async {
    final assets = <NFTAssetModel>[];
    (Object, StackTrace)? indexerFailure;
    try {
      var pageCount = 0;
      String? cursor;
      do {
        final page = await _nftService.fetchEvmAssetsByPage(
          walletAddress,
          chainName,
          cursor: cursor,
        );
        assets.addAll(page.result ?? []);
        pageCount++;
        cursor = (page.cursor?.isNotEmpty ?? false) && pageCount < _maxIndexerPages
            ? page.cursor
            : null;
      } while (cursor != null);
    } catch (e, st) {
      indexerFailure = (e, st);
    }

    final saved = await _savedNFTs.evmNFTs(walletName, chainName);
    final hidden = await _savedVisibility(walletName, chainName);

    if (appStore.wallet?.walletInfo.address != walletAddress || refreshId != _currentRefreshId) {
      return;
    }

    final listed = assets.map((asset) => asset.identifier).toSet();
    final imported = saved.map((asset) => asset.identifier).toSet();

    nftAssetByWalletModels.clear();
    nftAssetByWalletModels.addAll(assets);
    nftAssetByWalletModels.addAll(saved.where((asset) => !listed.contains(asset.identifier)));
    _hiddenByIdentifier.clear();
    _hiddenByIdentifier.addAll(hidden);
    _flaggedIdentifiers.clear();
    _flaggedIdentifiers.addAll(
      assets
          .where(
            (asset) =>
                !imported.contains(asset.identifier) && _nftService.shouldFlag(asset, chainName),
          )
          .map((asset) => asset.identifier)
          .whereType<String>(),
    );

    if (indexerFailure != null) {
      Error.throwWithStackTrace(indexerFailure.$1, indexerFailure.$2);
    }
  }

  Future<void> _getSolanaNFTAssets(
    WalletBase wallet,
    String walletAddress,
    String chainName,
    int refreshId,
  ) async {
    var indexedAssets = const <SolanaNFTAssetModel>[];
    (Object, StackTrace)? indexerFailure;

    try {
      indexedAssets = await _nftService.fetchSolanaAssets(walletAddress, chainName);
    } catch (e, st) {
      indexerFailure = (e, st);
    }

    final heldMints = await _fetchMintsHeldOnChain(wallet);
    final importedAssets = await _savedNFTs.solanaNFTs(wallet.name);
    final assets = indexedAssets.where((asset) => !importedAssets.containsKey(asset.mint)).toList();

    for (final asset in assets) {
      asset.isOwned = heldMints?.contains(asset.mint);
    }

    final imported = await _loadImportedAssets(
      wallet: wallet,
      chainName: chainName,
      heldMints: heldMints,
      importedAssets: importedAssets,
    );
    assets.addAll(imported);

    final hidden = await _savedVisibility(wallet.name, ImportedNFT.solanaChain);

    if (appStore.wallet?.walletInfo.address != walletAddress || refreshId != _currentRefreshId) {
      return;
    }

    if (indexerFailure != null && _loadedWalletAddress == walletAddress) {
      assets.insertAll(
        0,
        solanaNftAssetModels.where((asset) => !importedAssets.containsKey(asset.mint)),
      );
    }

    final flagged = assets
        .where((asset) => asset.possibleSpam && !importedAssets.containsKey(asset.mint))
        .map((asset) => asset.mint)
        .whereType<String>()
        .toSet();

    solanaNftAssetModels.clear();
    solanaNftAssetModels.addAll(assets);
    _hiddenByIdentifier.clear();
    _hiddenByIdentifier.addAll(hidden);
    _flaggedIdentifiers.clear();
    _flaggedIdentifiers.addAll(flagged);
    _loadedWalletAddress = walletAddress;

    if (heldMints != null) {
      await _savedNFTs.refreshSolana(wallet.name, imported);
    }

    if (indexerFailure != null) {
      Error.throwWithStackTrace(indexerFailure.$1, indexerFailure.$2);
    }
  }

  Future<Set<String>?> _fetchMintsHeldOnChain(WalletBase wallet) async {
    try {
      return await solana!.getHeldTokenMints(wallet);
    } catch (e) {
      printV("Could not fetch held token mints: ${e.toString()}");
      return null;
    }
  }

  Future<List<SolanaNFTAssetModel>> _loadImportedAssets({
    required WalletBase wallet,
    required String chainName,
    required Set<String>? heldMints,
    required Map<String, SolanaNFTAssetModel> importedAssets,
  }) async {
    const batchSize = 5;
    final entries = importedAssets.entries.toList();
    final assets = <SolanaNFTAssetModel>[];

    for (var i = 0; i < entries.length; i += batchSize) {
      assets.addAll(
        await Future.wait(
          entries.skip(i).take(batchSize).map((entry) async {
            final mint = entry.key;
            final cached = entry.value;
            SolanaNFTAssetModel asset;

            try {
              asset = await getSolanaNFTDetails(wallet, mint, chainName);
            } catch (e) {
              printV("Failed to load NFT $mint: ${e.toString()}");
              asset = cached;
            }

            asset.isOwned = heldMints?.contains(mint) ?? cached.isOwned;
            return asset;
          }),
        ),
      );
    }

    return assets;
  }

  Future<SolanaNFTAssetModel> getSolanaNFTDetails(
    WalletBase wallet,
    String address,
    String chainName,
  ) async {
    SolanaNFTAssetModel? asset;

    try {
      asset = await _nftService.fetchSolanaAsset(address, chainName);
      asset.address = address;
      asset.mint = address;
    } catch (e) {
      printV("Moralis NFT metadata failed for $address: ${e.toString()}");
    }

    if (asset != null && (asset.imageOriginalUrl?.isNotEmpty ?? false)) {
      return asset;
    }

    // fallback for when moralis is unavailable, we still get the core details for that nft onchain
    final onChainData = await solana!.getNFTOnChainMetadata(wallet, address);

    if (asset != null) {
      if (onChainData != null) {
        asset.imageOriginalUrl = tryNormalizeIpfsUrl(onChainData.imageUrl);
      }

      return asset;
    }

    if (onChainData == null) {
      throw NFTMetadataException("Could not load NFT metadata for $address");
    }

    return SolanaNFTAssetModel(
      address: address,
      mint: address,
      standard: "metaplex",
      name: onChainData.name,
      symbol: onChainData.symbol,
      imageOriginalUrl: onChainData.imageUrl,
      metadataOriginalUrl: onChainData.metadataUri,
    );
  }

  Future<void> loadDescription(NFTAsset nft) async {
    final mint = nft.identifier;

    if (nft is! SolanaNFTAssetModel ||
        nft.description != null ||
        mint == null ||
        _descriptionByMint.containsKey(mint)) {
      return;
    }

    _descriptionByMint[mint] = null;

    try {
      final wallet = appStore.wallet!;
      final chainName = getChainNameBasedOnWalletType(wallet.type, chainId: wallet.chainId);

      _descriptionByMint[mint] = (await _nftService.fetchSolanaAsset(mint, chainName)).description;
    } catch (e) {
      _descriptionByMint.remove(mint);
      printV("Loading the description of NFT $mint failed: ${e.toString()}");
    }
  }

  // Read after the fetch, so a hide or show saved during it is not lost.
  Future<Map<String, bool>> _savedVisibility(String walletName, String chain) async => {
        for (final row in await NFTVisibility.getAllForWallet(walletName, chain))
          row.identifier: row.hidden,
      };

  @action
  Future<void> setHidden(NFTAsset nft, {required bool hidden}) async {
    final wallet = appStore.wallet!;
    final identifier = nft.identifier!;

    await NFTVisibility(
      walletName: wallet.name,
      chain: isSolanaWallet
          ? ImportedNFT.solanaChain
          : getChainNameBasedOnWalletType(wallet.type, chainId: wallet.chainId),
      identifier: identifier,
      hidden: hidden,
    ).save();

    _hiddenByIdentifier[identifier] = hidden;
  }

  List<Uri> externalLinks(NFTAsset nft) {
    if (nft is! NFTAssetModel) {
      return [Uri.https("solscan.io", "/token/${nft.identifier}")];
    }

    final chainId = appStore.wallet!.chainId!;
    final item = "${nft.tokenAddress}/${nft.tokenId}";

    return [
      Uri.parse("${evm!.getExplorerUrlForChainId(chainId)}/nft/$item"),
      if (chainId == 1) Uri.https("opensea.io", "/item/ethereum/$item"),
    ];
  }

  @action
  Future<void> onNFTSent(String walletName, String mint) async {
    await _savedNFTs.removeSolana(walletName, mint);
    await NFTVisibility.deleteOne(walletName, ImportedNFT.solanaChain, mint);

    if (appStore.wallet?.name == walletName) {
      solanaNftAssetModels.removeWhere((asset) => asset.mint == mint);
      _hiddenByIdentifier.remove(mint);
      _flaggedIdentifiers.remove(mint);
    }
  }

  Future<void> _importEvmNFT(
    String walletName,
    String tokenAddress,
    String? tokenId,
    String chainName,
  ) async {
    final asset = await _nftService.fetchEvmAsset(tokenAddress, tokenId, chainName);

    nftAssetByWalletModels.add(asset);
    _flaggedIdentifiers.remove(asset.identifier);

    await _savedNFTs.addEvm(walletName, chainName, asset);
  }

  @action
  Future<void> importNFT(String tokenAddress, String? tokenId) async {
    final wallet = appStore.wallet!;
    int? chainId;
    if (isEVMCompatibleChain(wallet.type)) {
      chainId = evm!.getSelectedChainId(wallet);
    }
    final chainName = getChainNameBasedOnWalletType(wallet.type, chainId: chainId);
    try {
      isImportNFTLoading = true;

      if (isSolanaWallet) {
        final result = await getSolanaNFTDetails(wallet, tokenAddress, chainName);

        try {
          result.isOwned = (await solana!.getHeldTokenMints(wallet)).contains(result.mint);
        } catch (e) {
          printV("Could not check NFT ownership: ${e.toString()}");
        }

        solanaNftAssetModels.removeWhere((asset) => asset.mint == result.mint);
        solanaNftAssetModels.add(result);
        _flaggedIdentifiers.remove(result.mint);

        await _savedNFTs.addSolana(wallet.name, result);
      } else {
        await _importEvmNFT(wallet.name, tokenAddress, tokenId, chainName);
      }
    } catch (e) {
      printV("Importing NFT $tokenAddress failed: ${e.toString()}");
      bottomSheetService.queueBottomSheet(
        isModalDismissible: true,
        widget: BottomSheetMessageDisplayWidget(
          message: S.current.nft_import_failed,
        ),
      );
    } finally {
      isImportNFTLoading = false;
    }
  }
}
