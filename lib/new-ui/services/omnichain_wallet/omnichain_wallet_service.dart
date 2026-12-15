import "dart:async";
import "dart:collection";

import "package:cake_wallet/core/execution_state.dart";
import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/core/new_wallet_arguments.dart";
import "package:cake_wallet/core/services/wallet_group_service.dart";
import "package:cake_wallet/core/wallet_loading_service.dart";
import "package:cake_wallet/entities/preferences_key.dart";
import "package:cake_wallet/entities/seed_type.dart";
import "package:cake_wallet/entities/wallet_display_name.dart";
import "package:cake_wallet/monero/monero.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_create_group_request.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_creation_record.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_network_status.dart";
import "package:cake_wallet/new-ui/services/omnichain_wallet/omnichain_batch_rollback.dart";
import "package:cake_wallet/new-ui/utils/omnichain_compatibility.dart";
import "package:cake_wallet/reactions/wallet_utils.dart";
import "package:cake_wallet/src/widgets/seed_language_picker.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/view_model/wallet_new_vm.dart";
import "package:cake_wallet/wallet_types.g.dart";
import "package:cake_wallet/zcash/zcash_network_type.dart";
import "package:cw_core/enumerable_item.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:mobx/mobx.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:uuid/uuid.dart";

class _QueuedNetwork {
  const _QueuedNetwork({required this.groupId, required this.walletId, required this.type});

  final String groupId;
  final String walletId;
  final WalletType type;
}

class OmniChainWalletCreationService {
  OmniChainWalletCreationService({
    required this.walletNewVMBuilder,
    required this.walletManager,
    required this.appStore,
    required this.walletLoadingService,
    required this.keyService,
    required this.sharedPreferences,
    required this.walletDisplayNames,
  });

  final WalletNewVM Function(NewWalletArguments) walletNewVMBuilder;
  final WalletGroupService walletManager;
  final AppStore appStore;
  final WalletLoadingService walletLoadingService;
  final KeyService keyService;
  final SharedPreferences sharedPreferences;
  final WalletDisplayNames walletDisplayNames;

  static const defaultMoneroOptions = [defaultSeedLanguage, MoneroSeedType.bip39];

  static const _backgroundStartDelay = Duration(seconds: 1);

  final Queue<_QueuedNetwork> _queue = Queue();
  final Map<String, Map<WalletType, OmniChainNetworkStatus>> _statuses = {};
  final List<OmniChainNetworkFailure> _failures = [];
  final StreamController<void> _changes = StreamController<void>.broadcast();

  OmniChainCreationRecord? _record;
  bool _isQueueRunning = false;
  Future<void> _lockTail = Future.value();

  Stream<void> get changes => _changes.stream;

  Map<WalletType, OmniChainNetworkStatus> statusesFor(String groupId) =>
      Map.unmodifiable(_statuses[groupId] ?? const {});

