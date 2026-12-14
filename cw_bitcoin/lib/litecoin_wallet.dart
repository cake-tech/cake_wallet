import 'dart:async';
import 'dart:convert';
import "dart:io";
import 'dart:math';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/bitcoin_transaction_credentials.dart';
import "package:cw_bitcoin/electrum_wallet_exceptions.dart";
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/cake_hive.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/mweb_utxo.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/node.dart';
import 'package:cw_mweb/mwebd.pbgrpc.dart';
import 'package:fixnum/fixnum.dart';
import 'package:cw_core/utils/bip39_seed.dart';
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:bitcoin_base/src/crypto/keypair/sign_utils.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:blockchain_utils/signer/ecdsa_signing_key.dart';
import 'package:convert/convert.dart' as convert;
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_mnemonic.dart';
import 'package:cw_bitcoin/bitcoin_transaction_priority.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import 'package:cw_bitcoin/electrum_balance.dart';
import 'package:cw_bitcoin/electrum_derivations.dart';
import 'package:cw_bitcoin/electrum_transaction_info.dart';
import 'package:cw_bitcoin/electrum_wallet.dart';
import 'package:cw_bitcoin/electrum_wallet_snapshot.dart';
import 'package:cw_bitcoin/unknown_derivation.dart';
import 'package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart';
import 'package:cw_bitcoin/litecoin_wallet_addresses.dart';
import 'package:cw_bitcoin/output_ordering.dart';
import 'package:cw_bitcoin/pending_bitcoin_transaction.dart';
import 'package:cw_bitcoin/psbt/transaction_builder.dart';
import 'package:cw_bitcoin/utils.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/encryption_file_utils.dart';
import 'package:cw_core/output_info.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_priority.dart';
import 'package:cw_core/unspent_coins_info.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_keys_file.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_mweb/cw_mweb.dart';
import 'package:flutter/foundation.dart';
import 'package:grpc/grpc.dart';
import 'package:hive/hive.dart';
import 'package:mobx/mobx.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/ecc/curves/secp256k1.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ur/cbor_lite.dart';
import 'package:ur/ur.dart';
import 'package:ur/ur_decoder.dart';

part 'litecoin_wallet.g.dart';

class LitecoinWallet = LitecoinWalletBase with _$LitecoinWallet;

abstract class LitecoinWalletBase extends ElectrumWallet with Store {
  LitecoinWalletBase({
    required String password,
    required WalletInfo walletInfo,
    required DerivationInfo derivationInfo,
    required Box<UnspentCoinsInfo> unspentCoinsInfo,
    required EncryptionFileUtils encryptionFileUtils,
    Uint8List? seedBytes,
    String? mnemonic,
    String? xpub,
    this.scanSecretOverride,
    this.spendPubkeyOverride,
    String? passphrase,
    String? addressPageType,
    List<BitcoinAddressRecord>? initialAddresses,
    List<BitcoinAddressRecord>? initialMwebAddresses,
    ElectrumBalance? initialBalance,
    Map<String, int>? initialRegularAddressIndex,
    Map<String, int>? initialChangeAddressIndex,
    int? initialMwebHeight,
    bool? alwaysScan,
  }) : super(
          mnemonic: mnemonic,
          password: password,
          passphrase: passphrase,
          xpub: xpub,
          walletInfo: walletInfo,
          derivationInfo: derivationInfo,
          unspentCoinsInfo: unspentCoinsInfo,
          network: LitecoinNetwork.mainnet,
          initialAddresses: initialAddresses,
          initialBalance: initialBalance,
          seedBytes: seedBytes,
          encryptionFileUtils: encryptionFileUtils,
          currency: CryptoCurrency.ltc,
          alwaysScan: alwaysScan,
        ) {
    if (seedBytes != null) {
      mwebHd =
          Bip32Slip10Secp256k1.fromSeed(seedBytes).derivePath("m/1000'") as Bip32Slip10Secp256k1;
      mwebEnabled = alwaysScan ?? false;
    } else if (scanSecretOverride != null && spendPubkeyOverride != null) {
      mwebHd = null;
      mwebEnabled = alwaysScan ?? false;
    } else {
      mwebHd = null;
      mwebEnabled = false;
    }
    walletAddresses = LitecoinWalletAddresses(
      walletInfo,
      initialAddresses: initialAddresses,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      initialMwebAddresses: initialMwebAddresses,
      accounts: accounts,
      network: network,
      mwebHd: mwebHd,
      mwebEnabled: mwebEnabled,
      scanSecretOverride: scanSecretOverride,
      spendPubkeyOverride: spendPubkeyOverride,
      isHardwareWallet: walletInfo.isHardwareWallet,
    );
    autorun((_) {
      this.walletAddresses.isEnabledAutoGenerateSubaddress = this.isEnabledAutoGenerateSubaddress;
    });
    reaction((_) => mwebSyncStatus, (status) async {
      if (mwebSyncStatus is FailedSyncStatus) {
        // we failed to connect to mweb, check if we are connected to the litecoin node:
        late int nodeHeight;
        try {
          nodeHeight = await electrumClient.getCurrentBlockChainTip() ?? 0;
        } catch (_) {
          nodeHeight = 0;
        }

        if (nodeHeight == 0) {
          // we aren't connected to the litecoin node, so the current electrum_wallet reactions will take care of this case for us
        } else {
          // we're connected to the litecoin node, but we failed to connect to mweb, try again after a few seconds:
          await CwMweb.stop();
          await Future.delayed(const Duration(seconds: 5));
          startSync();
        }
      } else if (mwebSyncStatus is SyncingSyncStatus) {
        syncStatus = mwebSyncStatus;
      } else if (mwebSyncStatus is SyncronizingSyncStatus) {
        if (syncStatus is! SyncronizingSyncStatus) {
          syncStatus = mwebSyncStatus;
        }
      } else if (mwebSyncStatus is SyncedSyncStatus) {
        if (syncStatus is! SyncedSyncStatus) {
          syncStatus = mwebSyncStatus;
        }
      }
    });
  }

  late final Bip32Slip10Secp256k1? mwebHd;
  late final Box<MwebUtxo> mwebUtxosBox;
  Timer? _syncTimer;
  Timer? _feeRatesTimer;
  Timer? _processingTimer;
  StreamSubscription<Utxo>? _utxoStream;
  late bool mwebEnabled;
  bool processingUtxos = false;

  @observable
  SyncStatus mwebSyncStatus = NotConnectedSyncStatus();

  @override
  bool get hasRescan => true;

  @override
  bool get hasBlockSync => mwebEnabled && (Platform.isIOS || Platform.isAndroid);

  final String? scanSecretOverride;
  final String? spendPubkeyOverride;
  List<int> get scanSecret => (scanSecretOverride != null && scanSecretOverride?.isNotEmpty == true)
      ? hex.decode(scanSecretOverride!)
      : mwebHd?.childKey(Bip32KeyIndex(0x80000000)).privateKey.privKey.raw ?? List.filled(32, 0);

  List<int> get spendSecret =>
      mwebHd?.childKey(Bip32KeyIndex(0x80000001)).privateKey.privKey.raw ?? List.filled(32, 0);

  static Future<LitecoinWallet> create(
      {required String mnemonic,
      required String password,
      required WalletInfo walletInfo,
      required DerivationInfo derivationInfo,
      required Box<UnspentCoinsInfo> unspentCoinsInfo,
      required EncryptionFileUtils encryptionFileUtils,
      String? passphrase,
      String? addressPageType,
      List<BitcoinAddressRecord>? initialAddresses,
      List<BitcoinAddressRecord>? initialMwebAddresses,
      ElectrumBalance? initialBalance,
      Map<String, int>? initialRegularAddressIndex,
      Map<String, int>? initialChangeAddressIndex}) async {
    late Uint8List seedBytes;

    switch (derivationInfo.derivationType) {
      case DerivationType.bip39:
        seedBytes = bip39MnemonicToSeed(mnemonic, passphrase: passphrase ?? "");
        break;
      case DerivationType.electrum:
      default:
        seedBytes = await mnemonicToSeedBytes(mnemonic, passphrase: passphrase ?? "");
        break;
    }
    return LitecoinWallet(
      mnemonic: mnemonic,
      password: password,
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      unspentCoinsInfo: unspentCoinsInfo,
      initialAddresses: initialAddresses,
      initialMwebAddresses: initialMwebAddresses,
      initialBalance: initialBalance,
      encryptionFileUtils: encryptionFileUtils,
      passphrase: passphrase,
      seedBytes: seedBytes,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      addressPageType: addressPageType,
    );
  }

