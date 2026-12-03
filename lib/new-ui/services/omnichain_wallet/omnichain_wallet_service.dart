import "package:cake_wallet/core/new_wallet_arguments.dart";
import "package:cake_wallet/core/wallet_loading_service.dart";
import "package:cake_wallet/entities/seed_type.dart";
import "package:cake_wallet/core/services/wallet_group_service.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_create_group_request.dart";
import "package:cake_wallet/new-ui/utils/omnichain_compatibility.dart";
import "package:cake_wallet/src/widgets/seed_language_picker.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/view_model/wallet_new_vm.dart";
import "package:cake_wallet/zcash/zcash_network_type.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:uuid/uuid.dart";

class OmniChainWalletCreationService {
  OmniChainWalletCreationService({
    required this.walletNewVMBuilder,
    required this.walletManager,
    required this.appStore,
    required this.walletLoadingService,
  });

  final WalletNewVM Function(NewWalletArguments) walletNewVMBuilder;
  final WalletGroupService walletManager;
  final AppStore appStore;
  final WalletLoadingService walletLoadingService;

  static const defaultMoneroOptions = [defaultSeedLanguage, MoneroSeedType.bip39];

  String? _lastGroupPassphrase;

  Future<bool> walletGroupNameExists(String name) => walletManager.groupNameExists(name);

  Future<void> setGroupIdForWalletInfo(WalletInfo walletInfo, String groupId) =>
      walletManager.setGroupIdForWalletInfo(walletInfo, groupId);

  Future<List<WalletInfo>> getCurrentWalletGroupWallets() async {
    final currentWalletInfo = appStore.wallet?.walletInfo;
    if (currentWalletInfo == null) return [];

    await walletManager.updateWalletGroups();

    final groupKey = walletManager.resolveGroupKey(currentWalletInfo);

    return walletManager.getWalletsInGroup(groupKey);
  }

  /// From the last group refresh (e.g. [getCurrentWalletGroupWallets]). For UI gating only;
  /// the actions below re-check against the DB.
  bool currentGroupCanManageNetworks() {
    final currentWalletInfo = appStore.wallet?.walletInfo;
    if (currentWalletInfo == null) return false;
    final groupKey = walletManager.resolveGroupKey(currentWalletInfo);
    return walletManager.getGroup(groupKey)?.canManageNetworks ?? false;
  }

  /// Throws [GroupNotOmnichainCompatibleException] unless the group's wallets, read fresh
  /// from the DB, may get networks derived from their seed.
  Future<void> _ensureGroupCanManageNetworks(String groupKey) async {
    final wallets = (await WalletInfo.getAll())
        .where((w) => walletManager.resolveGroupKey(w) == groupKey)
        .toList();
    if (!await isOmnichainCompatibleGroup(wallets)) {
      throw GroupNotOmnichainCompatibleException(groupKey);
    }
  }

  String _memberWalletName(WalletType type, String groupId) =>
      "${walletTypeToDisplayName(type)} ($groupId)";

  Future<void> createGroup({required OmniChainCreateGroupRequest request}) async {
    try {
      final primaryType = request.primaryType;
      final types = <WalletType>{primaryType, ...request.selectedTypes}.toSet();
      final groupName = request.groupName;
      final mnemonic = request.mnemonic;
      final walletIcon = request.walletIcon;

      if (types.isEmpty) throw "No wallet types provided.";
      if (groupName.isEmpty) throw "No wallet name provided.";

      dynamic options;

      final seedType = request.seedType;

      // default options for monero
      if (primaryType == WalletType.monero) {
        options = [
          defaultSeedLanguage,
          seedType is MoneroSeedType ? seedType : MoneroSeedType.bip39,
        ];
      }

      final groupId = const Uuid().v4();
      await walletManager.createWalletGroup(groupId);

      await _createSingleWallet(
        type: primaryType,
        groupId: groupId,
        isChildWallet: false,
        mnemonic: mnemonic,
        options: options,
        makeCurrent: true,
        isGroupCreationDeferred: true,
        useTestnet: request.useTestnet,
        zcashNetwork: request.zcashNetwork,
        passphrase: request.passphrase,
        bitcoinSeedType: seedType is BitcoinSeedType ? seedType : BitcoinSeedType.bip39,
        nanoSeedType: seedType is NanoSeedType ? seedType : NanoSeedType.bip39,
      );

      final wallet = appStore.wallet;
      if (wallet == null) {
        throw Exception("First wallet was not set as current.");
      }

      await walletManager.setGroupIdForWalletInfo(wallet.walletInfo, groupId);
      await walletManager.setGroupName(groupId, groupName);
      if (walletIcon != null) {
        await walletManager.setGroupIcon(groupId, walletIcon);
      }

      String? sharedMnemonic = mnemonic;
      sharedMnemonic ??= wallet.seed;
      if (sharedMnemonic == null || sharedMnemonic.isEmpty) {
        throw Exception("Failed to resolve mnemonic (shared) for group.");
      }

      // Remember the passphrase for this session so that activating one of
      // the group's other networks later reuses the same BIP39 passphrase.
      _lastGroupPassphrase = request.passphrase;

      final restTypesRaw = types.where((type) => type != primaryType).toList();

      // The other networks get derived from the primary wallet's seed. If seed settings gave
      // it a non-BIP39 seed (Electrum BTC/LTC, Nano-standard), keep the group single-type.
      if (restTypesRaw.isNotEmpty && !await isOmnichainCompatible(wallet.walletInfo)) {
        printV("createGroup: ${primaryType.name} seed is not omnichain compatible, "
            "skipping ${restTypesRaw.length} other networks");
        restTypesRaw.clear();
      }

      await _createWalletPlaceholders(
        groupId: groupId,
        restTypes: restTypesRaw,
      );
    } catch (e) {
      throw Exception('Failed to create wallet group: ${e.toString()}');
    }
  }