  List<OmniChainNetworkFailure> takeFailures(String groupId) {
    final taken = _failures.where((failure) => failure.groupId == groupId).toList();
    _failures.removeWhere((failure) => failure.groupId == groupId);
    return taken;
  }

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final previous = _lockTail;
    _lockTail = completer.future.then((_) {}, onError: (_) {});
    previous.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, s) {
        completer.completeError(e, s);
      }
    });
    return completer.future;
  }

  void _setStatus(String groupId, WalletType type, OmniChainNetworkStatus? status) {
    final statuses = _statuses.putIfAbsent(groupId, () => {});
    if (status == null) {
      statuses.remove(type);
      if (statuses.isEmpty) _statuses.remove(groupId);
    } else {
      statuses[type] = status;
    }
    _changes.add(null);
  }

  static List<WalletType> get supportedNetworks =>
      availableWalletTypes.where(isBIP39Wallet).toList();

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

  List<WalletType> networksAvailableToAdd(Iterable<WalletType> groupNetworks) {
    final existing = groupNetworks.toSet();
    return supportedNetworks.where((type) => !existing.contains(type)).toList();
  }

  Future<void> openWallet(WalletInfo walletInfo) async {
    final wallet = await walletLoadingService.load(walletInfo);
    await appStore.changeCurrentWallet(wallet);
    await walletManager.updateWalletGroups();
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

  static bool _isOmnichainSeedType(EnumerableItem<int>? seedType) => switch (seedType) {
        MoneroSeedType seedType => seedType == MoneroSeedType.bip39,
        BitcoinSeedType seedType => seedType == BitcoinSeedType.bip39,
        NanoSeedType seedType => seedType == NanoSeedType.bip39,
        _ => true,
      };

  static List<Object>? _moneroOptions(WalletType type, EnumerableItem<int>? seedType) =>
      type == .monero
          ? [defaultSeedLanguage, seedType is MoneroSeedType ? seedType : MoneroSeedType.bip39]
          : null;

  Future<void> createGroup({required OmniChainCreateGroupRequest request}) async {
    final primaryType = request.primaryType;
    final types = [
      primaryType,
      ...request.selectedTypes.where((type) => type != primaryType),
    ];
    final groupName = request.groupName.trim();
    final seedType = request.seedType;

    if (groupName.isEmpty) throw Exception("No wallet name provided.");
    if (_record != null) throw Exception("Another wallet is still being set up.");

    if (types.length == 1 && !_isOmnichainSeedType(seedType)) {
      await _synchronized(() => _createStandaloneWallet(request));
      return;
    }

    final groupId = const Uuid().v4();
    final previousWalletInfo = appStore.wallet?.walletInfo;
    final primaryId = const Uuid().v4();

    var record = OmniChainCreationRecord(
      groupId: groupId,
      isNewGroup: true,
      primaryId: primaryId,
      wallets: [
        OmniChainCreationRecordWallet(id: primaryId, type: primaryType, status: .creating),
        for (final type in types.skip(1))
          OmniChainCreationRecordWallet(id: const Uuid().v4(), type: type),
      ],
    );

    await _synchronized(() async {
      await record.save(sharedPreferences);

      WalletBase? primaryWallet;
      try {
        await walletManager.createWalletGroup(
          groupId,
          name: groupName,
          icon: request.walletIcon,
        );

        primaryWallet = await _createWallet(
          type: primaryType,
          groupId: groupId,
          walletId: primaryId,
          isChildWallet: false,
          mnemonic: request.mnemonic,
          options: _moneroOptions(primaryType, seedType),
          makeCurrent: true,
          useTestnet: request.useTestnet,
          zcashNetwork: request.zcashNetwork,
          passphrase: request.passphrase,
          bitcoinSeedType: seedType is BitcoinSeedType ? seedType : .bip39,
          nanoSeedType: seedType is NanoSeedType ? seedType : .bip39,
        );

        if (types.length > 1 && !await isOmnichainCompatible(primaryWallet.walletInfo)) {
          throw GroupNotOmnichainCompatibleException(groupId);
        }

        record = record.withStatus(primaryId, .created);
        await record.save(sharedPreferences);
      } catch (e) {
        printV("OmniChain primary wallet failed: $e");
        try {
          await _restorePreviousWallet(previousWalletInfo);
        } catch (restoreError) {
          printV("OmniChain rollback: failed to restore the previous wallet: $restoreError");
        }
        await rollbackOmniChainBatch(
          record,
          keyService: keyService,
          openWallets: {if (primaryWallet != null) primaryId: primaryWallet},
        );
        await OmniChainCreationRecord.clear(sharedPreferences);
        await _refreshLists();
        rethrow;
      }
    });

    await _refreshLists();

    final rest = record.wallets.skip(1).toList();
    if (rest.isEmpty) {
      await OmniChainCreationRecord.clear(sharedPreferences);
      return;
    }

    _record = record;
    for (final entry in rest) {
      _enqueue(groupId, entry);
    }
    unawaited(_runQueue());
  }

  Future<void> addNetworkToCurrentGroup(WalletType type) async {
    final currentWallet = appStore.wallet;
    if (currentWallet == null) throw Exception("No current wallet");

    final currentInfo = currentWallet.walletInfo;
    final groupId = currentInfo.groupId;
    if (groupId == null || groupId.isEmpty) {
      throw Exception("The current wallet doesn't belong to a wallet group");
    }

    final activeRecord = _record;
    if (activeRecord != null && activeRecord.groupId != groupId) {
      throw Exception("Another wallet is still being set up.");
    }

    await _ensureGroupCanManageNetworks(groupId);
    if (!await isOmnichainCompatible(currentInfo)) {
      throw GroupNotOmnichainCompatibleException(groupId);
    }

    final existing = (await getCurrentWalletGroupWallets()).map((w) => w.type).toSet();
    if (existing.contains(type) || (_statuses[groupId]?.containsKey(type) ?? false)) return;

    final entry = OmniChainCreationRecordWallet(id: const Uuid().v4(), type: type);
    final record = (_record ??
            OmniChainCreationRecord(
              groupId: groupId,
              isNewGroup: false,
              primaryId: currentInfo.id,
              wallets: [
                OmniChainCreationRecordWallet(
                  id: currentInfo.id,
                  type: currentInfo.type,
                  status: .created,
                ),
              ],
            ))
        .withWallet(entry);

    _record = record;
    await record.save(sharedPreferences);

    _enqueue(groupId, entry);
    unawaited(_runQueue());
  }

  void _enqueue(String groupId, OmniChainCreationRecordWallet entry) {
    _queue.add(_QueuedNetwork(groupId: groupId, walletId: entry.id, type: entry.type));
    _setStatus(groupId, entry.type, .queued);
  }

  Future<void> _runQueue() async {
    if (_isQueueRunning) return;
    _isQueueRunning = true;

    try {
      await Future<void>.delayed(_backgroundStartDelay);

      while (_queue.isNotEmpty) {
        final job = _queue.removeFirst();
        await _synchronized(() => _runQueuedNetwork(job));
      }
    } finally {
      _isQueueRunning = false;
      _record = null;
      unawaited(OmniChainCreationRecord.clear(sharedPreferences));
    }
  }

  Future<void> _runQueuedNetwork(_QueuedNetwork job) async {
    final record = _record;
    if (record == null) return;

    _setStatus(job.groupId, job.type, .creating);
    _record = record.withStatus(job.walletId, .creating);
    await _record!.save(sharedPreferences);

    WalletBase? wallet;
    try {
      final (mnemonic, passphrase) = await _readPrimarySeed(record.primaryId);

      wallet = await _createWallet(
        type: job.type,
        groupId: job.groupId,
        walletId: job.walletId,
        isChildWallet: true,
        mnemonic: mnemonic,
        options: _moneroOptions(job.type, null),
        makeCurrent: false,
        passphrase: passphrase,
      );

      final created = wallet;
      wallet = null;
      await created.close(shouldCleanup: true);
      await _restoreActivePointers();

      _record = _record!.withStatus(job.walletId, .created);
      await _record!.save(sharedPreferences);
      await _refreshLists();
      _setStatus(job.groupId, job.type, null);
    } catch (e) {
      printV("OmniChain background wallet failed: $e");
      _record = _record?.withoutWallet(job.walletId);
      await rollbackOmniChainBatch(
        OmniChainCreationRecord(
          groupId: job.groupId,
          isNewGroup: false,
          primaryId: record.primaryId,
          wallets: [OmniChainCreationRecordWallet(id: job.walletId, type: job.type)],
        ),
        keyService: keyService,
        openWallets: {if (wallet != null) job.walletId: wallet},
      );
      await _restoreActivePointers();

      _record = _record?.withoutWallet(job.walletId);
      _failures.add(OmniChainNetworkFailure(
        groupId: job.groupId,
        type: job.type,
        message: e.toString(),
      ));
      await _refreshLists();
      _setStatus(job.groupId, job.type, null);
    }
  }

  Future<(String, String?)> _readPrimarySeed(String primaryId) async {
    final active = appStore.wallet;
    if (active != null && active.walletInfo.id == primaryId) {
      return (_requireSeed(active.seed), active.passphrase);
    }

    final primaryInfo = await WalletInfo.getById(primaryId);
    if (primaryInfo == null) throw Exception("The primary wallet of the group no longer exists");

    final primary = await walletLoadingService.load(primaryInfo);
    try {
      return (_requireSeed(primary.seed), primary.passphrase);
    } finally {
      await primary.close(shouldCleanup: true);
      await _restoreActivePointers();
    }
  }

  String _requireSeed(String? seed) {
    if (seed == null || seed.isEmpty) throw Exception("Failed to resolve shared mnemonic");
    return seed;
  }

  Future<void> _restoreActivePointers() async {
    final active = appStore.wallet;
    if (active == null || active.type != .monero) return;
    await monero?.reselectWallet(active);
  }

  Future<void> _refreshLists() async {
    try {
      await walletManager.updateWalletGroups();
    } catch (e) {
      printV("OmniChain: failed to refresh wallet groups: $e");
    }
    await walletDisplayNames.refresh();
  }

  Future<void> _restorePreviousWallet(WalletInfo? previousWalletInfo) async {
    if (previousWalletInfo == null) {
      runInAction(() => appStore.wallet = null);
      await sharedPreferences.remove(PreferencesKey.currentWalletName);
      return;
    }

    final previous = await walletLoadingService.load(previousWalletInfo);
    await appStore.changeCurrentWallet(previous);
  }

  Future<void> _createStandaloneWallet(OmniChainCreateGroupRequest request) async {
    final type = request.primaryType;
    final seedType = request.seedType;
    final groupId = const Uuid().v4();

    await walletManager.createWalletGroup(
      groupId,
      name: request.groupName.trim(),
      icon: request.walletIcon,
    );

    try {
      await _createWallet(
        type: type,
        groupId: groupId,
        isChildWallet: false,
        mnemonic: request.mnemonic,
        options: _moneroOptions(type, seedType),
        makeCurrent: true,
        useTestnet: request.useTestnet,
        zcashNetwork: request.zcashNetwork,
        passphrase: request.passphrase,
        bitcoinSeedType: seedType is BitcoinSeedType ? seedType : .bip39,
        nanoSeedType: seedType is NanoSeedType ? seedType : .bip39,
      );
    } catch (_) {
      await walletManager.deleteGroupIfEmpty(groupId);
      rethrow;
    }

    await walletManager.updateWalletGroups();
  }

  Future<WalletBase> _createWallet({
    required WalletType type,
    required String groupId,
    required bool isChildWallet,
    required String? mnemonic,
    required List<Object>? options,
    required bool makeCurrent,
    String? walletId,
    bool useTestnet = false,
    int zcashNetwork = ZcashNetworkType.mainnet,
    String? passphrase,
    BitcoinSeedType bitcoinSeedType = .bip39,
    NanoSeedType nanoSeedType = .bip39,
  }) async {
    final walletNewVM = walletNewVMBuilder(
      NewWalletArguments(type: type, mnemonic: mnemonic, isChildWallet: isChildWallet),
    );
    walletNewVM.name = _memberWalletName(type, groupId);
    walletNewVM.toggleUseTestnet(useTestnet);
    walletNewVM.setZcashNetwork(zcashNetwork);
    walletNewVM.seedSettingsViewModel.setPassphrase(passphrase);
    walletNewVM.seedSettingsViewModel.setBitcoinSeedType(bitcoinSeedType);
    walletNewVM.seedSettingsViewModel.setNanoSeedType(nanoSeedType);

    final wallet = await walletNewVM.create(
      options: options,
      makeCurrent: makeCurrent,
      isGroupCreationDeferred: true,
      groupId: groupId,
      walletIdOverride: walletId,
    );

    final state = walletNewVM.state;
    if (state is FailureState) throw Exception(state.error);
    if (wallet == null) {
      throw Exception("Failed to create the ${walletTypeToDisplayName(type)} wallet");
    }
    return wallet;
  }
}

