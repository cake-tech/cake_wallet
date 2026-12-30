import 'dart:convert';

import "package:cw_bitcoin/electrum_transaction_history.dart";
import 'package:cw_core/utils/bip39_seed.dart';
import "package:cw_core/account_wallet.dart";
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/.secrets.g.dart' as secrets;
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_mnemonic.dart';
import "package:cw_bitcoin/bitcoin_receive_page_option.dart";
import 'package:cw_bitcoin/bitcoin_transaction_credentials.dart';
import 'package:cw_bitcoin/bitcoin_wallet_addresses.dart';
import 'package:cw_bitcoin/electrum_balance.dart';
import 'package:cw_bitcoin/electrum_derivations.dart';
import 'package:cw_bitcoin/electrum_transaction_info.dart';
import 'package:cw_bitcoin/electrum_wallet.dart';
import 'package:cw_bitcoin/electrum_wallet_addresses.dart';
import 'package:cw_bitcoin/electrum_wallet_snapshot.dart';
import 'package:cw_bitcoin/unknown_derivation.dart';
import 'package:cw_bitcoin/locktime.dart';
import 'package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart';
import 'package:cw_bitcoin/lightning/lightning_wallet.dart';
import 'package:cw_bitcoin/hardware/bitcoin_ledger_service.dart';
import 'package:cw_bitcoin/output_ordering.dart';
import 'package:cw_bitcoin/payjoin/manager.dart';
import 'package:cw_bitcoin/payjoin/storage.dart';
import 'package:cw_bitcoin/pending_bitcoin_transaction.dart';
import 'package:cw_bitcoin/psbt/signer.dart';
import 'package:cw_bitcoin/psbt/transaction_builder.dart';
import 'package:cw_bitcoin/psbt/v0_deserialize.dart';
import 'package:cw_bitcoin/psbt/v0_finalizer.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/encryption_file_utils.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/output_info.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_core/sync_status.dart';
import "package:cw_core/receive_page_option.dart";
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/utils/zpub.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_keys_file.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:ledger_bitcoin/psbt.dart';
import 'package:mobx/mobx.dart';
import 'package:ur/cbor_lite.dart';
import 'package:ur/ur.dart';
import 'package:ur/ur_decoder.dart';

part 'bitcoin_wallet.g.dart';

class BitcoinWallet = BitcoinWalletBase with _$BitcoinWallet;