  Future<void> activatePlaceholderWallet(WalletInfo walletInfo) async {
    if (walletInfo.isReady) {
      final wallet = await walletLoadingService.load(walletInfo);

      await appStore.changeCurrentWallet(wallet);
      await walletManager.updateWalletGroups();
      return;
    }

    final currentWallet = appStore.wallet;
    if (currentWallet == null) {
      throw Exception('Current wallet is null');
    }

    // Deriving a new network from the current wallet's seed: the placeholder's group must
    // allow it, and the seed's source wallet must pass the rule itself.
    final groupKey = walletManager.resolveGroupKey(walletInfo);
    await _ensureGroupCanManageNetworks(groupKey);
    if (!await isOmnichainCompatible(currentWallet.walletInfo)) {
      throw GroupNotOmnichainCompatibleException(groupKey);
    }

    final mnemonic = currentWallet.seed;
    if (mnemonic == null || mnemonic.isEmpty) {
      throw Exception('Failed to resolve shared mnemonic');
    }

    dynamic options;
    if (walletInfo.type == WalletType.monero) {
      options = defaultMoneroOptions;
    }

    await _createSingleWallet(
      type: walletInfo.type,
      groupId: walletInfo.groupId,
      isChildWallet: true,
      mnemonic: mnemonic,
      options: options,
      makeCurrent: true,
      isGroupCreationDeferred: true,
      passphrase: _lastGroupPassphrase ?? currentWallet.passphrase,
      walletInfoIdOverride: walletInfo.internalId,
    );

    await walletManager.updateWalletGroups();
  }

  Future<void> addNetworksToCurrentGroup(Set<WalletType> types) async {
    final currentInfo = appStore.wallet?.walletInfo;
    if (currentInfo == null) throw Exception('No current wallet');

    final groupKey = walletManager.resolveGroupKey(currentInfo);
    await _ensureGroupCanManageNetworks(groupKey);
    final groupName = walletManager.getGroupName(currentInfo) ?? '';

    // existing group types (incl. the current wallet)
    final existing = (await getCurrentWalletGroupWallets()).map((w) => w.type).toSet();
    final newTypes = types.difference(existing).toList();
    if (newTypes.isEmpty) return;

    await _createWalletPlaceholders(
      groupId: groupKey,
      restTypes: newTypes,
    );
    await walletManager.updateWalletGroups();
  }

  Future<void> _createSingleWallet({
    required WalletType type,
    required bool isChildWallet,
    required String? mnemonic,
    required dynamic options,
    required bool makeCurrent,
    required bool isGroupCreationDeferred,
    bool useTestnet = false,
    int zcashNetwork = ZcashNetworkType.mainnet,
    String? passphrase,
    int? walletInfoIdOverride,
    String? groupId,
    BitcoinSeedType bitcoinSeedType = BitcoinSeedType.bip39,
    NanoSeedType nanoSeedType = NanoSeedType.bip39,
  }) async {
    final newArgs =
    NewWalletArguments(type: type, mnemonic: mnemonic, isChildWallet: isChildWallet);

    final walletNewVM = walletNewVMBuilder(newArgs);
    walletNewVM.name =
    groupId != null ? _memberWalletName(type, groupId) : walletTypeToDisplayName(type);
    walletNewVM.toggleUseTestnet(useTestnet);
    walletNewVM.setZcashNetwork(zcashNetwork);
    walletNewVM.seedSettingsViewModel.setPassphrase(passphrase);
    walletNewVM.seedSettingsViewModel.setBitcoinSeedType(bitcoinSeedType);
    walletNewVM.seedSettingsViewModel.setNanoSeedType(nanoSeedType);
    await walletNewVM.create(
      options: options,
      makeCurrent: makeCurrent,
      isGroupCreationDeferred: isGroupCreationDeferred,
      walletInfoIdOverride: walletInfoIdOverride,
      groupId: groupId,
    );
  }

  Future<void> _createWalletPlaceholders({
    required String groupId,
    required List<WalletType> restTypes,
  }) async {
    for (final type in restTypes) {
      final id = const Uuid().v4();


      final info = WalletInfo.external(
        id: id,
        name: _memberWalletName(type, groupId),
        type: type,
        isRecovery: false,
        restoreHeight: 0,
        date: DateTime.now(),
        path: "",
        dirPath: "",
        address: "",
        showIntroCakePayCard: false,
        derivationInfoId: null,
        hardwareWalletType: null,
        hashedWalletIdentifier: groupId,
        isReady: false,
      );

      info.groupId = groupId;

      await info.save();
    }
  }
}