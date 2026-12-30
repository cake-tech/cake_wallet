import 'dart:async';
import "dart:convert";
import 'dart:io';
import 'dart:math';

import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/get_height_by_date_zec.dart';
import 'package:cw_core/monero_transaction_priority.dart';
import 'package:cw_core/node.dart';
import 'package:cw_core/pathForWallet.dart';
import 'package:cw_core/pending_transaction.dart';
import "package:cw_core/receive_page_option.dart";
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_priority.dart';
import 'package:cw_core/utils/print_verbose.dart';
import "package:cw_core/coin_control/coin_selection.dart";
import 'package:cw_core/wallet_base.dart';
import 'package:cw_core/wallet_credentials.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:bip39/bip39.dart' as bip39;
import 'package:cw_zcash/cw_zcash.dart';
import "package:cw_zcash/src/hardware/zcash_hardware_wallet_service.dart";
import 'package:cw_zcash/src/util/crc32.dart';
import "package:cw_zcash/src/util/exceptions.dart";
import 'package:cw_zcash/src/zcash_mempool.dart';
import 'package:cw_zcash/src/zcash_taddress_rotation.dart';
import 'package:cw_zcash/src/zcash_wallet_addresses.dart';
import 'package:cw_zcash/src/zcash_network.dart';
import 'package:cw_zcash/src/zkool_compat.dart';
import 'package:cw_zcash/src/zkooltx.dart';
import 'package:mobx/mobx.dart';
import 'package:mutex/mutex.dart';
import 'package:zkool/src/rust/api/account.dart' as zkool_account;
import 'package:zkool/src/rust/api/coin.dart' as zkool_coin;
import 'package:zkool/src/rust/api/mempool.dart' as zkool_mempool;
import 'package:zkool/src/rust/api/sync.dart' as zkool_sync;
import 'package:zkool/src/rust/api/pay.dart' as zkool_pay;
import 'package:zkool/src/rust/api/sapling.dart' as zkool_sapling;
import 'package:zkool/src/rust/api/migrate.dart' as zkool_migrate;
import 'package:zkool/src/rust/api/network.dart' as zkool_network;
import 'package:zkool/src/rust/pay.dart' as zkool_paydart;
import 'package:zkool/src/rust/frb_generated.dart' as zkool_frb;

part 'zcash_wallet.g.dart';

class ZcashWallet = ZcashWalletBase with _$ZcashWallet;