abstract class BitcoinWalletBase extends ElectrumWallet
    with Store, AccountWallet<ElectrumBalance, ElectrumTransactionHistory, ElectrumTransactionInfo> {
  BitcoinWalletBase({
    required String password,
    required WalletInfo walletInfo,
    required DerivationInfo derivationInfo,
    required EncryptionFileUtils encryptionFileUtils,
    Uint8List? seedBytes,
    String? mnemonic,
    String? xpub,
    String? addressPageType,
    BasedUtxoNetwork? networkParam,
    List<BitcoinAddressRecord>? initialAddresses,
    ElectrumBalance? initialBalance,
    ElectrumBalance? initialLightningBalance,
    Map<int, ElectrumBalance>? initialAccountBalances,
    Map<String, int>? initialRegularAddressIndex,
    Map<String, int>? initialChangeAddressIndex,
    String? passphrase,
    List<BitcoinSilentPaymentAddressRecord>? initialSilentAddresses,
    int initialSilentAddressIndex = 0,
    bool? alwaysScan,
    bool? useLightning,
    String? cachedLightningAddress,
    Map<int, String>? accountLabels,
  }) : super(
          mnemonic: mnemonic,
          passphrase: passphrase,
          xpub: xpub,
          password: password,
          walletInfo: walletInfo,
          derivationInfo: derivationInfo,
          network: networkParam == null
              ? BitcoinNetwork.mainnet
              : networkParam == BitcoinNetwork.mainnet
                  ? BitcoinNetwork.mainnet
                  : BitcoinNetwork.testnet,
          initialAddresses: initialAddresses,
          initialBalance: initialBalance,
          initialAccountBalances: initialAccountBalances,
          seedBytes: seedBytes,
          encryptionFileUtils: encryptionFileUtils,
          currency:
              networkParam == BitcoinNetwork.testnet ? CryptoCurrency.tbtc : CryptoCurrency.btc,
          alwaysScan: alwaysScan,
          useLightning: useLightning ?? true,
          accountLabels: accountLabels
        ) {
    // in a standard BIP44 wallet, mainHd derivation path = m/84'/0'/0'/0 (account 0, index unspecified here)
    // the sideHd derivation path = m/84'/0'/0'/1 (account 1, index unspecified here)
    // String derivationPath = walletInfo.derivationInfo!.derivationPath!;
    // String sideDerivationPath = derivationPath.substring(0, derivationPath.length - 1) + "1";
    // final hd = bitcoin.HDWallet.fromSeed(seedBytes, network: networkType);

    if (mnemonic != null && this.useLightning && LightningWallet.isAvailable) {
      try {
        lightningWallet = LightningWallet(
          mnemonic: mnemonic,
          passphrase: passphrase,
          seedBytes: seedBytes,
          apiKey: secrets.breezApiKey,
          lnurlDomain: "cake.cash",
          cachedAddress: cachedLightningAddress,
        );
      } catch (e) {
        printV(e);
      }
    }

    payjoinManager = PayjoinManager(PayjoinStorage(), this);
    walletAddresses = BitcoinWalletAddresses(
      walletInfo,
      initialAddresses: initialAddresses,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      initialSilentAddresses: initialSilentAddresses,
      initialSilentAddressIndex: initialSilentAddressIndex,
      accounts: accounts,
      currentAccountIndex: currentAccountIndex,
      network: networkParam ?? network,
      masterHd: seedBytes != null ? Bip32Slip10Secp256k1.fromSeed(seedBytes) : null,
      isHardwareWallet: walletInfo.isHardwareWallet,
      payjoinManager: payjoinManager,
      lightningWallet: lightningWallet,
    );

    if (lightningWallet != null) {
      walletAddresses.setLightningAddress(walletInfo.name);
    }
    autorun((_) {
      this.walletAddresses.isEnabledAutoGenerateSubaddress = this.isEnabledAutoGenerateSubaddress;
    });

    reaction((_) => this.useLightning, (bool useLightning) {
      if (useLightning && LightningWallet.isAvailable) {
        if (mnemonic != null) {
          lightningWallet = LightningWallet(
            mnemonic: mnemonic,
            passphrase: passphrase,
            seedBytes: seedBytes,
            apiKey: secrets.breezApiKey,
            lnurlDomain: "cake.cash",
            cachedAddress: cachedLightningAddress,
          );
          walletAddresses.lightningWallet = lightningWallet;
          walletAddresses.setLightningAddress(walletInfo.name);
        }
      } else {
        lightningWallet?.close();
        lightningWallet = null;
      }
    });

    if (initialLightningBalance != null) {
      balance[CryptoCurrency.btcln] = initialLightningBalance;
    }
  }

  bool get isLightningInitialized => lightningWallet?.isInitialized == true;

  @override
  bool get hasRescan => true;

  @override
  bool get hasBlockSync => hasSilentPaymentsScanning;

  static Future<BitcoinWallet> create({
    required String mnemonic,
    required String password,
    required WalletInfo walletInfo,
    required EncryptionFileUtils encryptionFileUtils,
    String? passphrase,
    String? addressPageType,
    BasedUtxoNetwork? network,
    List<BitcoinAddressRecord>? initialAddresses,
    List<BitcoinSilentPaymentAddressRecord>? initialSilentAddresses,
    ElectrumBalance? initialBalance,
    Map<String, int>? initialRegularAddressIndex,
    Map<String, int>? initialChangeAddressIndex,
    int initialSilentAddressIndex = 0,
  }) async {
    late Uint8List seedBytes;

    final derivationInfo = await walletInfo.getDerivationInfo();

    switch (derivationInfo.derivationType) {
      case DerivationType.bip39:
        seedBytes = bip39MnemonicToSeed(mnemonic, passphrase: passphrase ?? "");
        break;
      case DerivationType.electrum:
      default:
        seedBytes = await mnemonicToSeedBytes(mnemonic, passphrase: passphrase ?? "");
        break;
    }

    return BitcoinWallet(
      mnemonic: mnemonic,
      passphrase: passphrase ?? "",
      password: password,
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      initialAddresses: initialAddresses,
      initialSilentAddresses: initialSilentAddresses,
      initialSilentAddressIndex: initialSilentAddressIndex,
      initialBalance: initialBalance,
      encryptionFileUtils: encryptionFileUtils,
      seedBytes: seedBytes,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      addressPageType: addressPageType,
      networkParam: network,
      useLightning: true,
    );
  }

  static Future<BitcoinWallet> open({
    required String name,
    required WalletInfo walletInfo,
    required String password,
    required EncryptionFileUtils encryptionFileUtils,
  }) async {
    final network = walletInfo.network != null
        ? BasedUtxoNetwork.fromName(walletInfo.network!)
        : BitcoinNetwork.mainnet;

    final hasKeysFile = await WalletKeysFile.hasKeysFile(name, walletInfo.type);

    ElectrumWalletSnapshot? snp = null;

    try {
      snp = await ElectrumWalletSnapshot.load(
        encryptionFileUtils,
        name,
        walletInfo.type,
        password,
        network,
      );
    } catch (e) {
      if (!hasKeysFile) rethrow;
    }

    final WalletKeysData keysData;
    // Migrate wallet from the old scheme to then new .keys file scheme
    if (!hasKeysFile) {
      keysData = WalletKeysData(
        mnemonic: snp!.mnemonic,
        xPub: snp.xpub,
        passphrase: snp.passphrase,
      );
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
    await derivationInfo.save();

    Uint8List? seedBytes = null;
    final mnemonic = keysData.mnemonic;
    final passphrase = keysData.passphrase;

    if (mnemonic != null) {
      switch (derivationInfo.derivationType) {
        case DerivationType.electrum:
          seedBytes = await mnemonicToSeedBytes(mnemonic, passphrase: passphrase ?? "");
          break;
        case DerivationType.bip39:
        default:
          seedBytes = bip39MnemonicToSeed(mnemonic, passphrase: passphrase ?? '');
          break;
      }
    }

    final accountLabels = {
      for (final account in await walletInfo.getAccounts()) account.accountIndex: account.label,
    };

    return BitcoinWallet(
      mnemonic: mnemonic,
      xpub: keysData.xPub != null ? convertZpubToXpub(keysData.xPub!) : null,
      password: password,
      passphrase: passphrase,
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      initialAddresses: snp?.addresses,
      initialSilentAddresses: snp?.silentAddresses,
      initialSilentAddressIndex: snp?.silentAddressIndex ?? 0,
      initialBalance: snp?.balance,
      initialAccountBalances: snp?.accountBalances,
      initialLightningBalance: snp?.lightningBalance,
      encryptionFileUtils: encryptionFileUtils,
      seedBytes: seedBytes,
      initialRegularAddressIndex: snp?.regularAddressIndex,
      initialChangeAddressIndex: snp?.changeAddressIndex,
      addressPageType: snp?.addressPageType,
      networkParam: network,
      alwaysScan: snp?.alwaysScan,
      useLightning: snp?.useLightning,
      cachedLightningAddress: snp?.cachedLightningAddress,
      accountLabels: accountLabels,
    );
  }

  @override
  Future<void> close({bool shouldCleanup = false}) async {
    payjoinManager.cleanupSessions();
    await lightningWallet?.close();
    super.close(shouldCleanup: shouldCleanup);
  }

  @override
  Future<ElectrumBalance> fetchBalances() async {
    final balance = await super.fetchBalances();
    if (!isLightningInitialized || lightningWallet == null) {
      return balance;
    }

    try {
      final lBalance = await lightningWallet!.getBalance();

      this.balance[CryptoCurrency.btcln] = ElectrumBalance(
          confirmed: lBalance,
          unconfirmed: Money.zero(CryptoCurrency.btcln),
          frozen: Money.zero(CryptoCurrency.btcln));
    } catch (e) {
      printV("Error fetching lightning balance: $e");
    }

    return ElectrumBalance(
      confirmed: balance.confirmed,
      unconfirmed: balance.unconfirmed,
      frozen: balance.frozen ?? Money.zero(currency),
    );
  }

  @override
  @action
  Future<void> subscribeForUpdates() async {
    if (isLightningInitialized && lightningWallet != null) {
      lightningWallet!.setEventListener(
        onTransactionEvent: (tx) async {
          if (transactionHistory.transactions[transactionHistory.keyFor(tx)]?.isPending !=
              tx.isPending) {
            transactionHistory.addOne(tx);
            await transactionHistory.save();
            await fetchBalances();
          }
        },
        onCreateDepositTransactionEvent: (txs) async {
          if (txs.isNotEmpty) {
            transactionHistory.addMany(txs);
            await transactionHistory.save();
          }
        },
        onUpdateDepositTransactionEvent: (txs) async {
          if (txs.isNotEmpty) {
            txs.forEach(
                (tx) => transactionHistory.transactions.remove(transactionHistory.keyFor(tx)));
            await transactionHistory.save();
          }
        },
        onBalanceChangedEvent: fetchBalances,
      );
    }

    return super.subscribeForUpdates();
  }

  @override
  Future<Map<String, ElectrumTransactionInfo>> fetchTransactions() async {
    if (lightningWallet != null) {
      final existingTx = transactionHistory.transactions.values
          .where((e) => (e.additionalInfo["isLightning"] as bool?) == true)
          .lastOrNull;

      lightningWallet!.getTransactionHistory(fromDate: existingTx?.date).then((lnHistory) async {
        transactionHistory.addMany(lnHistory);
        await transactionHistory.save();
      }).onError((_, __) {});
    }

    return super.fetchTransactions();
  }

  // Off by default: asking the server about our silent payment outputs links them to one wallet.
  @override
  bool recoverReusedSilentPaymentOutputs = false;

  Future<void> setRecoverReusedSilentPaymentOutputs({required bool enabled}) async {
    if (recoverReusedSilentPaymentOutputs == enabled) {
      return;
    }

    recoverReusedSilentPaymentOutputs = enabled;

    if (!hasSilentPaymentsScanning || !electrumClient.isConnected) {
      return;
    }

    if (enabled) {
      await subscribeForUpdates();
      await fetchExtraWatchedHistory();
    }

    await updateAllUnspents();
    await updateBalance();
  }

  @override
  List<BaseBitcoinAddressRecord> get extraWatchedAddresses => recoverReusedSilentPaymentOutputs
      ? (walletAddresses as BitcoinWalletAddresses)
          .silentPaymentOutputAddresses
          .where((record) => record.silentPaymentTweak != null)
          .toList()
      : const [];

  // The server keeps notifying until reconnect after the setting is turned off.
  @override
  bool shouldHandleUpdate(BaseBitcoinAddressRecord address) =>
      address is! BitcoinSilentPaymentAddressRecord || recoverReusedSilentPaymentOutputs;

  // The scan already stored an output's funding tx; an account copy would list it twice.
  @override
  bool needsAccountEntry(
    BaseBitcoinAddressRecord address,
    List<ElectrumTransactionInfo> storedTransactions,
  ) =>
      address is! BitcoinSilentPaymentAddressRecord ||
      !storedTransactions.any((tx) => tx.isReceivedSilentPayment);

  // Spent coins left in tx.unspents would count again once the setting is turned off.
  @override
  bool dropSpentStoredCoins(
    List<BaseBitcoinAddressRecord> addresses,
    List<List<BitcoinUnspent>?> fetchedCoins,
  ) {
    final liveCoinIds = <String, Set<String>>{};
    for (final (index, address) in addresses.indexed) {
      final coins = fetchedCoins[index];
      if (address is BitcoinSilentPaymentAddressRecord && coins != null) {
        liveCoinIds[address.address] = coins.map((coin) => "${coin.hash}:${coin.vout}").toSet();
      }
    }
    if (liveCoinIds.isEmpty) {
      return false;
    }

    var hasDropped = false;
    for (final tx in transactionHistory.transactions.values) {
      final countBefore = tx.unspents?.length ?? 0;
      tx.unspents?.removeWhere(
        (coin) => liveCoinIds[coin.address]?.contains("${coin.hash}:${coin.vout}") == false,
      );
      hasDropped |= (tx.unspents?.length ?? 0) != countBefore;
    }

    return hasDropped;
  }

  @override
  BitcoinUnspent buildUnspent(BaseBitcoinAddressRecord address, Map<String, dynamic> json) {
    if (address is! BitcoinSilentPaymentAddressRecord) {
      return super.buildUnspent(address, json);
    }

    return BitcoinSilentPaymentsUnspent(
      address,
      json["tx_hash"] as String,
      json["value"] as int,
      json["tx_pos"] as int,
      silentPaymentTweak: address.silentPaymentTweak,
      silentPaymentLabel: null,
    );
  }

  @override
  Future<void> startSync() {
    if (hasSilentPaymentsScanning) {
      // Older wallets saved some scanned coins without adding their output to silentAddresses.
      walletAddresses.addSilentAddresses(
        transactionHistory.transactions.values
            .expand((tx) => tx.unspents ?? <BitcoinSilentPaymentsUnspent>[])
            .map((unspent) => unspent.bitcoinAddressRecord)
            .whereType<BitcoinSilentPaymentAddressRecord>(),
      );
    }

    return super.startSync();
  }

  LightningWallet? lightningWallet;

  late final PayjoinManager payjoinManager;

  @override
  Future<bool> applyTransactionMetadata(
    ElectrumTransactionInfo info, {
    required String txId,
    String? txHex,
  }) async {
    // A freshly fetched transaction may resolve a payjoin session; one
    // already in history was classified when it was first fetched.
    final session = txHex != null
        ? await payjoinManager.classifyNewTx(
            txId,
            txHex,
            info.confirmations,
            info.outputAddresses ?? const [],
          )
        : await payjoinManager.sessionForStoredTx(txId, info.confirmations);
    if (session == null) {
      return false;
    }

    final amount = info.amount;
    final direction = info.direction;
    final netFlow = info.additionalInfo["pjNetFlow"];
    if (session.isSenderSession) {
      info.amount = session.amount;
      info.additionalInfo["pjNetFlow"] = -session.amount.amount.toInt();
    } else {
      info.direction = TransactionDirection.incoming;
      if (session.amount > Money.zero(info.amount.currency)) {
        info.amount = session.amount;
        info.additionalInfo["pjNetFlow"] = session.amount.amount.toInt();
      }
    }

    return info.amount != amount ||
        info.direction != direction ||
        info.additionalInfo["pjNetFlow"] != netFlow;
  }

  @override
  bool get hasPayjoinSupport => keys.privateKey.isNotEmpty;

  @override
  bool get hasLightningSupport => seed != null && LightningWallet.isAvailable;

  Future<bool> get isPayjoinAvailable async =>
      (await spendableCoins()).isNotEmpty;

  Future<PsbtV2> buildPsbt({
    required List<BitcoinOutput> outputs,
    required List<OutputInfo> cwOutputs,
    required BigInt fee,
    required BasedUtxoNetwork network,
    required List<UtxoWithAddress> utxos,
    required Map<String, PublicKeyWithDerivationPath> publicKeys,
    required Uint8List masterFingerprint,
    String? memo,
    bool enableRBF = false,
    BitcoinOrdering inputOrdering = BitcoinOrdering.bip69,
    BitcoinOrdering outputOrdering = BitcoinOrdering.bip69,
  }) async {
    final psbtReadyInputs = <PSBTReadyUtxoWithAddress>[];
    for (final utxo in utxos) {
      final rawTx = await electrumClient.getTransactionHex(hash: utxo.utxo.txHash);
      final publicKeyAndDerivationPath = publicKeys[utxo.ownerDetails.address.pubKeyHash()]!;

      psbtReadyInputs.add(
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

    final psbtReadyOutputs = outputs.map((o) {
      final cwOutput = cwOutputs
          .where(
            (e) => [e.address, e.extractedAddress]
                .map((e) => e?.toLowerCase())
                .contains(o.address.toAddress().toLowerCase()),
          )
          .firstOrNull;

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
          outputInfo: cwOutput,
        );
      }
      return PSBTReadyBitcoinOutput(
        address: o.address,
        value: o.value,
        isSilentPayment: o.isSilentPayment,
        isChange: o.isChange,
        outputInfo: cwOutput,
      );
    }).toList();

    final locktime = antiFeeSnipingLocktime(
      chainTip: await getCurrentChainTip(),
      synced: syncStatus is SyncedSyncStatus,
    );

    return PSBTTransactionBuild(
      inputs: psbtReadyInputs,
      outputs: psbtReadyOutputs,
      enableRBF: enableRBF,
      locktime: locktime,
    ).psbt;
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
        await (hardwareWalletService as BitcoinHardwareWalletService).getMasterFingerprint();

    final orderedOutputs = orderOutputs(outputs, outputOrdering);

    final psbt = await buildPsbt(
      outputs: orderedOutputs,
      fee: fee,
      network: network,
      utxos: utxos,
      cwOutputs: cwOutputs,
      publicKeys: publicKeys,
      masterFingerprint: masterFingerprint,
      memo: memo,
      enableRBF: enableRBF,
      inputOrdering: inputOrdering,
      // Already applied above; don't reorder again.
      outputOrdering: BitcoinOrdering.none,
    );

    final psbtStr = base64Encode(psbt.serialize());
    if (hardwareWalletService is BitcoinLedgerService && derivationInfo.derivationPath != null) {
      (hardwareWalletService as BitcoinLedgerService)
          .setAccountDerivationPath(derivationInfo.derivationPath!);
    }

    final rawHex = await hardwareWalletService!.signTransaction(transaction: psbtStr);
    return BtcTransaction.fromRaw(BytesUtils.toHexString(rawHex));
  }

  @override
  Future<PendingTransaction> createTransaction(Object credentials) async {
    credentials = credentials as BitcoinTransactionCredentials;
    final lnAddr = credentials.outputs.first.isParsedAddress
        ? credentials.outputs.first.extractedAddress!
        : credentials.outputs.first.address;

    final isLNCompatible = await lightningWallet?.isCompatible(lnAddr);
    if ((credentials.coinTypeToSpendFrom == UnspentCoinType.lightning && lightningWallet != null) ||
        isLNCompatible == true) {
      Money amount;
      if (credentials.outputs.first.sendAll) {
        amount = await lightningWallet!.getBalance();
      } else {
        amount = credentials.outputs.first.cryptoAmount;
      }

      return lightningWallet!.createTransaction(
        lnAddr,
        amount.amount > BigInt.zero ? amount.amount : null,
        credentials.priority,
        credentials.outputs.first.sendAll,
        comment: credentials.outputs.first.memo,
      );
    }

    final tx = (await super.createTransaction(credentials)) as PendingBitcoinTransaction;

    // Hardware and watch-only wallets can't sign the original or the proposal.
    final payjoinUri = hasPayjoinSupport ? credentials.payjoinUri : null;
    // Defensive: the send view model should have already stripped self-send
    // payjoin URIs at scan time via SendViewModel.setPayjoinUri. Keep this
    // check as a backstop in case a self-send URI reaches here directly.
    if (payjoinUri != null && await payjoinManager.isSelfSendPayjoinUri(payjoinUri)) {
      printV('Stripping self-addressed payjoin at createTransaction ($payjoinUri)');
      if (!tx.shouldCommitUR()) return tx;
    }
    if (payjoinUri == null && !tx.shouldCommitUR()) return tx;

    final transaction = await buildPsbt(
        utxos: tx.utxos,
        outputs: tx.outputs
            .map((e) => BitcoinOutput(
                  address: addressFromScript(e.scriptPubKey),
                  value: e.amount,
                  isSilentPayment: e.isSilentPayment,
                  isChange: e.isChange,
                ))
            .toList(),
        cwOutputs: credentials.outputs,
        fee: tx.fee.amount,
        network: network,
        memo: credentials.outputs.first.memo,
        outputOrdering: BitcoinOrdering.none,
        enableRBF: true,
        publicKeys: tx.publicKeys!,
        masterFingerprint: Uint8List.fromList([0, 0, 0, 0]));

    if (tx.shouldCommitUR()) {
      tx.unsignedPsbt = transaction.asPsbtV0();
      return tx;
    }

    final originalPsbt =
        await signPsbt(base64.encode(transaction.asPsbtV0()), await getUtxoWithPrivateKeys());

    final shouldSaveRecipientAddress = credentials.shouldSaveRecipientAddress;
    final pjUri = payjoinUri!;
    tx.commitOverride = () async {
      final parsedUri = Uri.parse(pjUri);
      final recipientAddress = shouldSaveRecipientAddress
          ? (parsedUri.queryParameters['address'] ?? parsedUri.path)
          : null;
      // Awaited: a session that can't be built fails the send here instead
      // of after the success screen. Posting and polling continue in the
      // background.
      await payjoinManager.initSender(
        pjUrl: pjUri,
        originalPsbt: originalPsbt,
        amount: tx.amount.amount,
        networkFeesSatPerVb: int.parse(tx.feeRate),
        recipientAddress: recipientAddress?.isEmpty == true ? null : recipientAddress,
      );
    };

    return tx;
  }

  Future<List<UtxoWithPrivateKey>> getUtxoWithPrivateKeys({
    bool confirmedOnly = false,
    int? accountIndex,
  }) async {
    final frozen = await frozenIds();
    return (accountIndex == null
            ? unspentCoinsForCurrentAccount
            : unspentCoins.where((e) => e.bitcoinAddressRecord.accountIndex == accountIndex))
        .where((e) => !frozen.contains(e.id) && (!confirmedOnly || (e.confirmations ?? 0) > 0))
        .map((unspent) => UtxoWithPrivateKey.fromUnspent(unspent, this))
        .toList();
  }

  Future<void> commitPsbt(String finalizedPsbt) {
    final psbt = PsbtV2()..deserializeV0(base64.decode(finalizedPsbt));

    final btcTx = BtcTransaction.fromRaw(BytesUtils.toHexString(psbt.extract()));

    return PendingBitcoinTransaction(
      btcTx,
      type,
      accountIndex: hasAccountsSupport ? currentAccountIndex : null,
      electrumClient: electrumClient,
      amount: Money.zero(currency),
      fee: Money.zero(currency),
      feeRate: "",
      network: network,
      hasChange: true,
      isViewOnly: false,
    ).commit();
  }

  Future<String> signPsbt(String preProcessedPsbt, List<UtxoWithPrivateKey> utxos) async {
    printV('[signPsbt] enter; utxos=${utxos.length}; psbtLen=${preProcessedPsbt.length}');
    final psbt = PsbtV2();
    try {
      psbt.deserializeV0(base64Decode(preProcessedPsbt));
    } catch (e, s) {
      printV('[signPsbt] deserializeV0 FAILED: $e\n$s');
      rethrow;
    }
    printV('[signPsbt] deserialized OK; inputs=${psbt.getGlobalInputCount()} outputs=${psbt.getGlobalOutputCount()}');
    for (var i = 0; i < psbt.getGlobalInputCount(); i++) {
      final txid = BytesUtils.toHexString(psbt.getInputPreviousTxid(i).reversed.toList());
      final vout = psbt.getInputOutputIndex(i);
      final wit = psbt.getInputWitnessUtxo(i);
      String? finWit;
      try { finWit = BytesUtils.toHexString(psbt.getInputFinalScriptwitness(i)); } catch (_) {}
      printV('[signPsbt] in[$i] txid=$txid vout=$vout witUtxo=${wit != null} finWit=${finWit != null}');
    }

    try {
      await psbt.signWithUTXO(utxos, (txDigest, utxo, key, sighash) {
        return utxo.utxo.isP2tr()
            ? key.signTapRoot(
                txDigest,
                sighash: sighash,
                tweak: utxo.utxo.isSilentPayment != true,
              )
            : key.signInput(txDigest, sigHash: sighash);
      }, (txId, vout) async {
        printV('[signPsbt] getTaprootPair fetch txId=$txId vout=$vout');
        final txHex = await electrumClient.getTransactionHex(hash: txId);
        final output = BtcTransaction.fromRaw(txHex).outputs[vout];
        return TaprootAmountScriptPair(output.amount, output.scriptPubKey);
      });
      printV('[signPsbt] signWithUTXO completed');
    } catch (e, s) {
      printV('[signPsbt] signWithUTXO FAILED: $e\n$s');
      rethrow;
    }

    try {
      psbt.finalizeV0();
      printV('[signPsbt] finalizeV0 completed');
    } catch (e, s) {
      printV('[signPsbt] finalizeV0 FAILED: $e\n$s');
      rethrow;
    }

    final result = base64Encode(psbt.asPsbtV0());
    printV('[signPsbt] exit; resultLen=${result.length}');
    return result;
  }

  Future<void> commitPsbtUR(List<String> urCodes) async {
    if (urCodes.isEmpty) throw ScanValueException("No QR code got scanned");
    bool isUr = urCodes.any((str) {
      return str.startsWith("ur:psbt/");
    });
    if (isUr) {
      final ur = URDecoder();
      for (final inp in urCodes) {
        ur.receivePart(inp);
      }
      final result = (ur.result as UR);
      final cbor = result.cbor;
      final cborDecoder = CBORDecoder(cbor);
      final out = cborDecoder.decodeBytes();
      final bytes = out.$1;
      final base64psbt = base64Encode(bytes);
      final psbt = PsbtV2()..deserializeV0(base64Decode(base64psbt));

      // psbt.finalize();
      final finalized = base64Encode(psbt.serialize());
      await commitPsbt(finalized);
    } else {
      final btcTx = BtcTransaction.fromRaw(urCodes.first);

      return PendingBitcoinTransaction(
        btcTx,
        type,
        accountIndex: hasAccountsSupport ? currentAccountIndex : null,
        electrumClient: electrumClient,
        amount: Money.zero(currency),
        fee: Money.zero(currency),
        feeRate: "",
        network: network,
        hasChange: true,
        isViewOnly: false,
      ).commit();
    }
  }

  @override
  bool receiveOptionAvailable(ReceivePageOption option) {
    final isExtraAccount = currentAccountIndex > 0;

    if (option == BitcoinReceivePageOption.lightning) {
      return hasLightningSupport && isLightningInitialized;
    }

    if (option == BitcoinReceivePageOption.silent_payments) {
      // Silent payments are tied to the primary account only
      return !isExtraAccount && hasSilentPaymentsScanning;
    }

    // Restrict extra Bitcoin accounts (accountIndex > 0) to the allowed address types
    if (isExtraAccount && option is BitcoinReceivePageOption) {
      final addressType = option.toType();
      if (!EXTRA_ACCOUNT_ADDRESS_TYPES.contains(addressType)) {
        return false;
      }
    }

    return true;
  }

  @override
  Uri coinControlUrl(String txId) => Uri.https("ordinals.com", "/tx/${txId}");
}