  @override
  WalletKeysData get walletKeysData => WalletKeysData(
      mnemonic: seed,
      xPub: xpub,
      passphrase: passphrase,
      scanSecret: scanSecretOverride,
      spendPubkey: spendPubkeyOverride);

  static Future<LitecoinWallet> open({
    required String name,
    required WalletInfo walletInfo,
    required Box<UnspentCoinsInfo> unspentCoinsInfo,
    required String password,
    required EncryptionFileUtils encryptionFileUtils,
  }) async {
    final hasKeysFile = await WalletKeysFile.hasKeysFile(name, walletInfo.type);

    ElectrumWalletSnapshot? snp = null;

    try {
      snp = await ElectrumWalletSnapshot.load(
        encryptionFileUtils,
        name,
        walletInfo.type,
        password,
        LitecoinNetwork.mainnet,
      );
    } catch (e) {
      if (!hasKeysFile) rethrow;
    }

    final WalletKeysData keysData;
    // Migrate wallet from the old scheme to then new .keys file scheme
    if (!hasKeysFile) {
      keysData =
          WalletKeysData(mnemonic: snp!.mnemonic, xPub: snp.xpub, passphrase: snp.passphrase);
    } else {
      keysData = await WalletKeysFile.readKeysFile(
        name,
        walletInfo.type,
        password,
        encryptionFileUtils,
      );
    }

    final derivationInfo = await walletInfo.getDerivationInfo();
    // set the default if not present:
    derivationInfo.derivationType ??= snp?.derivationType ?? DerivationType.electrum;
    if (derivationInfo.derivationType == DerivationType.unknown) {
      resolveUnknownDerivation(
        derivationInfo,
        walletType: walletInfo.type,
        mnemonic: keysData.mnemonic,
        snapshotPath: snp?.derivationPath,
        snapshotType: snp?.derivationType,
      );
    } else {
      derivationInfo.derivationPath ??= snp?.derivationPath ?? electrum_path;
    }

    Uint8List? seedBytes = null;
    final mnemonic = keysData.mnemonic;
    final passphrase = keysData.passphrase;

    if (mnemonic != null) {
      switch (derivationInfo.derivationType) {
        case DerivationType.bip39:
          seedBytes = bip39MnemonicToSeed(mnemonic, passphrase: passphrase ?? "");
          break;
        case DerivationType.electrum:
        default:
          seedBytes = await mnemonicToSeedBytes(mnemonic, passphrase: passphrase ?? "");
          break;
      }
    }
    await derivationInfo.save();

    return LitecoinWallet(
      mnemonic: keysData.mnemonic,
      xpub: keysData.xPub,
      scanSecretOverride: keysData.scanSecret,
      spendPubkeyOverride: keysData.spendPubkey,
      password: password,
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      unspentCoinsInfo: unspentCoinsInfo,
      initialAddresses: snp?.addresses,
      initialMwebAddresses: snp?.mwebAddresses,
      initialBalance: snp?.balance,
      seedBytes: seedBytes,
      passphrase: passphrase,
      encryptionFileUtils: encryptionFileUtils,
      initialRegularAddressIndex: snp?.regularAddressIndex,
      initialChangeAddressIndex: snp?.changeAddressIndex,
      addressPageType: snp?.addressPageType,
      alwaysScan: snp?.alwaysScan,
    );
  }

  Future<void> waitForMwebAddresses() async {
    printV("waitForMwebAddresses() called!");
    // ensure that we have the full 1000 mweb addresses generated before continuing:
    // should no longer be needed, but leaving here just in case
    await (walletAddresses as LitecoinWalletAddresses).ensureMwebAddressUpToIndexExists(1020);
  }

  @action
  @override
  Future<void> connectToNode({required Node node}) async {
    await super.connectToNode(node: node);

    final prefs = await SharedPreferences.getInstance();
    final mwebNodeUri = prefs.getString("mwebNodeUri") ?? "ltc-electrum.cakewallet.com:9333";
    await CwMweb.setNodeUriOverride(mwebNodeUri);
  }