abstract class ZcashWalletBase
    extends WalletBase<ZcashBalance, ZcashTransactionHistory, ZcashTransactionInfo>
    with Store {
  ZcashWalletBase(super.walletInfo, super.derivationInfo, {required this.accountId}) {
    transactionHistory = ZcashTransactionHistory();
    walletsByAccountId[accountId] = this;
  }

  static final Map<int, ZcashWalletBase> walletsByAccountId = {};

  static Future<void> refreshWalletForAccount(final int accountId) async {
    final wallet = walletsByAccountId[accountId];
    if (wallet == null) {
      return;
    }
    await wallet.updateTransactions();
    await wallet.updateBalance();
  }

  int accountId;

  bool get isQrSigner => hardwareWalletType == HardwareWalletType.cupcake;

  bool get canRotateTransparentAddress => isSoftwareWallet;

  bool get canUseLegacyShielded => isSoftwareWallet;

  bool get canUseBonsaiAddress =>
      isSoftwareWallet &&
      !ZcashWalletAddressesBase.isPlaceholderAddress(walletAddresses.bonsaiAddress);

  @override
  bool receiveOptionAvailable(ReceivePageOption option) {
    if (option == ZcashReceivePageOption.transparentRotated) {
      return canRotateTransparentAddress;
    }
    if (option == ZcashReceivePageOption.shieldedSapling) {
      return canUseLegacyShielded;
    }
    if (option == ZcashReceivePageOption.bonsai) {
      return canUseBonsaiAddress;
    }
    return true;
  }

  Future<void> Function(String ur)? onCommitAirgapUr;

  final Map<String, BigInt> _pendingOutgoingAmounts = {};

  void rememberPendingOutgoingAmount(final String txId, final Money amount) {
    if (amount.isZero) {
      return;
    }
    _pendingOutgoingAmounts[ZcashWalletService.normalizeTxId(txId)] = amount.amount;
  }

  ZcashHardwareWalletService? hardwareWalletService;

  @override
  @observable
  SyncStatus syncStatus = const NotConnectedSyncStatus();

  @override
  ObservableMap<CryptoCurrency, ZcashBalance> balance = ObservableMap.of({
    CryptoCurrency.zec: ZcashBalance.zero(),
  });

  @observable
  bool _orchardMigratable = false;

  static const int _autoShieldMinSweep = 30000;

  // zkool's migrate::MIN_SD.
  static const int _ironwoodMigrateMinNote = 500000;

  Money _feeFromTxPlan(
    final zkool_pay.PcztPackage txPlan,
    final TransactionPriority priority, {
    final zkool_coin.Coin? coin,
  }) {
    try {
      return Money(zkool_pay.toPlan(package: txPlan, c: coin ?? c).fee, currency);
    } catch (_) {
      return Money.fromInt(internalCalculateEstimatedFee(priority, null), currency);
    }
  }

  static int internalCalculateEstimatedFee(final TransactionPriority priority, final int? amount) {
    const baseFee = 10000;
    switch (priority) {
      case MoneroTransactionPriority.slow:
      case MoneroTransactionPriority.automatic:
        return baseFee;
      case MoneroTransactionPriority.medium:
        return baseFee * 2;
      case MoneroTransactionPriority.fast:
        return baseFee * 4;
      case MoneroTransactionPriority.fastest:
        return baseFee * 10;
    }
    ;
    return internalCalculateEstimatedFee(MoneroTransactionPriority.automatic, amount);
  }

  @override
  Future<int> calculateEstimatedFee(final TransactionPriority priority, final int? amount,
      {CoinSelection selection = const AllCoinSelection()}) async {
    return internalCalculateEstimatedFee(priority, amount);
  }

  @override
  Future<void> changePassword(final String password) async {
    // throw UnimplementedError();
  }

  static bool isNodeWorking = true;

  @override
  Future<bool> checkNodeHealth() => Future.value(isNodeWorking);

  @override
  Future<void> close({final bool shouldCleanup = false}) async {
    _syncLoopRunning = false;
    walletsByAccountId.remove(accountId);
    await _stopIronwoodMigration();
  }

  Node? lastNode;
  @override
  @action
  Future<void> connectToNode({required final Node node}) async {
    lastNode = node;
    printV("connecting to node: ${node.uriRaw}");
    syncStatus = ConnectingSyncStatus();
    try {
      String lwdUrl = node.uriRaw;
      if (!lwdUrl.startsWith('http://') && !lwdUrl.startsWith('https://')) {
        final protocol = node.useSSL == true ? 'https://' : 'http://';
        lwdUrl = '$protocol$lwdUrl';
      }
      printV("Setting LWD URL to: $lwdUrl");
      c = c.setLwd(url: lwdUrl, serverType: 0).setTransport(transport: 0);
      _hasLwdUrl = true;
      syncStatus = ConnectedSyncStatus();
      unawaited(ZcashMempoolService.instance.ensureRunning(c, url: lwdUrl));
      unawaited(_updateIronwoodActive());
      _ensureSyncLoopRunning();
      unawaited(_refreshSyncStatus());
      unawaited(_oneshotSync());
    } catch (e) {
      printV("Connection error: $e");
      syncStatus = FailedSyncStatus(error: e.toString());
      rethrow;
    }
  }

  bool _syncLoopRunning = false;

  void _ensureSyncLoopRunning() {
    if (_syncLoopRunning) {
      return;
    }
    _syncLoopRunning = true;
    unawaited(_runSyncLoop());
  }

  static const _syncedPollInterval = Duration(seconds: 5);
  static const _activePollInterval = Duration(seconds: 1);

  Future<void> _runSyncLoop() async {
    var pollInterval = _activePollInterval;
    while (_syncLoopRunning) {
      await Future.delayed(pollInterval);
      try {
        final alreadySynced = await _oneshotSync();
        pollInterval = alreadySynced ? _syncedPollInterval : _activePollInterval;
      } catch (e) {
        printV("zcash sync failed: $e");
        pollInterval = _activePollInterval;
      }
    }
  }

  int _syncCheckpointHeight = 0;

  bool get isSyncing => _isSyncing;

  set isSyncing(final bool value) => _isSyncing = value;

  bool _isSyncing = false;

  static int oneshotSyncCount = 0;

  Future<int> _getLowestSyncHeight() async {
    final accounts = await zkool_account.listAccounts(c: c);
    var lowest = await _getWalletDbHeight();
    for (final acc in accounts) {
      if (acc.id == accountId) continue;
      lowest = min(lowest, await _getWalletDbHeight(acc.id));
    }
    return lowest;
  }

  Future<bool> _anyAccountNeedsSync(final int currentHeight) =>
      withSharedCoinLock(() => _anyAccountNeedsSyncUnlocked(currentHeight));

  Future<bool> _anyAccountNeedsSyncUnlocked(final int currentHeight) async {
    final accounts = await zkool_account.listAccounts(c: c);
    for (final acc in accounts) {
      if (currentHeight > await _getWalletDbHeight(acc.id)) {
        return true;
      }
    }
    return false;
  }

  @action
  void _applySyncProgress(final int currentHeight, final int walletHeight) {
    final blocksLeft = (currentHeight - walletHeight).clamp(0, currentHeight);
    _syncCheckpointHeight = walletHeight;
    if (blocksLeft <= 0) {
      syncStatus = _isSyncing ? SyncingSyncStatus(1, 0.999) : SyncedSyncStatus();
      return;
    }
    final ptc = currentHeight > 0 ? (walletHeight / currentHeight).clamp(0.0, 1.0) : 0.0;
    syncStatus = SyncingSyncStatus(blocksLeft, ptc);
  }

  void _broadcastSyncProgress(final int currentHeight, final int walletHeight) {
    runInAction(() {
      for (final wallet in walletsByAccountId.values) {
        wallet._applySyncProgress(currentHeight, walletHeight);
      }
    });
  }

  Future<int> _getWalletDbHeight([final int? forAccount]) async {
    final id = forAccount ?? accountId;
    try {
      return (await zkool_sync.getDbHeight(account: id, c: c)).height;
    } catch (_) {
      final accounts = await zkool_account.listAccounts(c: c);
      final account = accounts.where((final a) => a.id == id).firstOrNull;
      if (account != null) {
        return account.height;
      }
      rethrow;
    }
  }

  void _onSyncCheckpoint(final int currentHeight, final int checkpointHeight) {
    final height = checkpointHeight > _syncCheckpointHeight
        ? checkpointHeight
        : _syncCheckpointHeight;
    _broadcastSyncProgress(currentHeight, height);
  }

  @action
  Future<void> _refreshSyncStatus() async {
    try {
      await withSharedCoinLock(() async {
        final currentHeight = await zkool_network.getCurrentHeight(c: c);
        final walletDbHeight = await _getWalletDbHeight();
        _broadcastSyncProgress(currentHeight, walletDbHeight);
      });
    } catch (e) {
      printV("refresh sync status: $e");
    }
  }

  @action
  Future<bool> _oneshotSync() async {
    try {
      if (isSyncing) {
        return syncStatus is SyncedSyncStatus;
      }
      isSyncing = true;
      if (!zkool_sapling.checkSaplingParams().downloaded) {
        try {
          await zkool_sapling.downloadSaplingParams(c: c);
        } catch (e) {
          printV("sapling params download: $e");
        }
      }
      late final int currentHeight;
      late final int walletDbHeight;
      await withSharedCoinLock(() async {
        currentHeight = await zkool_network.getCurrentHeight(c: c);
        walletDbHeight = await _getWalletDbHeight();
      });
      if (!await _anyAccountNeedsSync(currentHeight)) {
        _syncCheckpointHeight = walletDbHeight;
        if (syncStatus is! SyncedSyncStatus) {
          syncStatus = SyncedSyncStatus();
        }
        isSyncing = false;
        return true;
      }
      if (_activeIronwoodMigration == null) {
        await zkool_sync.cancelSync(c: c);
      }
      late final List<int> accountList;
      late final int lagHeight;
      await withSharedCoinLock(() async {
        final accounts = await zkool_account.listAccounts(c: c);
        accountList = accounts.map((final a) => a.id).toList()
          ..removeWhere((final a) => a == accountId);
        lagHeight = await _getLowestSyncHeight();
      });
      _broadcastSyncProgress(currentHeight, lagHeight);
      final sync = zkool_sync.synchronize(
        accounts: [accountId, ...accountList],
        currentHeight: currentHeight,
        checkpointAge: 200,
        c: c,
        fast: false,
        publicLookup: true,
      );
      final randInt = CRC32.compute("${DateTime.now().microsecondsSinceEpoch}").toRadixString(16);
      oneshotSyncCount++;
      final completer = Completer<void>();
      var lastLoggedHeight = walletDbHeight;
      var chainTip = currentHeight;
      var syncFailed = false;
      late final StreamSubscription<zkool_sync.SyncEvent> subscription;
      subscription = sync.listen(
        (final syncEvent) {
          switch (syncEvent) {
            case zkool_sync.SyncEvent_Progress(:final height):
              if (height > chainTip) {
                chainTip = height;
              }
              if (height >= lastLoggedHeight + 5000) {
                lastLoggedHeight = height;
                printV(
                  "[$accountId ($accountList)] [$oneshotSyncCount/$randInt] sync: $height",
                );
                unawaited(
                  zkool_network.getCurrentHeight(c: c).then((final tip) {
                    if (tip > chainTip) {
                      chainTip = tip;
                      _onSyncCheckpoint(chainTip, height);
                    }
                  }),
                );
              }
              _onSyncCheckpoint(chainTip, height);
            case zkool_sync.SyncEvent_PrivateLookup():
              return;
            case zkool_sync.SyncEvent_PrivateLookupFailed(:final reason):
              syncFailed = true;
              printV(
                "[$accountId ($accountList)] [$oneshotSyncCount/$randInt] private lookup failed: $reason",
              );
              runInAction(() {
                syncStatus = FailedSyncStatus(error: reason);
              });
              isSyncing = false;
            case zkool_sync.SyncEvent_Finished():
              return;
          }
        },
        onError: (final e) {
          syncFailed = true;
          printV("[$accountId ($accountList)] [$oneshotSyncCount/$randInt] error syncing: $e");
          runInAction(() {
            syncStatus = FailedSyncStatus(
              error:
                  e.toString().replaceAll("AnyhowException(", "").split("\n").firstOrNull ??
                  "Unknown error",
            );
          });
          isSyncing = false;
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onDone: () async {
          oneshotSyncCount--;
          isSyncing = false;
          if (syncFailed) {
            printV("[$accountId ($accountList)] [$oneshotSyncCount/$randInt] sync stopped");
            if (!completer.isCompleted) {
              completer.complete();
            }
            return;
          }
          printV("[$accountId ($accountList)] [$oneshotSyncCount/$randInt] synchronized");
          try {
            await withSharedCoinLock(() async {
              if (await _anyAccountNeedsSyncUnlocked(currentHeight)) {
                final lagHeight = await _getLowestSyncHeight();
                _broadcastSyncProgress(currentHeight, lagHeight);
                return;
              }
              runInAction(() {
                for (final wallet in walletsByAccountId.values) {
                  wallet.syncStatus = SyncedSyncStatus();
                }
              });
              for (final wallet in walletsByAccountId.values) {
                unawaited(wallet.updateBalance());
                unawaited(wallet.updateTransactions());
                if (!wallet.canRotateTransparentAddress) continue;
                unawaited(
                  ZcashTaddressRotation.updateCache(mainAccountId: wallet.accountId)
                      .catchError((final e) {
                        printV("rotation cache refresh: $e");
                      }),
                );
              }
            });
          } catch (e) {
            printV("sync done height refresh: $e");
          }
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
      );
      await completer.future;
      await subscription.cancel();
      return syncStatus is SyncedSyncStatus;
    } catch (e) {
      syncStatus = FailedSyncStatus(error: e.toString());
      isSyncing = false;
      printV("error syncing: $e");
      return false;
    }
  }

  @override
  Future<PendingTransaction> createTransaction(final Object credentials) =>
      withCompactRustErrors(
        () => _createTransaction(credentials),
        TransactionGenerationException.new,
      );

  Future<PendingTransaction> _createTransaction(final Object credentials) async {
    final creds = credentials as ZcashTransactionCredentials;
    await updateBalance();

    final zcashBalance = balance[CryptoCurrency.zec];
    final availableBalance = zcashBalance?.available ?? Money.zero(currency);

    final sendAmount = creds.outputs
        .map((final out) => out.cryptoAmount)
        .reduce((final a, final b) => a + b);

    // pools parameter: bitmask for which pools to use for sending
    // 1=Transparent, 2=Sapling, 4=Orchard, 8=Ironwood
    final (txPlan, txFee, spendableBalance) = await runWithCoin(
      accountId: accountId,
      func: (coin) async {
        final ironwood = await zkool_network.isIronwoodActive(c: coin);
        final pool = ironwood ? NotePool.ironwood : NotePool.orchard;
        final spendableBalance = Money(await _spendableTotal(coin, accountId, pool), currency);

        final recipients = <zkool_paydart.Recipient>[];

        bool receipientPaysFee = false;

        for (final output in creds.outputs) {
          receipientPaysFee = receipientPaysFee || output.sendAll;
          final amount = output.sendAll ? spendableBalance : output.cryptoAmount;
          final recipientAddress = output.isParsedAddress
              ? output.extractedAddress!
              : output.address;
          recipients.add(
            zkool_paydart.Recipient(
              assetBase: zecBase,
              address: recipientAddress,
              amount: amount.amount,
              userMemo: output.memo,
            ),
          );
        }

        if (spendableBalance == sendAmount) {
          receipientPaysFee = true;
        }

        final txPlan = await zkool_pay.prepare(
          recipients: recipients,
          options: zkool_pay.PaymentOptions(
            srcPools: ironwood ? 8 : 4,
            recipientPaysFee: receipientPaysFee,
            smartTransparent: false,
          ),
          account: accountId,
          c: coin,
        );
        final txFee = _feeFromTxPlan(txPlan, creds.priority, coin: coin);
        return (txPlan, txFee, spendableBalance);
      },
    );

    final isAll = credentials.outputs.fold<bool>(false, (final a, final b) => a || (b.sendAll));
    final totalAmount = isAll ? spendableBalance - txFee : sendAmount;

    if (isHardwareWallet) {
      final unsignedTx = await zkool_pay.packTransaction(pczt: txPlan);
      final signedTxBytes = await hardwareWalletService!
          .withCoin(c, account: accountId)
          .signTransaction(transaction: base64Encode(unsignedTx));
      final signedTx = await zkool_pay.unpackTransaction(bytes: signedTxBytes);

      return PendingZcashTransaction(
        zcashWallet: this as ZcashWallet,
        amount: totalAmount,
        txPlan: txPlan,
        fee: txFee,
        availableBalance: availableBalance,
        signedTxPackage: signedTx,
      );
    }

    return PendingZcashTransaction(
      zcashWallet: this as ZcashWallet,
      amount: totalAmount,
      txPlan: txPlan,
      fee: txFee,
      availableBalance: availableBalance,
    );
  }

  static const _dispPhrase = "Received to disposable address";

  bool _hasExternalOutputs(final ZkoolTx tx, final Set<String> ownedAddresses) =>
      tx.outputsWithAddress.any((final o) => !_isOwnedAddress(o.address, ownedAddresses));

  bool _isIronwoodMigrationTx(final ZkoolTx tx, final Set<String> ownedAddresses) {
    // zkool classifies migration as selfTransfer with fee-sized net value.
    if (tx.type != TxType.selfTransfer) {
      return false;
    }
    final orchardSpent = tx.orchardSpent;
    final spentFromOrchard = orchardSpent > BigInt.zero ||
        tx.spendPools.contains(NotePool.orchard.index);
    if (!spentFromOrchard) {
      return false;
    }
    if (tx.ironwoodReceived > BigInt.zero ||
        tx.notePools.contains(NotePool.ironwood.index)) {
      return true;
    }
    // Orchard → Orchard split step (SD notes created, all outputs are ours).
    if (tx.orchardReceived > BigInt.zero && !_hasExternalOutputs(tx, ownedAddresses)) {
      return true;
    }
    // Orchard → Ironwood before the IW note is attached to tx details.
    return orchardSpent > tx.value;
  }

  BigInt _migrationDisplayAmount(final ZkoolTx tx) {
    if (tx.ironwoodReceived > BigInt.zero) {
      return tx.ironwoodReceived;
    }
    if (tx.orchardReceived > BigInt.zero) {
      return tx.orchardReceived;
    }
    return tx.orchardSpent;
  }

  ZcashTransactionInfo _zcashInfoFromMempoolTx(
    final zkool_mempool.MempoolTx tx,
    final int accountId,
  ) {
    final accountNotes = tx.notes.where((final n) => n.account == accountId);
    final txHash = ZcashWalletService.normalizeTxId(tx.txid);
    final pendingAmount = _pendingOutgoingAmounts[txHash];
    final netValue = accountNotes.fold<BigInt>(
      BigInt.zero,
      (final sum, final note) => sum + BigInt.from(note.value),
    );
    final direction = pendingAmount != null || netValue < BigInt.zero
        ? TransactionDirection.outgoing
        : TransactionDirection.incoming;
    final displayAmount = pendingAmount ?? netValue.abs();
    final memo = accountNotes
        .map((final n) => n.memo)
        .whereType<String>()
        .where((final m) => m.isNotEmpty)
        .firstOrNull;
    final recipientAddresses = const <String>[];

    final info = ZcashTransactionInfo(
      id: txHash,
      amount: Money(displayAmount, currency),
      fee: Money.zero(currency),
      direction: direction,
      isPending: true,
      date: DateTime.now(),
      height: 0,
      confirmations: 0,
      to: recipientAddresses.isEmpty ? '' : recipientAddresses.first,
      memo: memo,
    );
    if (recipientAddresses.isNotEmpty) {
      info.outputAddresses = recipientAddresses;
    }
    return info;
  }

  ZcashTransactionInfo _zcashInfoFromZkoolTx(
    final ZkoolTx tx,
    final int currentHeight, {
    final String? extraMemo,
    final bool isRotationReceive = false,
    final bool isShieldAction = false,
    final TransactionDirection? directionOverride,
    final BigInt? amountOverride,
    required final Set<String> ownedAddresses,
  }) {
    final confirmations = tx.height > 0 && currentHeight >= tx.height
        ? currentHeight - tx.height + 1
        : 0;
    final memo = extraMemo != null ? "${tx.memo ?? ''}\n$extraMemo".trim() : tx.memo;
    final isMigration = directionOverride == null && _isIronwoodMigrationTx(tx, ownedAddresses);
    final direction = directionOverride ??
        (isMigration ? TransactionDirection.outgoing : tx.direction);
    final amount = amountOverride ??
        (isMigration ? _migrationDisplayAmount(tx) : tx.value);
    final recipientAddresses = direction == TransactionDirection.outgoing
        ? _outgoingRecipientAddresses(tx, ownedAddresses: ownedAddresses)
        : const <String>[];
    final info = ZcashTransactionInfo(
      id: tx.txHash,
      amount: Money(amount, currency),
      fee: Money(
        direction == TransactionDirection.outgoing ? tx.fee : BigInt.zero,
        currency,
      ),
      direction: direction,
      isPending: tx.height == 0,
      date: tx.time,
      height: tx.height,
      confirmations: confirmations,
      to: recipientAddresses.isEmpty ? '' : recipientAddresses.first,
      memo: memo?.isNotEmpty == true ? memo : null,
      txType: tx.type,
      isRotationReceive: isRotationReceive,
      isShieldAction: isShieldAction,
      isIronwoodMigration: isMigration,
    );
    if (recipientAddresses.isNotEmpty) {
      info.outputAddresses = recipientAddresses;
    }
    return info;
  }

  bool _isShieldActionTx(
    final ZkoolTx tx, {
    required final Set<String> rotationSweepHashes,
    required final Set<String> ownedAddresses,
  }) {
    if (ZcashWalletService.isAutoshieldTx(tx.txHash)) {
      return true;
    }
    if (rotationSweepHashes.contains(tx.txHash)) {
      return true;
    }
    if (_isPayToSelfAutoshield(tx, ownedAddresses)) {
      return true;
    }
    if (tx.direction == TransactionDirection.outgoing &&
        (tx.type == TxType.shield || tx.type == TxType.transparentSelfTransfer)) {
      return true;
    }
    return false;
  }

  bool _isPayToSelfAutoshield(final ZkoolTx tx, final Set<String> ownedAddresses) {
    if (tx.type != TxType.shield && tx.type != TxType.transparentSelfTransfer) {
      return false;
    }
    if (tx.transparentOrSaplingSpent <= BigInt.zero) {
      return false;
    }
    if (tx.orchardReceived <= BigInt.zero) {
      return false;
    }
    for (final dest in tx.outputAddresses) {
      if (_isOwnedAddress(dest, ownedAddresses)) {
        return true;
      }
    }
    return tx.orchardReceived > BigInt.zero;
  }

  bool _shouldSplitAutoshieldTx(
    final ZkoolTx tx, {
    required final bool isShield,
    required final Set<String> ownedAddresses,
  }) {
    if (!isShield) {
      return false;
    }
    if (ZcashWalletService.isAutoshieldTx(tx.txHash) ||
        _isPayToSelfAutoshield(tx, ownedAddresses)) {
      return tx.transparentOrSaplingSpent > BigInt.zero && tx.orchardReceived > BigInt.zero;
    }
    return false;
  }

  static String _txResultKey(final String txHash, {final String suffix = ''}) =>
      'tx_$txHash$suffix';

  static int _txDisplayPriority(final ZcashTransactionInfo info) {
    if (info.additionalInfo['isIronwoodMigration'] == true) {
      return 4;
    }
    if (info.additionalInfo['isAutoShield'] == true) {
      return 3;
    }
    if (info.additionalInfo['isRotationReceive'] == true) {
      return 2;
    }
    return 1;
  }

  void _offerTx(final Map<String, ZcashTransactionInfo> byHash, final ZcashTransactionInfo info) {
    final hash = info.txHash;
    final existing = byHash[hash];
    if (existing == null) {
      byHash[hash] = info;
      return;
    }
    final infoPriority = _txDisplayPriority(info);
    final existingPriority = _txDisplayPriority(existing);
    if (infoPriority > existingPriority) {
      byHash[hash] = info;
      return;
    }
    if (infoPriority == existingPriority &&
        (info.additionalInfo['isAutoShield'] == true ||
            info.additionalInfo['isIronwoodMigration'] == true) &&
        info.direction == TransactionDirection.outgoing &&
        existing.direction == TransactionDirection.incoming) {
      byHash[hash] = info;
    }
  }

  Future<Set<String>> _ownedAddressSet(final zkool_coin.Coin coin, final int account) async {
    final owned = <String>{};
    for (final address in await zkool_account.listOwnedAddresses(account: account, c: coin)) {
      if (address.isEmpty) {
        continue;
      }
      owned.add(address);
      if (address.startsWith('u')) {
        owned.addAll(_uaReceivers(address));
      }
    }
    final addrs = walletAddresses;
    for (final infos in addrs.addressInfos.values) {
      for (final info in infos) {
        owned.add(info.address);
      }
    }
    owned.addAll(addrs.hiddenAddresses);
    owned.addAll(addrs.usedAddresses);
    return owned;
  }

  bool _isOwnedAddress(final String addr, final Set<String> ownedAddresses) =>
      ownedAddresses.contains(addr);

  List<String> _outgoingRecipientAddresses(
    final ZkoolTx tx, {
    required final Set<String> ownedAddresses,
  }) {
    var outputs = tx.outputsWithAddress
        .where((final o) => !_isOwnedAddress(o.address, ownedAddresses))
        .toList();
    if (outputs.isEmpty) {
      return [];
    }

    final transparent =
        outputs.where((final o) => o.pool == NotePool.transparent.index).toList();
    if (transparent.length >= 2) {
      outputs = transparent;
    }

    return _dedupeAddresses(outputs.map((final o) => o.address));
  }

  List<String> _dedupeAddresses(final Iterable<String> raw) {
    final seen = <String>{};
    return [
      for (final address in raw)
        if (address.trim().isNotEmpty && seen.add(address.trim())) address.trim(),
    ];
  }

  Set<String> _uaReceivers(final String ua) {
    try {
      final receivers = zkool_account.receiversFromUa(ua: ua, c: ZcashWalletBase.c);
      return {
        for (final address in [receivers.taddr, receivers.saddr, receivers.oaddr])
          if (address != null && address.isNotEmpty) address,
      };
    } catch (_) {
      return {};
    }
  }

  @override
  Future<Map<String, ZcashTransactionInfo>> fetchTransactions() async {
    await ZcashWalletService.loadShieldTxs();
    final (txs, currentHeight, ownedAddresses) = await runWithCoin(
      accountId: accountId,
      func: (coin) async {
        final canFetchHeight = hasLwdUrl;
        final owned = await _ownedAddressSet(coin, accountId);
        final txsI = await zkool_account.listTxHistory(account: accountId, c: coin);
        final txsA = await Future.wait(
          txsI.map((final tx) => zkool_account.getTxDetails(idTx: tx.id, account: accountId, c: coin)),
        );
        final txs = <ZkoolTx>[];
        for (int i = 0; i < txsI.length; i++) {
          txs.add(ZkoolTx(txsI[i], txsA[i]));
        }
        txs.sort((final a, final b) => a.height.compareTo(b.height));
        var currentHeight = 1;
        if (canFetchHeight) {
          try {
            currentHeight = await zkool_network.getCurrentHeight(c: coin);
          } catch (e) {
            printV("failed to get height: $e");
          }
        }
        return (txs, currentHeight, owned);
      },
    );
    final Map<String, ZcashTransactionInfo> byHash = {};
    final rotationTxs = ZcashTaddressRotation.rotationTxsForMainAccount(accountId);
    final rotationSweepHashes = <String>{
      for (final tx in rotationTxs)
        if (tx.direction == TransactionDirection.outgoing) tx.txHash,
    };

    for (final tx in rotationTxs) {
      if (tx.direction == TransactionDirection.incoming) {
        _offerTx(
          byHash,
          _zcashInfoFromZkoolTx(
            tx,
            currentHeight,
            extraMemo: _dispPhrase,
            isRotationReceive: true,
            ownedAddresses: ownedAddresses,
          ),
        );
        continue;
      }
      _offerTx(
        byHash,
        _zcashInfoFromZkoolTx(
          tx,
          currentHeight,
          isShieldAction: true,
          ownedAddresses: ownedAddresses,
        ),
      );
    }

    final Map<String, ZcashTransactionInfo> splitEntries = {};
    for (final tx in txs) {
      _pendingOutgoingAmounts.remove(ZcashWalletService.normalizeTxId(tx.txHash));
      if (tx.height > 0) {
        ZcashMempoolService.instance.removeTx(tx.txHash);
      }
      final isShield = _isShieldActionTx(
        tx,
        rotationSweepHashes: rotationSweepHashes,
        ownedAddresses: ownedAddresses,
      );
      if (_shouldSplitAutoshieldTx(tx, isShield: isShield, ownedAddresses: ownedAddresses)) {
        byHash.remove(tx.txHash);
        splitEntries[_txResultKey(tx.txHash, suffix: '_shield')] = _zcashInfoFromZkoolTx(
          tx,
          currentHeight,
          isShieldAction: true,
          directionOverride: TransactionDirection.outgoing,
          amountOverride: tx.transparentOrSaplingSpent,
          ownedAddresses: ownedAddresses,
        );
        splitEntries[_txResultKey(tx.txHash, suffix: '_recv')] = _zcashInfoFromZkoolTx(
          tx,
          currentHeight,
          directionOverride: TransactionDirection.incoming,
          amountOverride: tx.orchardReceived,
          ownedAddresses: ownedAddresses,
        );
        continue;
      }
      _offerTx(
        byHash,
        _zcashInfoFromZkoolTx(
          tx,
          currentHeight,
          isShieldAction: isShield,
          ownedAddresses: ownedAddresses,
        ),
      );
    }

    final knownHashes = {
      for (final tx in txs) ZcashWalletService.normalizeTxId(tx.txHash),
      for (final hash in byHash.keys) ZcashWalletService.normalizeTxId(hash),
    };
    for (final mempoolTx in ZcashMempoolService.instance.txsForAccount(accountId)) {
      final hash = ZcashWalletService.normalizeTxId(mempoolTx.txid);
      if (knownHashes.contains(hash)) {
        ZcashMempoolService.instance.removeTx(hash);
        _pendingOutgoingAmounts.remove(hash);
        continue;
      }
      final info = _zcashInfoFromMempoolTx(mempoolTx, accountId);
      if (info.amount.isZero) {
        continue;
      }
      _offerTx(byHash, info);
    }

    return {
      for (final entry in byHash.entries) _txResultKey(entry.key): entry.value,
      ...splitEntries,
    };
  }

  Future<void> _initKeys() async {
    try {
      final ufvk = await zkool_account.getAccountUfvk(account: accountId, c: c, pools: 7);

      keys = {
        "privateViewKey": ufvk,
        if (lastKnownRestoreHeight != null) "restoreHeight": lastKnownRestoreHeight.toString(),
      };
    } catch (e) {
      keys = {"privateViewKey": e.toString()};
    }
    try {
      final s = (await zkool_account.getAccountSeed(account: accountId, c: c));

      if (s == null) {
        throw BadMnemonicException("seed not found");
      }
      final seedPhrase = s.mnemonic.split(" ");
      if ([13, 25].contains(seedPhrase.length)) {
        passphrase = seedPhrase.removeLast();
      } else {
        passphrase = s.phrase;
      }
      seed = s.mnemonic.trim();
    } catch (e) {
      seed = null;
    }
  }

  @override
  Object keys = {};

  @override
  String get password => _password!;

  @override
  Future<void> renameWalletFiles(final String newWalletName) async {
    await renameWalletFilesForName(fromName: name, toName: newWalletName);
  }

  static Future<void> renameWalletFilesForName({
    required final String fromName,
    required final String toName,
  }) async {
    if (fromName == toName) {
      return;
    }
    final currentWalletDir = Directory(await pathForWalletDir(name: fromName, type: _type));
    if (!currentWalletDir.existsSync()) {
      throw WalletNotFoundException(name: fromName, type: _type);
    }
    final newWalletDirPath = '${await pathForWalletTypeDir(type: _type)}/$toName';
    if (Directory(newWalletDirPath).existsSync()) {
      throw BadWalletDataException('Cannot rename wallet: "$toName" already exists');
    }
    await currentWalletDir.rename(newWalletDirPath);
    for (final suffix in const ['', '.v2']) {
      final oldFile = File('$newWalletDirPath/$fromName$suffix');
      if (oldFile.existsSync()) {
        await oldFile.rename('$newWalletDirPath/$toName$suffix');
      }
    }
  }

  @override
  bool get hasRescan => true;

  @override
  bool get hasBlockSync => true;

  static int? lastKnownRestoreHeight = null;

  static int zashiAnnouncedBlockHeight = 2419420;

  Future<int?> getBirthHeight() async =>
      runWithCoin(
        accountId: accountId,
        func: (coin) async =>
        (await zkool_account.listAccounts(c: coin))
            .where((final a) => a.id == accountId)
            .firstOrNull
            ?.birth,
      );

  @override
  @action
  Future<void> rescan({required final int height}) async {
    syncStatus = StartingScanSyncStatus(height);
    final rotationAccountId =
        await ZcashTaddressRotation.getRotationAccountForMainAccount(accountId);
    try {
      await zkool_sync.cancelSync(c: c);
      isSyncing = false;

      final roundedHeight = zkool_account.roundBirthHeight(height: height);
      await runWithCoin(
        accountId: accountId,
        func: (final coin) async {
          await zkool_account.updateAccount(
            update: zkool_account.AccountUpdate(
              coin: coin.coin,
              id: accountId,
              birth: roundedHeight,
              folder: 0,
            ),
            c: coin,
          );

          final accounts = await zkool_account.listAccounts(c: coin);
          final updated =
              accounts.where((final a) => a.id == accountId).firstOrNull;
          if (updated == null) {
            throw UpdateException('account $accountId not found after update');
          }
          if (updated.birth != roundedHeight) {
            throw UpdateException(
              'birth height did not persist: wanted $roundedHeight, '
              'database still has ${updated.birth}',
            );
          }

          await zkool_account.resetSync(id: accountId, c: coin);
          if (rotationAccountId != null) {
            await ZcashTaddressRotation.rewindForRescan(
              mainAccountId: accountId,
              accountId: rotationAccountId,
              height: roundedHeight,
              coin: coin,
            );
          }
        },
      );

      lastKnownRestoreHeight = roundedHeight;
      await save();

      syncStatus = ConnectedSyncStatus();
      unawaited(startSync());
    } catch (e) {
      printV('Zcash rescan failed: $e');
      syncStatus = FailedSyncStatus(error: e.toString());
    }
    // try {
    //   syncStatus = StartingScanSyncStatus(height);
    //   printV("rescanning from: $height");
    //   await zkool_sync.cancelSync();
    //   isSyncing = false;

    //   await runWithCoinMutex.acquire();
    //   try {
    //     final oldAddresses = await _getAddressesForAccount(accountId);

    //     c = await c.setAccount(account: accountId);
    //     final accountSeed = await zkool_account.getAccountSeed(account: accountId, c: c);
    //     if (accountSeed == null) {
    //       throw Exception('Cannot rescan: seed not available');
    //     }

    //     final newAccountId = await restoreZcashWalletFromSeed(
    //       name: name,
    //       seed: accountSeed.mnemonic,
    //       passphrase: accountSeed.phrase,
    //       birthHeight: height,
    //     );

    //     final newAddresses = await _getAddressesForAccount(newAccountId);
    //     if (!_addressesMatch(oldAddresses, newAddresses)) {
    //       throw Exception('Rescan address verification failed');
    //     }

    //     await saveAccountId(name, newAccountId);
    //     await _switchToAccount(newAccountId, height);
    //   } finally {
    //     runWithCoinMutex.release();
    //   }

    //   syncStatus = ConnectedSyncStatus();
    // } catch (e) {
    //   printV("Rescan error: $e");
    //   syncStatus = FailedSyncStatus(error: e.toString());
    //   rethrow;
    // }
  }

  bool _isTransactionUpdating = false;
  bool _transactionUpdateQueued = false;

  Future<void> updateTransactions() async {
    if (_isTransactionUpdating) {
      _transactionUpdateQueued = true;
      return;
    }

    _isTransactionUpdating = true;
    try {
      do {
        _transactionUpdateQueued = false;
        final transactions = await fetchTransactions();

        final currentIds = transactionHistory.transactions.keys.toSet();
        final newIds = transactions.keys.toSet();

        currentIds
            .difference(newIds)
            .forEach((final id) => transactionHistory.transactions.remove(id));

        transactions.forEach((final key, final tx) {
          transactionHistory.transactions[key] = tx;
        });
        await transactionHistory.save();
      } while (_transactionUpdateQueued);
    } catch (e, stackTrace) {
      printV("Update transactions error: $e");
      printV("Stack trace: $stackTrace");
    } finally {
      _isTransactionUpdating = false;
    }
  }

  @override
  Future<void> save() async {}

  Future<void> init() async {
    try {
      if (canRotateTransparentAddress) {
        await ZcashTaddressRotation.init();
      }
      await walletAddresses.init();

      await updateBalance();
      await updateTransactions();
      if (canRotateTransparentAddress) {
        unawaited(
          ZcashTaddressRotation.updateCache(mainAccountId: accountId)
              .catchError((final e) => printV("rotation cache refresh: $e")),
        );
      }
      await _initKeys();
    } catch (e) {
      printV("Wallet init error: $e");
    }
  }

  @override
  String? seed = "";

  @override
  String? passphrase = "";

  @override
  Future<String> signMessage(final String message, {final String? address}) {
    throw UnimplementedError();
  }

  @override
  @action
  Future<void> startSync() async {
    if (syncStatus is AttemptingSyncStatus ||
        syncStatus is SyncronizingSyncStatus ||
        syncStatus is SyncingSyncStatus) {
      return;
    }
    try {
      _ensureSyncLoopRunning();
      unawaited(_oneshotSync());
    } catch (e) {
      isNodeWorking = false;
      printV("Sync error: $e");
      syncStatus = FailedSyncStatus(error: e.toString());
      rethrow;
    }
  }

  static final autoShieldMutex = Mutex();
  static DateTime? _lastAutoShieldAt;

  void noteShieldBroadcast() {
    _lastAutoShieldAt = DateTime.now();
  }

  static final ironwoodMigrateMutex = Mutex();
  static DateTime? _lastIronwoodMigrateAt;

  static zkool_migrate.NoteMigration? _activeIronwoodMigration;

  static const int _ironwoodMigrateMeanDelayMs = 75000;

  zkool_migrate.NoteMigration? _noteMigration;
  StreamSubscription<zkool_migrate.MigrationStatus>? _ironwoodMigrationSub;
  Completer<void>? _ironwoodRunDone;
  Timer? _ironwoodHeightTimer;
  bool _stoppingIronwoodMigration = false;

  bool _autorunNotReady(DateTime? lastExecution) =>
      syncStatus is! SyncedSyncStatus || (lastExecution != null &&
          lastExecution.isAfter(DateTime.now().subtract(const Duration(seconds: 75))));

  Future<void> _autoShield() async {
    if (_autorunNotReady(_lastAutoShieldAt)) {
      return;
    }

    try {
      await autoShieldMutex.acquire();
      await _$autoShield();
    } catch (e, s) {
      printV("shielding failed: $e");
      s.toString().split("\n").forEach(printV);
    } finally {
      autoShieldMutex.release();
    }
  }

  static Future<BigInt> _sweepableTotal(final zkool_coin.Coin coin, final int account) {
    return zkool_account.maxSpendable(pools: 3, account: account, c: coin);
  }

  /// Orchard notes that migration will actually split or move to Ironwood.
  static Future<BigInt> _migratableOrchardTotal(
    final zkool_coin.Coin coin,
    final int account,
  ) async {
    final notes = await zkool_account.listNotes(account: account, c: coin);
    BigInt migratable = BigInt.zero;
    for (int i = 0; i < notes.length; i++) {
      final note = notes[i];
      if (note.pool != NotePool.orchard.index || note.locked) {
        continue;
      }
      if (note.value >= BigInt.from(_ironwoodMigrateMinNote)) {
        migratable += note.value;
      }
    }
    return migratable;
  }

  static Future<BigInt> _spendableTotal(
    final zkool_coin.Coin coin,
    final int account,
    final NotePool pool,
  ) async {
    final notes = await zkool_account.listNotes(account: account, c: coin);
    BigInt spendable = BigInt.zero;
    for (final note in notes) {
      if (note.pool == pool.index &&
          !note.locked &&
          note.idAsset == null &&
          note.value >= BigInt.from(ZcashTaddressRotation.minSpendableNote)) {
        spendable += note.value;
      }
    }
    return spendable;
  }

  bool hasOrchardMigratableBalance() => _orchardMigratable;

  Future<PendingTransaction?> createShieldingTransaction() =>
      withCompactRustErrors(_createShieldingTransaction, TransactionGenerationException.new);

  Future<PendingTransaction?> _createShieldingTransaction() async {
    final txPlan = await runWithCoin(
      accountId: accountId,
      func: (coin) async {
        final sweepable = await _sweepableTotal(coin, accountId);
        final ironwood = await zkool_network.isIronwoodActive(c: coin);

        if (sweepable <= BigInt.from(_autoShieldMinSweep)) {
          return null;
        }
        return zkool_pay.prepare(
          recipients: [
            zkool_paydart.Recipient(
              assetBase: zecBase,
              address: walletAddresses.orchardAddress!,
              amount: sweepable,
              pools: ironwood ? ironwoodPoolMask : null,
            ),
          ],
          options: const zkool_pay.PaymentOptions(
            srcPools: 3,
            recipientPaysFee: true,
            smartTransparent: false,
          ),
          account: accountId,
          c: coin,
        );
      },
    );

    if (txPlan == null) {
      return null;
    }

    zkool_pay.PcztPackage? signedTxPackage;
    if (isHardwareWallet) {
      final unsignedTx = await zkool_pay.packTransaction(pczt: txPlan);
      final signedTxBytes = await hardwareWalletService!
          .withCoin(c, account: accountId)
          .signTransaction(transaction: base64Encode(unsignedTx));
      signedTxPackage = await zkool_pay.unpackTransaction(bytes: signedTxBytes);
    }

    final zcashBalance = balance[CryptoCurrency.zec];
    final availableBalance = zcashBalance?.available ?? Money.zero(currency);
    final sweepableBigInt = await runWithCoin(
      accountId: accountId,
      func: (final coin) => _sweepableTotal(coin, accountId),
    );
    final sweepable = Money(sweepableBigInt, currency);

    return PendingZcashTransaction(
      zcashWallet: this as ZcashWallet,
      amount: sweepable,
      txPlan: txPlan,
      fee: Money.zero(currency),
      availableBalance: availableBalance,
      signedTxPackage: signedTxPackage,
      isShieldingTx: true,
    );
  }

  Future<void> _$autoShield() async {
    final shieldTx = await createShieldingTransaction();
    if (shieldTx != null) {
      await shieldTx.commit();
    }
  }

  Future<void> _ironwoodMigrate() async {
    if (_autorunNotReady(_lastIronwoodMigrateAt)) {
      return;
    }

    try {
      await ironwoodMigrateMutex.acquire();
      await _$ironwoodMigrate();
    } catch (e, s) {
      printV("ironwood migration failed: $e");
      s.toString().split("\n").forEach(printV);
    } finally {
      ironwoodMigrateMutex.release();
    }
  }

  Future<void> _$ironwoodMigrate() async {
    if (_activeIronwoodMigration != null) {
      return;
    }
    final migratable = await runWithCoin(
      accountId: accountId,
      func: (coin) async {
        if (!await zkool_network.isIronwoodActive(c: coin)) {
          return BigInt.zero;
        }
        return _migratableOrchardTotal(coin, accountId);
      },
    );
    if (migratable <= BigInt.zero || _activeIronwoodMigration != null) {
      return;
    }

    final migration = zkool_migrate.NoteMigration();
    _activeIronwoodMigration = migration;
    _lastIronwoodMigrateAt = DateTime.now();
    _noteMigration = migration;
    try {
      _listenIronwoodMigration(migration);
    } catch (e) {
      final done = _ironwoodRunDone;
      if (done != null && !done.isCompleted) {
        done.complete();
      }
      await _stopIronwoodMigration();
      rethrow;
    }
  }

  void _listenIronwoodMigration(final zkool_migrate.NoteMigration migration) {
    final done = Completer<void>();
    _ironwoodRunDone = done;
    _ironwoodHeightTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      final current = _noteMigration;
      if (current != null) {
        unawaited(_publishIronwoodHeight(current));
      }
    });
    unawaited(_publishIronwoodHeight(migration));

    var lastFees = BigInt.zero;
    _ironwoodMigrationSub = migration
        .run(
          account: accountId,
          c: c,
          source: NotePool.orchard.index,
          destination: NotePool.ironwood.index,
          meanDelayMs: BigInt.from(_ironwoodMigrateMeanDelayMs),
        )
        .listen(
          (final status) {
            printV(
              "ironwood migration ${status.phase}: ${status.nextAction} "
              "fees=${status.totalFees}",
            );
            if (status.unavailableReason != null) {
              printV("ironwood migration unavailable: ${status.unavailableReason}");
            }
            if (status.totalFees <= lastFees) {
              return;
            }
            lastFees = status.totalFees;
            unawaited(updateTransactions());
            unawaited(_refreshBalance(runAutoShield: false, runIronwoodMigrate: false));
          },
          onError: (final e) {
            printV("ironwood migration error: $e");
            _lastIronwoodMigrateAt = DateTime.now();
            if (!done.isCompleted) done.complete();
            unawaited(_stopIronwoodMigration(cancelRun: false));
          },
          onDone: () {
            _lastIronwoodMigrateAt = DateTime.now();
            if (!done.isCompleted) done.complete();
            unawaited(_stopIronwoodMigration(cancelRun: false));
            unawaited(updateTransactions());
            unawaited(_refreshBalance(runAutoShield: false, runIronwoodMigrate: false));
          },
        );
  }

  Future<void> _publishIronwoodHeight(final zkool_migrate.NoteMigration migration) async {
    if (!hasLwdUrl || !identical(migration, _noteMigration)) {
      return;
    }
    try {
      final height = await zkool_network.getCurrentHeight(c: c);
      if (identical(migration, _noteMigration)) {
        migration.updateHeight(height: height);
      }
    } catch (e) {
      printV("ironwood migration height: $e");
    }
  }

  Future<void> _stopIronwoodMigration({final bool cancelRun = true}) async {
    final migration = _noteMigration;
    final sub = _ironwoodMigrationSub;
    final done = _ironwoodRunDone;
    if (migration == null && sub == null && _ironwoodHeightTimer == null) {
      return;
    }
    if (_stoppingIronwoodMigration) {
      if (done != null) await done.future;
      return;
    }
    _stoppingIronwoodMigration = true;
    _ironwoodHeightTimer?.cancel();
    _ironwoodHeightTimer = null;
    _noteMigration = null;
    _ironwoodMigrationSub = null;
    _ironwoodRunDone = null;
    try {
      if (cancelRun && migration != null) {
        try {
          await migration.cancel();
        } catch (e) {
          printV("ironwood migration cancel: $e");
        }
      }
      if (done != null) {
        await done.future;
      }
    } finally {
      try {
        await sub?.cancel();
      } catch (e) {
        printV("ironwood migration subscription: $e");
      }
      if ((done == null || done.isCompleted) &&
          migration != null &&
          identical(_activeIronwoodMigration, migration)) {
        _activeIronwoodMigration = null;
      }
      _stoppingIronwoodMigration = false;
    }
  }

  Future<void> _updateIronwoodActive() async {
    if (!hasLwdUrl) {
      return;
    }

    bool? active;
    try {
      active = await runWithCoin(
        accountId: accountId,
        func: (final coin) => zkool_network.isIronwoodActive(c: coin),
      );
    } catch (e) {
      printV("isIronwoodActive: $e");
    }

    if (active == null && networkFor(walletInfo) == ZcashNetwork.regtest) {
      try {
        final height = await runWithCoin(
          accountId: accountId,
          func: (final coin) => zkool_network.getCurrentHeight(c: coin),
        );
        active = height >= ZcashNetwork.regtestNu63Height;
        printV("regtest ironwood inferred from height $height: $active");
      } catch (e) {
        printV("regtest height check failed: $e");
      }
    }

    if (active == null) {
      return;
    }

    ironwoodActive = active;
    runInAction(() => walletAddresses.setIronwoodActive(active!));
    printV("ironwoodActive=$active (account $accountId)");
  }

  Future<void> _refreshBalance({
    required final bool runAutoShield,
    final bool runIronwoodMigrate = true,
  }) async {
    try {
      await _updateIronwoodActive();

      if (!isHardwareWallet && !isQrSigner) {
        if (runAutoShield) {
          await _autoShield();
        }

        if (runIronwoodMigrate) {
          await _ironwoodMigrate();
        }
      }

      final (bal, sweepable, migratableOrchard) = await runWithCoin(
        accountId: accountId,
        func: (final coin) async => (
          await zkool_sync.balance(account: accountId, c: coin),
          await _sweepableTotal(coin, accountId),
          await _migratableOrchardTotal(coin, accountId),
        ),
      );

      // 0 - transparent, 1 - sapling, 2 - orchard, 3 - ironwood
      final orchard = bal.field0.length > 2 ? bal.field0[2] : BigInt.zero;
      final ironwood = bal.field0.length > 3 ? bal.field0[3] : BigInt.zero;

      // After NU6.3, Orchard notes are migrated to Ironwood - show them as unconfirmed.
      // Transparent/sapling uses the shield floor; orchard uses zkool's migrate minimum.
      final BigInt availableAmount;
      final BigInt unavailableAmount;
      final sweepableUnavailable =
          sweepable <= BigInt.from(_autoShieldMinSweep) ? BigInt.zero : sweepable;
      if (ironwoodActive == true && orchard > BigInt.zero) {
        availableAmount = ironwood;
        unavailableAmount = migratableOrchard + sweepableUnavailable;
      } else {
        availableAmount = orchard + ironwood;
        unavailableAmount = sweepableUnavailable;
      }

      final notShowSweepable = _lastAutoShieldAt?.isAfter(
          DateTime.now().subtract(const Duration(seconds: 75))) == true;
      runInAction(() {
        _orchardMigratable =
            ironwoodActive == true && migratableOrchard > BigInt.zero;
        balance[currency] = ZcashBalance(
          Money(availableAmount, currency),
          notShowSweepable ? Money.zero(currency) : Money(unavailableAmount, currency),
          frozen: Money.zero(currency),
        );
      });
    } catch (e, stackTrace) {
      printV("Balance update error: $e");
      printV("Stack trace: $stackTrace");
    }
  }

  @override
  @action
  Future<void> updateBalance({bool runAutoShield = true, bool runIronwoodMigrate = true}) =>
      _refreshBalance(runAutoShield: runAutoShield, runIronwoodMigrate: runIronwoodMigrate);

  @override
  Future<bool> verifyMessage(
    final String message,
    final String signature, {
    final String? address = null,
  }) {
    throw UnimplementedError();
  }

  @override
  late ZcashWalletAddresses walletAddresses = ZcashWalletAddresses(accountId, walletInfo);

  static Future<ZcashWallet> create(final WalletCredentials credentials) async {
    final network = networkForCredentials(credentials);
    await $init(network: network);
    credentials.walletInfo?.network = network.value;
    final newWalletCredentials = credentials as ZcashNewWalletCredentials;

    String mnemonic;
    if (newWalletCredentials.mnemonic?.isNotEmpty == true) {
      mnemonic = newWalletCredentials.mnemonic!;
    } else {
      final strength = (newWalletCredentials.seedPhraseLength == 24) ? 256 : 128;
      mnemonic = bip39.generateMnemonic(strength: strength);
    }

    final birthHeight = await birthHeightForNetwork(network);

    final accountId = await restoreZcashWalletFromSeed(
      name: credentials.name,
      seed: mnemonic,
      passphrase: newWalletCredentials.passphrase,
      birthHeight: birthHeight,
    );
    await saveAccountId(credentials.name, accountId);
    final wallet = await open(
      name: credentials.name,
      password: credentials.password!,
      walletInfo: credentials.walletInfo!,
    );
    await wallet.init();
    return wallet;
  }

  static Future<ZcashWallet> restore(final WalletCredentials credentials) async {
    final network = networkForCredentials(credentials);
    await $init(network: network);
    credentials.walletInfo?.network = network.value;
    final fromSeedCredentials = credentials as ZcashFromSeedWalletCredentials;
    final String? seed = fromSeedCredentials.seed;
    if (seed == null || seed.isEmpty) {
      throw BadMnemonicException('Seed phrase is required for wallet restoration');
    }

    final accountId = await restoreZcashWalletFromSeed(
      name: credentials.name,
      seed: seed,
      passphrase: fromSeedCredentials.passphrase,
      birthHeight: credentials.height!,
    );
    await saveAccountId(credentials.name, accountId);
    final wallet = await open(
      name: credentials.name,
      password: credentials.password!,
      walletInfo: credentials.walletInfo!,
    );
    await wallet.init();
    return wallet;
  }

  static Future<ZcashWallet> restoreKeys(final WalletCredentials credentials) async {
    final network = networkForCredentials(credentials);
    await $init(network: network);
    credentials.walletInfo?.network = network.value;
    final fromKeysCredentials = credentials as ZcashFromKeysWalletCredentials;
    final String? keys = fromKeysCredentials.privateKey;
    if (keys == null || keys.isEmpty) {
      throw BadKeysException('Key is required for wallet restoration');
    }

    final zcashSecretExtendedKeyRegex = RegExp(r'^secret-extended-key-main1[a-z0-9]+$');
    if (keys.startsWith('uview')) {
      final height = (credentials.height ?? 0) > 0
          ? credentials.height!
          : (network == ZcashNetwork.mainnet ? 419200 : 280000);
      final accountId = await newAccount(
        name: credentials.name,
        height: height,
        seed: keys,
        passphrase: "",
        hw: 0,
        aIndex: fromKeysCredentials.accountIndex,
      );
      await saveAccountId(credentials.name, accountId);
      final wallet = await open(
        name: credentials.name,
        password: credentials.password!,
        walletInfo: credentials.walletInfo!,
      );
      await wallet.init();
      return wallet;
    }
    if (!zcashSecretExtendedKeyRegex.hasMatch(keys)) {
      throw BadKeysException('Key is not in secret-extended-key-main1 format');
    }

    final accountId = await restoreZcashWalletFromSeed(
      name: credentials.name,
      seed: keys,
      passphrase: fromKeysCredentials.passphrase,
      birthHeight: credentials.height!,
    );
    await saveAccountId(credentials.name, accountId);
    final wallet = await open(
      name: credentials.name,
      password: credentials.password!,
      walletInfo: credentials.walletInfo!,
    );
    await wallet.init();
    printV("height: ${credentials.height}");
    return wallet;
  }

  static Future<ZcashWallet> restoreFromHardwareWallet(ZcashRestoreWalletFromHardware credentials) async {
    final network = networkForCredentials(credentials);
    await $init(network: network);
    credentials.walletInfo?.network = network.value;

    final service = credentials.hardwareWalletService;
    if (service is! ZcashHardwareWalletService) {
      throw Exception("A Ledger connection is required to restore a Zcash hardware wallet");
    }

    final accounts = await service
        .withCoin(zkool_coin.Coin(defaultCoin: network.networkIndex))
        .getAvailableAccounts(index: credentials.accountIndex, limit: 1);
    final ufvk = accounts.firstOrNull?.xpub;
    if (ufvk == null || ufvk.isEmpty) {
      throw Exception("The Ledger did not return a viewing key");
    }

    final height = (credentials.height ?? 0) > 0
        ? credentials.height!
        : (network == ZcashNetwork.mainnet ? 419200 : 280000);

    final accountId = await newAccount(
      name: credentials.name,
      height: height,
      seed: ufvk,
      passphrase: "",
      hw: 2,
      aIndex: credentials.accountIndex,
    );
    await saveAccountId(credentials.name, accountId);
    final wallet = await open(
      name: credentials.name,
      password: credentials.password!,
      walletInfo: credentials.walletInfo!,
    );

    wallet.hardwareWalletService = service;
    await wallet.init();
    printV("ledger account $accountId paired from height $height");
    return wallet;
  }

  static Future<ZcashWallet> open({
    required final String name,
    required final String password,
    required final WalletInfo walletInfo,
  }) async {
    final network = networkFor(walletInfo);
    await $init(network: network);
    // if (password.isNotEmpty) {
    //   setDbPasswd(coin, password);
    // }
    final accountId = await getZcashAccountIdForName(name);
    if (accountId == null) {
      throw ZcashAccountException("accountId is null");
    }
    final wallet = ZcashWallet(
      walletInfo,
      await walletInfo.getDerivationInfo(),
      accountId: accountId,
    );
    await wallet._initKeys();
    return wallet;
  }

  static Future<int> restoreZcashWalletFromSeed({
    required final String name,
    required final String seed,
    required final String? passphrase,
    required final int birthHeight,
  }) async {
    // if (passphrase?.isNotEmpty == true) {
    //   passphrase = passphrase!.replaceAll(" ", "_");
    //   seed = "${seed} ${passphrase}";
    // }

    final accountId = await newAccount(
      name: name,
      height: birthHeight,
      seed: seed,
      passphrase: passphrase ?? '',
    );
    return accountId;
  }

  static Future<int?> getLegacyZcashAccountIdForName(final String name) async {
    final wPath = (await pathForWallet(name: name, type: _type));
    final f = File(wPath);
    if (!f.existsSync()) {
      final accs = await zkool_account.listAccounts(c: c);
      for (final acc in accs) {
        if (acc.name == name) {
          return acc.id;
        }
      }
    }
    final content = f.readAsStringSync();
    return int.tryParse(content.trim());
  }

  static Future<int?> getZcashAccountIdForName(final String name) async {
    final wPath = (await pathForWallet(name: name, type: _type)) + ".v2";
    final f = File(wPath);
    if (!f.existsSync()) {
      final accs = await zkool_account.listAccounts(c: c);
      for (final acc in accs) {
        if (acc.name == name) {
          return acc.id;
        }
      }
    }
    final content = f.readAsStringSync();
    return int.tryParse(content.trim());
  }

  static Future<void> saveAccountId(final String name, final int accountId) async {
    final wPath = (await pathForWallet(name: name, type: _type)) + ".v2";
    final dirName = Directory(wPath).parent.path;
    if (!Directory(dirName).existsSync()) {
      Directory(dirName).createSync(recursive: true);
    }
    final f = File(wPath);
    f.writeAsStringSync(accountId.toString());
  }

  static WalletType get _type => WalletType.zcash;

  static ZcashNetwork networkFor(final WalletInfo? walletInfo) =>
      ZcashNetwork.fromName(walletInfo?.network ?? ZcashNetwork.mainnet.value);

  static ZcashNetwork networkForCredentials(final WalletCredentials credentials) {
    if (credentials is ZcashNewWalletCredentials) {
      return ZcashNetwork.fromIndex(credentials.network);
    }
    if (credentials is ZcashFromSeedWalletCredentials) {
      return ZcashNetwork.fromIndex(credentials.network);
    }
    if (credentials is ZcashFromKeysWalletCredentials) {
      return ZcashNetwork.fromIndex(credentials.network);
    }
    return ZcashNetwork.mainnet;
  }

  static Future<int> birthHeightForNetwork(final ZcashNetwork network) async {
    if (network != ZcashNetwork.mainnet) {
      return 1;
    }
    return ZcashHeight.getBlockHeightByTime(DateTime.now());
  }

  static Future<String> getDbDataPath({final ZcashNetwork network = ZcashNetwork.mainnet}) async {
    final pathForWalletType = await pathForWalletTypeDir(type: _type);
    final dbDataPath = "${pathForWalletType}/${network.dbFileName}";
    if (!Directory(pathForWalletType).existsSync()) {
      Directory(pathForWalletType).createSync(recursive: true);
    }
    return dbDataPath;
  }

  static Future<String> getDbDataPathLegacyYwallet() async {
    final pathForWalletType = await pathForWalletTypeDir(type: _type);
    final dbDataPath = "${pathForWalletType}/zec.db";
    if (!Directory(pathForWalletType).existsSync()) {
      Directory(pathForWalletType).createSync(recursive: true);
    }
    return dbDataPath;
  }

  static bool _initialized = false;
  static bool _rustInitialized = false;
  static ZcashNetwork? _activeNetwork;

  static void unlockDatabase(final String password) {
    _password = password;
  }

  static var c = zkool_coin.Coin();
  static var _hasLwdUrl = false;
  static bool get hasLwdUrl => _hasLwdUrl;

  static String? _password;
  static Future<void> ensureRustLib() async {
    if (!_rustInitialized) {
      await zkool_frb.RustLib.init();
      _rustInitialized = true;
    }
  }
  static Future<void> $init({final ZcashNetwork network = ZcashNetwork.mainnet}) async {
    await ensureRustLib();
    if (_initialized && _activeNetwork == network) {
      return;
    }
    printV(r".$init($network)");
    ZcashMempoolService.instance.onAccountsUpdated = (final accountIds) {
      for (final accountId in accountIds) {
        unawaited(refreshWalletForAccount(accountId));
      }
    };
    final dbFile = File(await getDbDataPath(network: network));
    final ywalletDbFile = File(await getDbDataPathLegacyYwallet());
    await zkool_network.initDatadir(directory: dbFile.parent.path);
    c = await c.openDatabase(dbFilepath: dbFile.path, password: null);
    printV("initWallet: ${dbFile.path}");
    if (_password == null) {
      throw WalletLockedException();
    }
    if (!dbFile.existsSync()) {
      //TODO(mrcyjanek): copy-encrypt
    }
    if (!ywalletDbFile.existsSync()) {
      //TODO(mrcyjanek): migrate to zkool
    }

    _activeNetwork = network;
    _initialized = true;
  }

  static Future<int> getHeightByDate(final DateTime date) async {
    final height = await ZcashHeight.getBlockHeightByTime(date);
    return height;
  }

  static Future<int> newAccount({
    required final String name,
    required final int height,
    required final String seed,
    required final String passphrase,
    final int hw = 0,
    final int aIndex = 0,
  }) =>
      zkool_account.newAccount(
        na: zkool_account.NewAccount(
          name: name,
          restore: true,
          passphrase: passphrase,
          key: seed,
          aindex: aIndex,
          birth: height,
          folder: '',
          useInternal: true,
          internal: false,
          hw: hw,
        ),
        c: c,
      );

  static final runWithCoinMutex = Mutex();
  static int runWithCoinCount = 0;

  static Future<T> withSharedCoinLock<T>(final FutureOr<T> Function() func) async {
    await runWithCoinMutex.acquire();
    try {
      return await func();
    } finally {
      runWithCoinMutex.release();
    }
  }

  static FutureOr<T> runWithCoin<T>({
    required final int accountId,
    required final FutureOr<T> Function(zkool_coin.Coin c) func,
  }) async {
    await runWithCoinMutex.acquire();
    final coin = c;
    runWithCoinCount++;
    printV("run with coin: $runWithCoinCount (account $accountId)");
    try {
      return await func(coin);
    } finally {
      runWithCoinMutex.release();
      runWithCoinCount--;
    }
  }
}