  @action
  @override
  Future<void> startSync() async {
    printV("startSync() called!");
    printV("STARTING SYNC - MWEB ENABLED: $mwebEnabled");
    if (!mwebEnabled) {
      try {
        // in case we're switching from a litecoin wallet that had mweb enabled
        CwMweb.stop();
      } catch (_) {}
      super.startSync();
      return;
    }

    if (mwebSyncStatus is SyncronizingSyncStatus) {
      return;
    }

    printV("STARTING SYNC - MWEB ENABLED: $mwebEnabled");
    _syncTimer?.cancel();
    try {
      mwebSyncStatus = SyncronizingSyncStatus();
      try {
        await subscribeForUpdates();
      } catch (e) {
        printV("failed to subscribe for updates: $e");
      }
      await checkIfBatchSupported();
      updateFeeRates();
      _feeRatesTimer?.cancel();
      _feeRatesTimer =
          Timer.periodic(const Duration(minutes: 1), (timer) async => await updateFeeRates());

      printV("START SYNC FUNCS");
      await waitForMwebAddresses();
      unawaited(updateAllUnspents().catchError((Object e) => printV("early unspents refresh: $e")));
      await processMwebUtxos();
      await updateTransactions();
      await updateUnspent();
      await updateBalance();
    } catch (e) {
      printV("failed to start mweb sync: $e");
      syncStatus = FailedSyncStatus();
      return;
    }

    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(milliseconds: 3000), (timer) async {
      if (mwebSyncStatus is FailedSyncStatus) {
        _syncTimer?.cancel();
        return;
      }

      final nodeHeight =
          await electrumClient.getCurrentBlockChainTip() ?? 0; // current block height of our node

      if (nodeHeight == 0) {
        // we aren't connected to the ltc node yet
        if (mwebSyncStatus is! NotConnectedSyncStatus) {
          mwebSyncStatus = FailedSyncStatus(error: "litecoin node isn't connected");
        }
        return;
      }

      // update the current chain tip so that confirmation calculations are accurate:
      currentChainTip = nodeHeight;

      final resp = await CwMweb.status(StatusRequest());

      try {
        if (resp.blockHeaderHeight < nodeHeight) {
          int h = resp.blockHeaderHeight;
          mwebSyncStatus = SyncingSyncStatus(nodeHeight - h, h / nodeHeight);
        } else if (resp.mwebHeaderHeight < nodeHeight) {
          int h = resp.mwebHeaderHeight;
          mwebSyncStatus = SyncingSyncStatus(nodeHeight - h, h / nodeHeight);
        } else if (resp.mwebUtxosHeight < nodeHeight) {
          mwebSyncStatus = SyncingSyncStatus(1, 0.999);
        } else {
          bool confirmationsUpdated = false;
          if (resp.mwebUtxosHeight > walletInfo.restoreHeight) {
            await walletInfo.updateRestoreHeight(resp.mwebUtxosHeight);
            await checkMwebUtxosSpent();
            // update the confirmations for each transaction:
            final utxosToDelete = <String>{};
            for (final tx in transactionHistory.transactions.values) {
              if (tx.height == null || tx.height == 0) {
                // update with first confirmation on next block since it hasn't been confirmed yet:
                tx.height = resp.mwebUtxosHeight;
                continue;
              }

              final confirmations = (resp.mwebUtxosHeight - tx.height!) + 1;

              // if the confirmations haven't changed, skip updating:
              if (tx.confirmations == confirmations) continue;

              // if an outgoing tx is now confirmed, delete the utxo from the box (delete the unspent coin):
              if (confirmations >= 2 &&
                  tx.direction == TransactionDirection.outgoing &&
                  tx.unspents != null) {
                for (var coin in tx.unspents!) {
                  if (mwebUtxosBox.containsKey(coin.address)) {
                    utxosToDelete.add(coin.address);
                  }
                }
              }

              tx.confirmations = confirmations;
              tx.isPending = false;
              transactionHistory.addOne(tx);
              confirmationsUpdated = true;
            }
            for (final key in utxosToDelete) {
              printV("deleting utxo $key");
              await mwebUtxosBox.delete(key);
            }
            if (confirmationsUpdated) {
              await transactionHistory.save();
              await updateTransactions();
            }
          }

          // prevent unnecessary reaction triggers:
          if (mwebSyncStatus is! SyncedSyncStatus) {
            // mwebd is synced, but we could still be processing incoming utxos:
            if (!processingUtxos) {
              mwebSyncStatus = SyncedSyncStatus();
            }
          }
          return;
        }
      } catch (e) {
        printV("error syncing: $e");
        mwebSyncStatus = FailedSyncStatus(error: e.toString());
      }
    });
  }

  @action
  @override
  Future<void> stopSync() async {
    printV("stopSync() called!");
    _syncTimer?.cancel();
    _utxoStream?.cancel();
    _feeRatesTimer?.cancel();
    await CwMweb.stop();
    printV("stopped syncing!");
  }

  Future<void> initMwebUtxosBox() async {
    final boxName = "${walletInfo.name.replaceAll(" ", "_")}_${MwebUtxo.boxName}";

    mwebUtxosBox = await CakeHive.openBox<MwebUtxo>(boxName);
  }

  static Future<void> copyMwebBox({
    required String fromName,
    required String toName,
  }) async {
    final oldBoxName = "${fromName.replaceAll(" ", "_")}_${MwebUtxo.boxName}";
    final newBoxName = "${toName.replaceAll(" ", "_")}_${MwebUtxo.boxName}";
    if (oldBoxName == newBoxName) return;

    final oldBox = await CakeHive.openBox<MwebUtxo>(oldBoxName);
    final newBox = await CakeHive.openBox<MwebUtxo>(newBoxName);
    for (final key in oldBox.keys) {
      final utxo = oldBox.get(key)!;
      await newBox.put(
        key,
        MwebUtxo(
          height: utxo.height,
          value: utxo.value,
          address: utxo.address,
          outputId: utxo.outputId,
          blockTime: utxo.blockTime,
          spent: utxo.spent,
        ),
      );
    }
  }

  static Future<void> deleteMwebBox(String name) async {
    final boxName = "${name.replaceAll(" ", "_")}_${MwebUtxo.boxName}";
    final box = await CakeHive.openBox<MwebUtxo>(boxName);
    await box.deleteFromDisk();
  }

  @action
  @override
  Future<void> rescan({
    required int height,
    int? chainTip,
    ScanData? scanData,
    bool? doSingleScan,
    bool? usingElectrs,
  }) async {
    _syncTimer?.cancel();
    await walletInfo.updateRestoreHeight(height);

    // go through mwebUtxos and clear any that are above the new restore height:
    if (height == 0) {
      await mwebUtxosBox.clear();
      transactionHistory.clear();
    } else {
      for (final utxo in mwebUtxosBox.values) {
        if (utxo.height > height) {
          await mwebUtxosBox.delete(utxo.outputId);
        }
      }
      // TODO: remove transactions that are above the new restore height!
    }

    // reset coin balances and txCount to 0:
    unspentCoins.forEach((coin) {
      if (coin.bitcoinAddressRecord is! BitcoinSilentPaymentAddressRecord)
        coin.bitcoinAddressRecord.balance = 0;
      coin.bitcoinAddressRecord.txCount = 0;
    });

    for (var addressRecord in walletAddresses.allAddresses) {
      addressRecord.balance = 0;
      addressRecord.txCount = 0;
    }

    await startSync();
  }

  @override
  Future<void> init() async {
    await super.init();
    await initMwebUtxosBox();
  }

  Future<void> handleIncoming(MwebUtxo utxo) async {
    printV("handleIncoming() called!");
    final status = await CwMweb.status(StatusRequest());
    var date = DateTime.now();
    var confirmations = 0;
    if (utxo.height > 0) {
      date = DateTime.fromMillisecondsSinceEpoch(utxo.blockTime * 1000);
      confirmations = status.blockHeaderHeight - utxo.height + 1;
    }
    var tx = transactionHistory.transactions.values
        .firstWhereOrNull((tx) => tx.outputAddresses?.contains(utxo.outputId) ?? false);

    if (tx == null) {
      tx = ElectrumTransactionInfo(
        WalletType.litecoin,
        id: utxo.outputId,
        height: utxo.height,
        amount: Money.fromInt(utxo.value, currency),
        fee: Money.zero(currency),
        direction: TransactionDirection.incoming,
        isPending: utxo.height == 0,
        date: date,
        confirmations: confirmations,
        inputAddresses: [],
        outputAddresses: [utxo.outputId],
        isReplaced: false,
      );
    } else {
      if (tx.confirmations != confirmations || tx.height != utxo.height) {
        tx.height = utxo.height;
        tx.confirmations = confirmations;
        tx.isPending = utxo.height == 0;
      }
    }

    bool isNew = transactionHistory.transactions[tx.id] == null;

    if (!(tx.outputAddresses?.contains(utxo.address) ?? false)) {
      tx.outputAddresses?.add(utxo.address);
      isNew = true;
    }

    if (isNew) {
      final addressRecord = walletAddresses.allAddresses
          .firstWhereOrNull((addressRecord) => addressRecord.address == utxo.address);
      if (addressRecord == null) {
        printV("we don't have this address in the wallet! ${utxo.address}");
        return;
      }

      // update the txCount:
      addressRecord.txCount++;
      addressRecord.balance += utxo.value.toInt();
      addressRecord.setAsUsed();
    }

    transactionHistory.addOne(tx);

    if (isNew) {
      // update the unconfirmed balance when a new tx is added:
      // we do this after adding the tx to the history so that sub address balances are updated correctly
      // (since that calculation is based on the tx history)
      await updateBalance();
    }
  }

  Future<void> processMwebUtxos() async {
    printV("processMwebUtxos() called!");
    if (!mwebEnabled) {
      return;
    }

    int restoreHeight = walletInfo.restoreHeight;
    printV("SCANNING FROM HEIGHT: $restoreHeight");
    final req = UtxosRequest(scanSecret: scanSecret, fromHeight: restoreHeight);

    // process new utxos as they come in:
    await _utxoStream?.cancel();
    ResponseStream<Utxo>? responseStream = await CwMweb.utxos(req);
    if (responseStream == null) {
      throw ElectrumResponseException("failed to get utxos stream!");
    }
    _utxoStream = responseStream.listen(
      (Utxo sUtxo) async {
        // we're processing utxos, so our balance could still be inaccurate:
        if (mwebSyncStatus is! SyncronizingSyncStatus && mwebSyncStatus is! SyncingSyncStatus) {
          mwebSyncStatus = SyncronizingSyncStatus();
          processingUtxos = true;
          _processingTimer?.cancel();
          _processingTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
            processingUtxos = false;
            timer.cancel();
          });
        }

        final utxo = MwebUtxo(
          address: sUtxo.address,
          blockTime: sUtxo.blockTime,
          height: sUtxo.height,
          outputId: sUtxo.outputId,
          value: sUtxo.value.toInt(),
        );

        if (mwebUtxosBox.containsKey(utxo.outputId)) {
          // we've already stored this utxo, skip it:
          // but do update the utxo height if it's somehow different:
          final existingUtxo = mwebUtxosBox.get(utxo.outputId);
          if (existingUtxo!.height != utxo.height) {
            printV(
                "updating utxo height for $utxo.outputId: ${existingUtxo.height} -> ${utxo.height}");
            existingUtxo.height = utxo.height;
            await mwebUtxosBox.put(utxo.outputId, existingUtxo);
          }
          return;
        }

        (Object, StackTrace)? refreshFailure;
        try {
          await updateUnspent();
          await updateBalance();
        } catch (e, s) {
          refreshFailure = (e, s);
        }

        final mwebAddrs = (walletAddresses as LitecoinWalletAddresses).mwebAddrs;

        // don't process utxos with addresses that are not in the mwebAddrs list:
        if (utxo.address.isEmpty || mwebAddrs.contains(utxo.address)) {
          await mwebUtxosBox.put(utxo.outputId, utxo);
          await handleIncoming(utxo);
        }

        if (refreshFailure != null) {
          Error.throwWithStackTrace(refreshFailure.$1, refreshFailure.$2);
        }
      },
      onError: (error) {
        printV("error in utxo stream: $error");
        mwebSyncStatus = FailedSyncStatus(error: error.toString());
      },
      cancelOnError: true,
    );
  }

  Future<void> deleteSpentUtxos() async {
    printV("deleteSpentUtxos() called!");
    final chainHeight = await electrumClient.getCurrentBlockChainTip();
    final status = await CwMweb.status(StatusRequest());
    if (chainHeight == null || status.blockHeaderHeight != chainHeight) return;
    if (status.mwebUtxosHeight != chainHeight) return; // we aren't synced

    // delete any spent utxos with >= 2 confirmations:
    final spentOutputIds = mwebUtxosBox.values
        .where((utxo) => utxo.spent && (chainHeight - utxo.height) >= 2)
        .map((utxo) => utxo.outputId)
        .toList();

    if (spentOutputIds.isEmpty) return;

    final resp = await CwMweb.spent(SpentRequest(outputId: spentOutputIds));
    final spent = resp.outputId;
    if (spent.isEmpty) return;

    for (final outputId in spent) {
      await mwebUtxosBox.delete(outputId);
    }
  }

  Future<void> checkMwebUtxosSpent() async {
    printV("checkMwebUtxosSpent() called!");
    if (!mwebEnabled) return;

    if (_linkUnlinkedPegOuts()) {
      await transactionHistory.save();
    }

    final pendingOutgoingTransactions = transactionHistory.transactions.values
        .where((tx) => tx.direction == TransactionDirection.outgoing && tx.isPending)
        .toList();

    // check if any of the pending outgoing transactions are now confirmed:
    bool updatedAny = false;
    for (final tx in pendingOutgoingTransactions) {
      updatedAny = await isConfirmed(tx) || updatedAny;
    }

    await deleteSpentUtxos();

    // get output ids of all the mweb utxos that have > 0 height:
    final outputIds = mwebUtxosBox.values
        .where((utxo) => utxo.height > 0 && !utxo.spent)
        .map((utxo) => utxo.outputId)
        .toList();

    final resp = await CwMweb.spent(SpentRequest(outputId: outputIds));
    final spent = resp.outputId;
    if (spent.isEmpty) return;

    final status = await CwMweb.status(StatusRequest());
    final height = await electrumClient.getCurrentBlockChainTip();
    if (height == null || status.blockHeaderHeight != height) return;
    if (status.mwebUtxosHeight != height) return; // we aren't synced
    var amount = 0;
    var inputAddresses = <String>{};
    var output = convert.AccumulatorSink<Digest>();
    var input = sha256.startChunkedConversion(output);

    for (final outputId in spent) {
      final utxo = mwebUtxosBox.get(outputId);
      await mwebUtxosBox.delete(outputId);
      if (utxo == null) continue;
      final addressRecord = walletAddresses.allAddresses
          .firstWhere((addressRecord) => addressRecord.address == utxo.address);
      if (!inputAddresses.contains(utxo.address)) {
        addressRecord.txCount++;
      }
      addressRecord.balance -= utxo.value;
      amount += utxo.value;
      inputAddresses.add(utxo.address);
      input.add(hex.decode(outputId));
    }

    if (inputAddresses.isEmpty) return;
    input.close();
    var digest = output.events.single;
    final tx = ElectrumTransactionInfo(
      WalletType.litecoin,
      id: digest.toString(),
      height: height,
      amount: Money.fromInt(amount, currency),
      fee: Money.zero(currency),
      direction: TransactionDirection.outgoing,
      isPending: false,
      date: DateTime.fromMillisecondsSinceEpoch(status.blockTime * 1000),
      confirmations: 1,
      inputAddresses: inputAddresses.toList(),
      outputAddresses: [],
      isReplaced: false,
    );

    transactionHistory.addOne(tx);
    await transactionHistory.save();

    if (updatedAny) {
      await updateBalance();
    }
  }

  // checks if a pending transaction is now confirmed, and updates the tx info accordingly:
  Future<bool> isConfirmed(ElectrumTransactionInfo tx) async {
    if (!mwebEnabled) return false;
    if (!tx.isPending) return false;

    final isMwebTx = (tx.inputAddresses?.any((addr) => addr.contains("mweb")) ?? false) ||
        (tx.outputAddresses?.any((addr) => addr.contains("mweb")) ?? false);

    if (!isMwebTx) {
      return false;
    }

    final outputId = <String>[], target = <String>{};
    final isHash = RegExp(r'^[a-f0-9]{64}$').hasMatch;
    final spendingOutputIds = tx.inputAddresses?.where(isHash) ?? [];
    final payingToOutputIds = tx.outputAddresses?.where(isHash) ?? [];
    outputId.addAll(spendingOutputIds);
    outputId.addAll(payingToOutputIds);
    target.addAll(spendingOutputIds);

    for (final outputId in payingToOutputIds) {
      final spendingTx = transactionHistory.transactions.values
          .firstWhereOrNull((tx) => tx.inputAddresses?.contains(outputId) ?? false);
      if (spendingTx != null && !spendingTx.isPending) {
        target.add(outputId);
      }
    }

    if (outputId.isEmpty) {
      return false;
    }

    final resp = await CwMweb.spent(SpentRequest(outputId: outputId));
    if (!setEquals(resp.outputId.toSet(), target)) {
      return false;
    }

    final status = await CwMweb.status(StatusRequest());
    tx.height = status.mwebUtxosHeight;
    tx.confirmations = 1;
    tx.isPending = false;

    if (tx.additionalInfo["isPegOut"] == true) {
      _linkConfirmedPegOut(tx);
    }

    await transactionHistory.save();
    return true;
  }

  bool _linkConfirmedPegOut(ElectrumTransactionInfo pegOut) {
    final history = transactionHistory.transactions;

    if (pegOut.additionalInfo["pegOutTxId"] case final String linkedId) {
      if (history[linkedId]?.height case final height? when height > 0) {
        pegOut.height = height;
      }
      return false;
    }

    final alreadyLinkedIds = {
      for (final other in history.values)
        if (other.additionalInfo["pegOutTxId"] case final String id) id,
    };
    final earliestDate = pegOut.date.subtract(const Duration(hours: 2));

    int heightRank(ElectrumTransactionInfo tx) => switch (tx.height) {
          final height? when height > 0 => height,
          _ => 1 << 62,
        };

    ElectrumTransactionInfo? receive;
    for (final candidate in history.values) {
      final isCandidate = candidate.direction == TransactionDirection.incoming &&
          (candidate.additionalInfo["fromPegOut"] == true || isLitecoinHogEx(candidate)) &&
          candidate.amount == pegOut.amount &&
          isLitecoinPegOutDestination(pegOut, candidate) &&
          !alreadyLinkedIds.contains(candidate.id) &&
          !candidate.date.isBefore(earliestDate);

      if (isCandidate && (receive == null || heightRank(candidate) < heightRank(receive))) {
        receive = candidate;
      }
    }

    if (receive == null) return false;

    linkLitecoinPegOut(pegOut, receive);
    return true;
  }

  bool _linkUnlinkedPegOuts() {
    final unlinked = transactionHistory.transactions.values
        .where((tx) =>
            tx.additionalInfo["isPegOut"] == true &&
            !tx.isPending &&
            tx.additionalInfo["pegOutTxId"] == null)
        .toList();

    var linkedAny = false;
    for (final pegOut in unlinked) {
      linkedAny = _linkConfirmedPegOut(pegOut) || linkedAny;
    }
    return linkedAny;
  }

  bool _unspentsFetchedThisSession = false;

  Future<void> updateUnspent() async {
    printV("updateUnspent() called!");
    await checkMwebUtxosSpent();
    await updateAllUnspents();
    _unspentsFetchedThisSession = true;
  }

  @override
  @action
  Future<void> updateAllUnspents() async {
    if (!mwebEnabled) {
      await super.updateAllUnspents();
      return;
    }

    // add the mweb unspents to the list:
    List<BitcoinUnspent> mwebUnspentCoins = [];
    // update mweb unspents:
    final mwebAddrs = (walletAddresses as LitecoinWalletAddresses).mwebAddrs;
    mwebUtxosBox.keys.forEach((dynamic oId) {
      final String outputId = oId as String;
      final utxo = mwebUtxosBox.get(outputId);
      if (utxo == null || utxo.spent) {
        return;
      }
      if (utxo.address.isEmpty) {
        // not sure if a bug or a special case but we definitely ignore these
        return;
      }
      final addressRecord = walletAddresses.allAddresses
          .firstWhereOrNull((addressRecord) => addressRecord.address == utxo.address);

      if (addressRecord == null) {
        printV("utxo contains an address that is not in the wallet: ${utxo.address}");
        return;
      }
      final unspent = BitcoinUnspent(
        addressRecord,
        outputId,
        utxo.value.toInt(),
        mwebAddrs.indexOf(utxo.address),
      );
      if (unspent.vout == 0) {
        unspent.isChange = true;
      }

      // printV("unspent: $unspent ${unspent.vout} ${utxo.value}");
      mwebUnspentCoins.add(unspent);
    });

    // copy coin control attributes to mwebCoins:
    await updateCoins(mwebUnspentCoins);
    // get regular ltc unspents (this resets unspentCoins):
    await super.updateAllUnspents();
    // add the mwebCoins:
    unspentCoins
      ..removeWhere((coin) => coin.bitcoinAddressRecord.type == SegwitAddresType.mweb)
      ..addAll(mwebUnspentCoins);
  }

  @override
  Future<ElectrumBalance> fetchBalances() async {
    final unspentsFetchedBefore = _unspentsFetchedThisSession;
    final unspentOutpointsBefore = {
      for (final coin in unspentCoins) "${coin.hash}:${coin.vout}",
    };

    final balance = await super.fetchBalances();
    if (!mwebEnabled) {
      return balance;
    }

    await _linkMaskChanges();

    // update unspent balances:
    await updateUnspent();

    final pendingMaskChange = _pendingMaskChange(
      unspentsFetchedBefore: unspentsFetchedBefore,
      unspentOutpointsBefore: unspentOutpointsBefore,
    );

    var confirmedMweb = 0;
    var unconfirmedMweb = 0;
    try {
      mwebUtxosBox.values.forEach((utxo) {
        bool isConfirmed = utxo.height > 0;

        printV(
            "utxo: ${isConfirmed ? "confirmed" : "unconfirmed"} ${utxo.spent ? "spent" : "unspent"} ${utxo.outputId} ${utxo.height} ${utxo.value}");

        if (isConfirmed) {
          confirmedMweb += utxo.value;
        }

        if (isConfirmed && utxo.spent) {
          unconfirmedMweb -= utxo.value;
        }

        if (!isConfirmed && !utxo.spent) {
          unconfirmedMweb += utxo.value;
        }
      });
    } catch (_) {}

    for (final addressRecord in walletAddresses.allAddresses) {
      addressRecord.balance = 0;
      addressRecord.txCount = 0;
    }

    unspentCoins.forEach((coin) {
      final coinInfoList = unspentCoinsInfo.values.where(
        (element) =>
            element.walletId.contains(id) &&
            element.hash.contains(coin.hash) &&
            element.vout == coin.vout,
      );

      if (coinInfoList.isNotEmpty) {
        final coinInfo = coinInfoList.first;

        coin.isFrozen = coinInfo.isFrozen;
        coin.isSending = coinInfo.isSending;
        coin.note = coinInfo.note;
        if (coin.bitcoinAddressRecord is! BitcoinSilentPaymentAddressRecord)
          coin.bitcoinAddressRecord.balance += coinInfo.value;
      } else {
        super.addCoinInfo(coin);
      }
    });

    // update the txCount for each address using the tx history, since we can't rely on mwebd
    // to have an accurate count, we should just keep it in sync with what we know from the tx history:
    for (final tx in transactionHistory.transactions.values) {
      if (tx.inputAddresses == null || tx.outputAddresses == null) {
        continue;
      }
      final txAddresses = tx.inputAddresses! + tx.outputAddresses!;
      for (final address in txAddresses) {
        final addressRecord = walletAddresses.allAddresses
            .firstWhereOrNull((addressRecord) => addressRecord.address == address);
        if (addressRecord == null) {
          continue;
        }
        addressRecord.txCount++;
      }
    }

    return ElectrumBalance(
      confirmed: balance.confirmed,
      unconfirmed: balance.unconfirmed + Money.fromInt(pendingMaskChange, currency),
      frozen: balance.frozen,
      secondConfirmed: Money.fromInt(confirmedMweb, currency),
      secondUnconfirmed: Money.fromInt(unconfirmedMweb, currency),
    );
  }

  int _pendingMaskChange({
    required bool unspentsFetchedBefore,
    required Set<String> unspentOutpointsBefore,
  }) {
    if (!unspentsFetchedBefore) return 0;

    try {
      final cutoff = DateTime.now().subtract(const Duration(hours: 24));
      final currentUnspentAddresses = {for (final coin in unspentCoins) coin.address};
      final history = transactionHistory.transactions.values.toList();

      bool hasReturnedChange(ElectrumTransactionInfo mask, String address) {
        final earliestDate = mask.date.subtract(const Duration(hours: 2));
        return history.any((candidate) =>
            (candidate.direction == TransactionDirection.incoming ||
                isLitecoinHogEx(candidate)) &&
            (candidate.outputAddresses?.contains(address) ?? false) &&
            !candidate.date.isBefore(earliestDate));
      }

      var total = 0;
      for (final tx in history) {
        if (tx.additionalInfo
            case {
              "isPegIn": true,
              "maskChangeAddress": final String address,
              "maskChangeAmount": final int amount,
              "maskInputs": final List<dynamic> inputs,
            }
            when inputs.isNotEmpty &&
                inputs.every((input) => input is String && !unspentOutpointsBefore.contains(input)) &&
                !currentUnspentAddresses.contains(address) &&
                !hasReturnedChange(tx, address) &&
                tx.additionalInfo["maskChangeTxId"] == null &&
                tx.confirmations < 6 &&
                tx.date.isAfter(cutoff)) {
          total += amount;
        }
      }
      return total;
    } catch (e) {
      printV("Failed to compute pending Mask change: $e");
      return 0;
    }
  }

  Future<bool> _linkMaskChanges() async {
    final history = transactionHistory.transactions;
    final usedChangeTxIds = {
      for (final tx in history.values)
        if (tx.additionalInfo["maskChangeTxId"] case final String id) id,
    };

    var changed = false;
    for (final mask in history.values.toList()) {
      if (mask.additionalInfo case {"isPegIn": true, "maskChangeAddress": final String address, "maskChangeAmount": final int amount}
          when mask.additionalInfo["maskChangeTxId"] == null) {
        final earliestDate = mask.date.subtract(const Duration(hours: 2));
        final receive = history.values.firstWhereOrNull((candidate) =>
            candidate.direction == TransactionDirection.incoming &&
            (candidate.outputAddresses?.contains(address) ?? false) &&
            candidate.amount.amount == BigInt.from(amount) &&
            !candidate.date.isBefore(earliestDate) &&
            !usedChangeTxIds.contains(candidate.id));

        if (receive != null) {
          mask.additionalInfo["maskChangeTxId"] = receive.id;
          usedChangeTxIds.add(receive.id);
          changed = true;
        }
      }
    }

    if (changed) {
      await transactionHistory.save();
    }
    return changed;
  }

  @override
  int feeRate(TransactionPriority priority) {
    if (priority is LitecoinTransactionPriority) {
      switch (priority) {
        case LitecoinTransactionPriority.slow:
          return 1;
        case LitecoinTransactionPriority.medium:
          return 2;
        case LitecoinTransactionPriority.fast:
          return 3;
      }
    }

    return 0;
  }

  @override
  Future<int> calcFee({
    required List<UtxoWithAddress> utxos,
    required List<BitcoinBaseOutput> outputs,
    required BasedUtxoNetwork network,
    String? memo,
    required int feeRate,
    List<ECPrivateInfo>? inputPrivKeyInfos,
    List<Outpoint>? vinOutpoints,
  }) async {
    bool spendsMweb = utxos.any((utxo) => utxo.utxo.scriptType == SegwitAddresType.mweb);
    bool paysToMweb = outputs
        .any((output) => output.toOutput.scriptPubKey.getAddressType() == SegwitAddresType.mweb);

    bool isRegular = !spendsMweb && !paysToMweb;
    bool isMweb = spendsMweb || paysToMweb;

    if (isMweb && !mwebEnabled) {
      throw ArgumentError("MWEB is not enabled! can't calculate fee without starting the mweb server!");
      // TODO: likely the change address is mweb and just not updated
    }

    if (isRegular) {
      return await super.calcFee(
        utxos: utxos,
        outputs: outputs,
        network: network,
        memo: memo,
        feeRate: feeRate,
        inputPrivKeyInfos: inputPrivKeyInfos,
        vinOutpoints: vinOutpoints,
      );
    }

    if (outputs.length == 1 && outputs[0].toOutput.amount == BigInt.zero) {
      outputs = [
        BitcoinScriptOutput(
            script: outputs[0].toOutput.scriptPubKey, value: utxos.sumOfUtxosValue())
      ];
    }

    // https://github.com/ltcmweb/mwebd?tab=readme-ov-file#fee-estimation
    final preOutputSum =
        outputs.fold<BigInt>(BigInt.zero, (acc, output) => acc + output.toOutput.amount);
    var fee = utxos.sumOfUtxosValue() - preOutputSum;

    // determines if the fee is correct:
    BigInt _sumOutputAmounts(List<TxOutput> outputs) {
      BigInt sum = BigInt.zero;
      for (final e in outputs) {
        sum += e.amount;
      }
      return sum;
    }

    final sum1 = _sumOutputAmounts(outputs.map((e) => e.toOutput).toList()) + fee;
    final sum2 = utxos.sumOfUtxosValue();
    if (sum1 != sum2) {
      printV("@@@@@ WE HAD TO ADJUST THE FEE! @@@@@@@@");
      final diff = sum2 - sum1;
      // add the difference to the fee (abs value):
      fee += diff.abs();
    }

    final txb =
        BitcoinTransactionBuilder(utxos: utxos, outputs: outputs, fee: fee, network: network);
    final resp = await CwMweb.create(CreateRequest(
        rawTx: txb.buildTransaction((a, b, c, d) => '').toBytes(),
        scanSecret: scanSecret,
        spendSecret: spendSecret,
        feeRatePerKb: Int64(feeRate * 1000),
        dryRun: true));
    final tx = BtcTransaction.fromRaw(hex.encode(resp.rawTx));
    final posUtxos = utxos
        .where((utxo) => tx.inputs
            .any((input) => input.txId == utxo.utxo.txHash && input.txIndex == utxo.utxo.vout))
        .toList();
    final posOutputSum = tx.outputs.fold<int>(0, (acc, output) => acc + output.amount.toInt());
    final mwebInputSum = utxos.sumOfUtxosValue() - posUtxos.sumOfUtxosValue();
    final expectedPegin = max(0, (preOutputSum - mwebInputSum).toInt());
    var feeIncrease = posOutputSum - expectedPegin;
    if (expectedPegin > 0 && fee == BigInt.zero) {
      feeIncrease += await super.calcFee(
              utxos: posUtxos,
              outputs: tx.outputs
                  .map((output) =>
                      BitcoinScriptOutput(script: output.scriptPubKey, value: output.amount))
                  .toList(),
              network: network,
              memo: memo,
              feeRate: feeRate) +
          feeRate * 41;
    }
    return fee.toInt() + feeIncrease;
  }

  Future<Uint8List> buildPsbt(PendingBitcoinTransaction transaction, bool isMweb) async {
    final List<TxInput> inputs = [];
    final List<TxOut> txouts = [];
    for (final utxo in transaction.utxos) {
      if (utxo.utxo.scriptType != SegwitAddresType.mweb) {
        inputs.add(utxo.utxo.toInput());
        txouts.add(TxOut(
            value: Int64(utxo.utxo.value.toInt()),
            pkScript: utxo.ownerDetails.address.toScriptPubKey().toBytes()));
      }
    }
    var resp = await CwMweb.psbtCreate(PsbtCreateRequest(
      rawTx: inputs.isEmpty
          ? null
          : BtcTransaction(
              inputs: inputs,
              outputs: isMweb ? [] : transaction.outputs,
            ).toBytes(),
      witnessUtxo: txouts,
    ));
    for (final utxo in transaction.utxos) {
      if (utxo.utxo.scriptType == SegwitAddresType.mweb) {
        resp = await CwMweb.psbtAddInput(PsbtAddInputRequest(
          psbtB64: resp.psbtB64,
          scanSecret: scanSecret,
          outputId: utxo.utxo.txHash,
          addressIndex: utxo.utxo.vout,
        ));
      }
    }
    if (isMweb)
      for (final output in transaction.outputs) {
        var address = addressFromOutputScript(output.scriptPubKey, LitecoinNetwork.mainnet);
        if (output.scriptPubKey.getAddressType() == SegwitAddresType.mweb) {
          address = SegwitBech32Encoder.encode("ltcmweb", 0, output.scriptPubKey.toBytes());
        }
        resp = await CwMweb.psbtAddRecipient(PsbtAddRecipientRequest(
          psbtB64: resp.psbtB64,
          recipient: PsbtRecipient(address: address, value: Int64(output.amount.toInt())),
          feeRatePerKb: Int64.parseInt(transaction.feeRate) * 1000,
        ));
      }
    return base64.decode(resp.psbtB64);
  }

  @override
  Future<PendingTransaction> createTransaction(Object credentials) async {
    try {
      var creds;
      if (!mwebEnabled) {
        BitcoinTransactionCredentials btcCreds = (credentials as BitcoinTransactionCredentials);
        // sets unspent coin type to nonMweb:
        creds = BitcoinTransactionCredentials(
          btcCreds.outputs,
          priority: btcCreds.priority,
          feeRate: btcCreds.feeRate,
          coinTypeToSpendFrom: UnspentCoinType.nonMweb,
        );
      } else {
        creds = credentials;
      }
      var tx = await super.createTransaction(creds as Object) as PendingBitcoinTransaction;
      tx.isMweb = mwebEnabled;

      if (!mwebEnabled) {
        tx.changeAddressOverride = (await (walletAddresses as LitecoinWalletAddresses)
                .getChangeAddress(coinTypeToSpendFrom: UnspentCoinType.nonMweb))
            .address;

        if (tx.shouldCommitUR()) {
          tx.unsignedPsbt = await buildPsbt(tx, false);
        }
        return tx;
      }
      await waitForMwebAddresses();

      // check if the transaction doesn't contain any mweb inputs or outputs:
      final transactionCredentials = credentials as BitcoinTransactionCredentials;

      bool hasMwebInput = false;
      bool hasMwebOutput = false;
      bool hasRegularOutput = false;

      for (final output in transactionCredentials.outputs) {
        final address = output.address.toLowerCase();
        final extractedAddress = output.extractedAddress?.toLowerCase();

        if (address.startsWith("ltcmweb")) {
          hasMwebOutput = true;
        }
        if (!address.startsWith("ltcmweb")) {
          hasRegularOutput = true;
        }
        if (extractedAddress != null && extractedAddress.isNotEmpty) {
          if (extractedAddress.startsWith("ltcmweb")) {
            hasMwebOutput = true;
          }
          if (!extractedAddress.startsWith("ltcmweb")) {
            hasRegularOutput = true;
          }
        }
      }

      // check if mweb inputs are used:
      for (final utxo in tx.utxos) {
        if (utxo.utxo.scriptType == SegwitAddresType.mweb) {
          hasMwebInput = true;
        } else {
          // check if any of the inputs of this transaction are hog-ex:
          // this list is only non-mweb inputs:
          final coin = unspentCoins
              .firstWhere((coin) => coin.hash == utxo.utxo.txHash && coin.vout == utxo.utxo.vout);
          if (coin.isPegOut != true) continue;

          int confirmations = coin.confirmations ?? 0;
          if (confirmations < 6) {
            throw TransactionGenerationException(
                "A transaction input is an MWEB peg-out and has less than 6 confirmations, please try again later.");
          }
        }
      }

      // could probably be simplified but left for clarity:
      bool isPegIn = !hasMwebInput && hasMwebOutput;
      bool isPegOut = hasMwebInput && hasRegularOutput;
      bool isRegular = !hasMwebInput && !hasMwebOutput;
      bool shouldNotUseMwebChange = isPegIn || isRegular || !hasMwebInput;
      tx.changeAddressOverride = (await (walletAddresses as LitecoinWalletAddresses)
              .getChangeAddress(
                  coinTypeToSpendFrom:
                      shouldNotUseMwebChange ? UnspentCoinType.nonMweb : UnspentCoinType.any))
          .address;
      if (isRegular) {
        tx.isMweb = false;
        if (tx.shouldCommitUR()) {
          tx.unsignedPsbt = await buildPsbt(tx, false);
        }
        return tx;
      }

      if (tx.shouldCommitUR()) {
        tx.unsignedPsbt = await buildPsbt(tx, true);
        return tx;
      }

      final maskChange = isPegIn ? _readMaskChange(tx) : null;
      final maskInputs = isPegIn ? _readMaskInputs(tx) : null;
      final pegOutAddresses = isPegOut ? _readPegOutAddresses(tx) : null;

      final resp = await CwMweb.create(CreateRequest(
        rawTx: hex.decode(tx.hex),
        scanSecret: scanSecret,
        spendSecret: spendSecret,
        feeRatePerKb: Int64.parseInt(tx.feeRate) * 1000,
      ));
      final tx2 = BtcTransaction.fromRaw(hex.encode(resp.rawTx));

      tx.hexOverride = tx2
          .copyWith(
              witnesses: tx2.inputs.asMap().entries.map((e) {
            final utxo = unspentCoins
                .firstWhere((utxo) => utxo.hash == e.value.txId && utxo.vout == e.value.txIndex);
            final key = generateECPrivate(
                hd: utxo.bitcoinAddressRecord.isHidden ? sideHd : mainHd,
                index: utxo.bitcoinAddressRecord.index,
                network: network);
            final digest = tx2.getTransactionSegwitDigit(
              txInIndex: e.key,
              script: key.getPublic().toP2pkhAddress().toScriptPubKey(),
              amount: BigInt.from(utxo.value),
            );
            return TxWitnessInput(stack: [key.signInput(digest), key.getPublic().toHex()]);
          }).toList())
          .toHex();
      tx.outputAddresses = resp.outputId;

      addTransactionListener(
        tx,
        [],
        isPegIn,
        isPegOut,
        maskChangeAddress: maskChange?.address,
        maskChangeAmount: maskChange?.amount,
        maskInputs: maskInputs,
        pegOutAddresses: pegOutAddresses,
      );
      return tx;
    } catch (e, s) {
      printV(e);
      printV(s);
      if (e.toString().contains("commit failed")) {
        printV(e);
        throw TransactionSendingException("Transaction commit failed (no peers responded), please try again.");
      }
      rethrow;
    }
  }

  ({String address, int amount})? _readMaskChange(PendingBitcoinTransaction tx) {
    try {
      final change = tx.outputs.firstWhereOrNull((output) => output.isChange);
      if (change == null) return null;

      return (
        address: change.scriptPubKey.toAddress(network: network),
        amount: change.amount.toInt(),
      );
    } catch (e) {
      printV("Failed to read Mask change output: $e");
      return null;
    }
  }

  List<String>? _readMaskInputs(PendingBitcoinTransaction tx) {
    try {
      final inputs = [
        for (final utxo in tx.utxos)
          if (utxo.utxo.scriptType != SegwitAddresType.mweb)
            "${utxo.utxo.txHash}:${utxo.utxo.vout}",
      ];
      return inputs.isEmpty ? null : inputs;
    } catch (e) {
      printV("Failed to read Mask inputs: $e");
      return null;
    }
  }

  List<String>? _readPegOutAddresses(PendingBitcoinTransaction tx) {
    try {
      final addresses = <String>[];
      for (final output in tx.outputs) {
        if (output.isChange) continue;

        final String address;
        try {
          address = output.scriptPubKey.toAddress(network: network);
        } catch (_) {
          continue;
        }

        if (address.isEmpty || address.toLowerCase().contains("mweb")) continue;
        addresses.add(address);
      }
      return addresses.isEmpty ? null : addresses;
    } catch (e) {
      printV("Failed to read Unmask destination addresses: $e");
      return null;
    }
  }

  void addTransactionListener(
    PendingBitcoinTransaction tx,
    List<String> inputAddresses,
    bool isPegIn,
    bool isPegOut, {
    String? maskChangeAddress,
    int? maskChangeAmount,
    List<String>? maskInputs,
    List<String>? pegOutAddresses,
  }) {
    tx.addListener((transaction) async {
      final addresses = <String>{};
      transaction.inputAddresses?.addAll(inputAddresses);
      transaction.inputAddresses?.forEach((id) async {
        final utxo = mwebUtxosBox.get(id);
        // await mwebUtxosBox.delete(id); // gets deleted in checkMwebUtxosSpent
        if (utxo == null) return;
        // mark utxo as spent so we add it to the unconfirmed balance (as negative):
        utxo.spent = true;
        await mwebUtxosBox.put(id, utxo);
        final addressRecord = walletAddresses.allAddresses
            .firstWhere((addressRecord) => addressRecord.address == utxo.address);
        if (!addresses.contains(utxo.address)) {
          addresses.add(utxo.address);
        }
        addressRecord.balance -= utxo.value.toInt();
      });
      transaction.inputAddresses?.addAll(addresses);
      printV("isPegIn: $isPegIn, isPegOut: $isPegOut");
      transaction.additionalInfo["isPegIn"] = isPegIn;
      transaction.additionalInfo["isPegOut"] = isPegOut;
      if ((maskChangeAddress, maskChangeAmount) case (final String address, final int amount)) {
        transaction.additionalInfo["maskChangeAddress"] = address;
        transaction.additionalInfo["maskChangeAmount"] = amount;
      }
      if (maskInputs case final inputs? when inputs.isNotEmpty) {
        transaction.additionalInfo["maskInputs"] = inputs;
      }
      if (pegOutAddresses case final addresses? when addresses.isNotEmpty) {
        transaction.additionalInfo["pegOutAddresses"] = addresses;
      }
      transactionHistory.addOne(transaction);
      await updateUnspent();
      await updateBalance();
    });
  }

  Future<void> commitPsbtUR(List<String> urCodes) async {
    if (urCodes.isEmpty) throw ScanValueException("No QR code got scanned");
    bool isUr = urCodes.any((str) {
      return str.startsWith("ur:psbt/");
    });
    if (!isUr) return;

    final ur = URDecoder();
    for (final inp in urCodes) {
      ur.receivePart(inp);
    }
    final result = ur.result as UR;
    final psbtB64 = base64Encode(CBORDecoder(result.cbor).decodeBytes().$1);

    final resp = await CwMweb.psbtGetRecipients(PsbtGetRecipientsRequest(psbtB64: psbtB64));

    bool hasMwebInput = false;
    bool hasMwebOutput = false;
    bool hasRegularOutput = false;

    for (final recipient in resp.recipient) {
      if (recipient.address.contains("mweb")) {
        hasMwebOutput = true;
      } else {
        hasRegularOutput = true;
      }
    }

    for (final address in resp.inputAddress) {
      try {
        LitecoinAddress(address);
      } catch (_) {
        hasMwebInput = true;
      }
    }

    bool isPegIn = !hasMwebInput && hasMwebOutput;
    bool isPegOut = hasMwebInput && hasRegularOutput;
    bool isRegular = !hasMwebInput && !hasMwebOutput;

    final resp2 = await CwMweb.psbtExtract(PsbtExtractRequest(psbtB64: psbtB64));

    final btcTx = BtcTransaction.fromRaw(hex.encode(resp2.rawTx));

    final tx = PendingBitcoinTransaction(
      btcTx,
      type,
      accountIndex: 0,
      electrumClient: electrumClient,
      amount: Money.zero(currency),
      fee: Money.fromInt(resp.fee.toInt(), currency),
      feeRate: "",
      network: network,
      hasChange: resp.recipient.length > 1,
      isMweb: !isRegular,
      isViewOnly: false,
    );
    tx.outputAddresses = resp2.outputId;
    addTransactionListener(tx, resp.inputAddress, isPegIn, isPegOut);

    try {
      await tx.commit();
    } catch (e, s) {
      printV(e);
      printV(s);
      if (e.toString().contains("commit failed")) {
        printV(e);
        throw TransactionSendingException("Transaction commit failed (no peers responded), please try again.");
      }
      rethrow;
    }
  }

  @override
  Future<void> save() async {
    await super.save();
  }

  @override
  Future<void> close({bool shouldCleanup = false}) async {
    _utxoStream?.cancel();
    _feeRatesTimer?.cancel();
    _syncTimer?.cancel();
    _processingTimer?.cancel();
    if (shouldCleanup) {
      try {
        await stopSync();
      } catch (_) {}
    }
    await super.close(shouldCleanup: shouldCleanup);
  }

  Future<void> setMwebEnabled(bool enabled) async {
    if (mwebEnabled == enabled &&
        alwaysScan == enabled &&
        (walletAddresses as LitecoinWalletAddresses).mwebEnabled == enabled) {
      return;
    }

    alwaysScan = enabled;
    mwebEnabled = enabled;
    (walletAddresses as LitecoinWalletAddresses).mwebEnabled = enabled;
    await save();
    try {
      await stopSync();
    } catch (_) {}
    await startSync();
  }

  Future<StatusResponse> getStatusRequest() async {
    final resp = await CwMweb.status(StatusRequest());
    return resp;
  }

  @override
  String signMessageWithKey(String message, Bip32Slip10Secp256k1 hd) {
    final priv = ECPrivate.fromHex(hd.privateKey.privKey.toHex());

    final privateKey = ECDSAPrivateKey.fromBytes(
      priv.toBytes(),
      Curves.generatorSecp256k1,
    );

    final signature =
        signLitecoinMessage(utf8.encode(message), privateKey: privateKey, bipPrive: priv.prive);

    return base64Encode(signature);
  }

  List<int> _magicPrefix(List<int> message, List<int> messagePrefix) {
    final encodeLength = IntUtils.encodeVarint(message.length);

    return [...messagePrefix, ...encodeLength, ...message];
  }

  List<int> signLitecoinMessage(List<int> message,
      {required ECDSAPrivateKey privateKey, required Bip32PrivateKey bipPrive}) {
    String messagePrefix = '\x19Litecoin Signed Message:\n';
    final messageHash = QuickCrypto.sha256Hash(magicMessage(message, messagePrefix));
    final signingKey = EcdsaSigningKey(privateKey);
    ECDSASignature ecdsaSign =
        signingKey.signDigestDeterminstic(digest: messageHash, hashFunc: () => SHA256());
    final n = Curves.generatorSecp256k1.order! >> 1;
    BigInt newS;
    if (ecdsaSign.s.compareTo(n) > 0) {
      newS = Curves.generatorSecp256k1.order! - ecdsaSign.s;
    } else {
      newS = ecdsaSign.s;
    }
    final rawSig = ECDSASignature(ecdsaSign.r, newS);
    final rawSigBytes = rawSig.toBytes(BitcoinSignerUtils.baselen);

    final pub = bipPrive.publicKey;
    final ECDomainParameters curve = ECCurve_secp256k1();
    final point = curve.curve.decodePoint(pub.point.toBytes());

    final rawSigEc = ECSignature(rawSig.r, rawSig.s);

    final recId = SignUtils.findRecoveryId(
      SignUtils.getHexString(messageHash, offset: 0, length: messageHash.length),
      rawSigEc,
      Uint8List.fromList(pub.uncompressed),
    );

    final v = recId + 27 + (point!.isCompressed ? 4 : 0);

    final combined = Uint8List.fromList([v, ...rawSigBytes]);

    return combined;
  }

  List<int> magicMessage(List<int> message, String messagePrefix) {
    final prefixBytes = StringUtils.encode(messagePrefix);
    final magic = _magicPrefix(message, prefixBytes);
    return QuickCrypto.sha256Hash(magic);
  }

  @override
  Future<bool> verifyMessage(String message, String signature, {String? address = null}) async {
    if (address == null) {
      return false;
    }

    List<int> sigDecodedBytes = [];

    if (signature.endsWith('=')) {
      sigDecodedBytes = base64.decode(signature);
    } else {
      sigDecodedBytes = hex.decode(signature);
    }

    if (sigDecodedBytes.length != 64 && sigDecodedBytes.length != 65) {
      throw ArgumentException(
          "litecoin signature must be 64 bytes without recover-id or 65 bytes with recover-id");
    }

    String messagePrefix = '\x19Litecoin Signed Message:\n';
    final messageHash = QuickCrypto.sha256Hash(magicMessage(utf8.encode(message), messagePrefix));

    List<int> correctSignature =
        sigDecodedBytes.length == 65 ? sigDecodedBytes.sublist(1) : List.from(sigDecodedBytes);
    List<int> rBytes = correctSignature.sublist(0, 32);
    List<int> sBytes = correctSignature.sublist(32);
    final sig = ECDSASignature(BigintUtils.fromBytes(rBytes), BigintUtils.fromBytes(sBytes));

    List<int> possibleRecoverIds = [0, 1];

    final baseAddress = RegexUtils.addressTypeFromStr(address, network);

    for (int recoveryId in possibleRecoverIds) {
      final pubKey = sig.recoverPublicKey(messageHash, Curves.generatorSecp256k1, recoveryId);
      final recoveredPub = ECPublic.fromBytes(pubKey!.toBytes());

      String? recoveredAddress;

      if (baseAddress is P2pkAddress) {
        recoveredAddress = recoveredPub.toP2pkAddress().toAddress(network);
      } else if (baseAddress is P2pkhAddress) {
        recoveredAddress = recoveredPub.toP2pkhAddress().toAddress(network);
      } else if (baseAddress is P2wshAddress) {
        recoveredAddress = recoveredPub.toP2wshAddress().toAddress(network);
      } else if (baseAddress is P2wpkhAddress) {
        recoveredAddress = recoveredPub.toP2wpkhAddress().toAddress(network);
      }

      if (recoveredAddress == address) {
        return true;
      }
    }

    return false;
  }

  @override
  Future<BtcTransaction> buildHardwareWalletTransaction({
    required List<BitcoinOutput> outputs,
    required BigInt fee,
    required BasedUtxoNetwork network,
    required List<UtxoWithAddress> utxos,
    required List<OutputInfo> cwOutputs,
    required Map<String, PublicKeyWithDerivationPath> publicKeys,
    String? memo,
    bool enableRBF = false,
    BitcoinOrdering inputOrdering = BitcoinOrdering.bip69,
    BitcoinOrdering outputOrdering = BitcoinOrdering.bip69,
  }) async {
    final masterFingerprint =
        await (hardwareWalletService! as BitcoinHardwareWalletService).getMasterFingerprint();

    final readyInputs = <PSBTReadyUtxoWithAddress>[];
    for (final utxo in utxos) {
      final rawTx = await electrumClient.getTransactionHex(hash: utxo.utxo.txHash);
      final publicKeyAndDerivationPath = publicKeys[utxo.ownerDetails.address.pubKeyHash()]!;

      readyInputs.add(
        PSBTReadyUtxoWithAddress(
          utxo: utxo.utxo,
          rawTx: rawTx,
          ownerDetails: utxo.ownerDetails,
          ownerDerivationPath: publicKeyAndDerivationPath.derivationPath,
          ownerMasterFingerprint: masterFingerprint,
          ownerPublicKey: publicKeyAndDerivationPath.publicKey,
        ),
      );
    }

    final orderedOutputs =
    orderOutputs(outputs, outputOrdering).map((o) {
      if (o.isChange && publicKeys.containsKey(o.address.pubKeyHash())) {
        final changeKey = publicKeys[o.address.pubKeyHash()]!;
        return PSBTReadyBitcoinOutput(
          address: o.address,
          value: o.value,
          isSilentPayment: o.isSilentPayment,
          isChange: o.isChange,
          changeMasterFingerprint: masterFingerprint,
          changeDerivationPath: changeKey.derivationPath,
          changePublicKey: changeKey.publicKey,
        );
      }
      return PSBTReadyBitcoinOutput.fromOutput(o);
    });

    final rawHex =
        await (hardwareWalletService! as LitecoinHardwareWalletService).signLitecoinTransaction(
      outputs: orderedOutputs.toList(),
      inputs: readyInputs,
      publicKeys: publicKeys,
    );

    return BtcTransaction.fromRaw(rawHex);
  }
}
