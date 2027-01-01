import "dart:math";

import "package:bitbox/bitbox.dart" as bitbox;
import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:collection/collection.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_mnemonics_bip39.dart";
import "package:cw_bitcoin/bitcoin_transaction_credentials.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_balance.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/electrum_wallet_snapshot.dart";
import "package:cw_bitcoin/exceptions.dart";
import "package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart";
import "package:cw_bitcoin/output_ordering.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_bitcoin/psbt/forked_transaction_builder.dart";
import "package:cw_bitcoin/psbt/transaction_builder.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_bitcoin_cash/src/bitcoin_cash_base.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/utils/homoglyph_normalizer.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_keys_file.dart";
import "package:flutter/foundation.dart";
import "package:hive/hive.dart";
import "package:mobx/mobx.dart";
import 'package:bitbox/bitbox.dart' as bitbox;
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_mnemonics_bip39.dart';
import 'package:cw_bitcoin/bitcoin_transaction_priority.dart';
import 'package:cw_bitcoin/electrum_balance.dart';
import 'package:cw_bitcoin/electrum_wallet.dart';
import 'package:cw_bitcoin/electrum_wallet_snapshot.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/encryption_file_utils.dart';
import 'package:cw_core/transaction_priority.dart';
import "package:cw_core/unspent_transaction_output.dart";
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_keys_file.dart';
import 'package:flutter/foundation.dart';
import 'package:mobx/mobx.dart';

part "bitcoin_cash_wallet.g.dart";

class BitcoinCashWallet = BitcoinCashWalletBase with _$BitcoinCashWallet;

abstract class BitcoinCashWalletBase extends ElectrumWallet with Store {
  BitcoinCashWalletBase({
    required String password,
    required WalletInfo walletInfo,
    required DerivationInfo derivationInfo,
    required EncryptionFileUtils encryptionFileUtils,
    String? mnemonic,
    Uint8List? seedBytes,
    String? xpub,
    String? passphrase,
    BitcoinAddressType? addressPageType,
    List<BitcoinAddressRecord>? initialAddresses,
    ElectrumBalance? initialBalance,
    Map<String, int>? initialRegularAddressIndex,
    Map<String, int>? initialChangeAddressIndex,
  }) : super(
          mnemonic: mnemonic,
          xpub: xpub,
          password: password,
          walletInfo: walletInfo,
          derivationInfo: derivationInfo,
          network: BitcoinCashNetwork.mainnet,
          initialAddresses: initialAddresses,
          initialBalance: initialBalance,
          seedBytes: seedBytes,
          currency: CryptoCurrency.bch,
          encryptionFileUtils: encryptionFileUtils,
          passphrase: passphrase,
        ) {
    walletAddresses = BitcoinCashWalletAddresses(
      walletInfo,
      initialAddresses: initialAddresses,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      accounts: accounts,
      network: network,
      initialAddressPageType: addressPageType,
      isHardwareWallet: walletInfo.isHardwareWallet,
    );
    autorun((_) {
      walletAddresses.isEnabledAutoGenerateSubaddress = isEnabledAutoGenerateSubaddress;
    });
  }

  static Future<BitcoinCashWallet> create(
      {required String mnemonic,
      required String password,
      required WalletInfo walletInfo,
      required EncryptionFileUtils encryptionFileUtils,
      String? passphrase,
      String? addressPageType,
      List<BitcoinAddressRecord>? initialAddresses,
      ElectrumBalance? initialBalance,
      Map<String, int>? initialRegularAddressIndex,
      Map<String, int>? initialChangeAddressIndex}) async => BitcoinCashWallet(
      mnemonic: mnemonic,
      password: password,
      walletInfo: walletInfo,
      derivationInfo: await walletInfo.getDerivationInfo(),
      initialAddresses: initialAddresses,
      initialBalance: initialBalance,
      seedBytes: MnemonicBip39.toSeed(mnemonic, passphrase: passphrase),
      encryptionFileUtils: encryptionFileUtils,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      addressPageType: P2pkhAddressType.p2pkh,
      passphrase: passphrase,
    );

  static Future<BitcoinCashWallet> open({
    required String name,
    required WalletInfo walletInfo,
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
        BitcoinCashNetwork.mainnet,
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

    return BitcoinCashWallet(
      mnemonic: keysData.mnemonic,
      xpub: keysData.xPub,
      password: password,
      walletInfo: walletInfo,
      derivationInfo: await walletInfo.getDerivationInfo(),
      initialAddresses: snp?.addresses.map((addr) {
        try {
          BitcoinCashAddress(addr.address);
          return BitcoinAddressRecord(
            addr.address,
            index: addr.index,
            isHidden: addr.isHidden,
            isHiddenChecked: addr.isHiddenChecked,
            name: addr.name,
            type: P2pkhAddressType.p2pkh,
            network: BitcoinCashNetwork.mainnet,
          );
        } catch (_) {
          return BitcoinAddressRecord(
            AddressUtils.getCashAddrFormat(addr.address),
            index: addr.index,
            isHidden: addr.isHidden,
            isHiddenChecked: addr.isHiddenChecked,
            name: addr.name,
            type: P2pkhAddressType.p2pkh,
            network: BitcoinCashNetwork.mainnet,
          );
        }
      }).toList(),
      initialBalance: snp?.balance,
      seedBytes: keysData.mnemonic == null
          ? null
          : MnemonicBip39.toSeed(keysData.mnemonic!, passphrase: keysData.passphrase),
      encryptionFileUtils: encryptionFileUtils,
      initialRegularAddressIndex: snp?.regularAddressIndex,
      initialChangeAddressIndex: snp?.changeAddressIndex,
      addressPageType: P2pkhAddressType.p2pkh,
      passphrase: keysData.passphrase,
    );
  }

  List<BitcoinCashToken> _tokens = [];

  @override
  List<BitcoinCashToken> get cashTokens => List.unmodifiable(_tokens);

  // The devices don't sign the token data of a coin, so a hardware wallet only shows its BCH
  bool get hasTokenSupport => !walletInfo.isHardwareWallet;

  @override
  Future<void> init() async {
    if (hasTokenSupport) await _loadTokens();
    await super.init();
  }

  Future<void> _loadTokens() async {
    final savedTokens = await BitcoinCashToken.getAllForWallet(walletInfo.name);
    final defaultTokens = DefaultBitcoinCashTokens().initialTokens;

    _tokens = [
      for (final token in defaultTokens)
        BitcoinCashToken.copyWith(
          token,
          enabled: savedTokens.firstWhereOrNull((saved) => saved == token)?.enabled,
          walletName: walletInfo.name,
        ),
      ...savedTokens.where((saved) => !defaultTokens.contains(saved)),
    ];

    for (final token in _tokens.where((token) => token.enabled)) {
      balance[token] = ElectrumBalance.zero(token);
    }
  }

  Future<void> addToken(BitcoinCashToken token) async {
    token
      ..walletName = walletInfo.name
      ..isPotentialScam = token.isPotentialScam || _imitatesDefaultToken(token);
    await token.save();
    _tokens = [..._tokens.where((other) => other != token), token];

    // An edited token equals the one it replaces, so the old one has to go first
    balance.remove(token);
    if (token.enabled) {
      balance[token] = ElectrumBalance.zero(token);
      await updateTokenBalances();
    }
    await updateTokenTransactions();
  }

  Future<void> deleteToken(BitcoinCashToken token) async {
    await BitcoinCashToken.deleteForWallet(walletInfo.name, token.category);
    _tokens = _tokens.where((other) => other != token).toList();
    balance.remove(token);
    await updateTokenTransactions();
  }

  static bool _imitatesDefaultToken(BitcoinCashToken token) {
    final symbol = normalizeHomoglyphs(token.symbol.trim().toUpperCase());
    if (symbol == CryptoCurrency.bch.title) return true;

    return DefaultBitcoinCashTokens()
        .initialTokens
        .any((other) => other.symbol == symbol && other != token);
  }

  @override
  Future<void> updateBalance() async {
    await super.updateBalance();
    await updateTokenBalances();
    await updateTokenTransactions();
  }

  /// Loads the payments again that the history doesn't show right: from before their token was
  /// added, with an input that the server left out, or with a token that the user has corrected or
  /// deleted since.
  Future<void> updateTokenTransactions() async {
    final outdated = transactionHistory.transactions.values.where(_showsOutdatedToken).toList();
    if (outdated.isEmpty || !electrumClient.isConnected) return;

    final infos = await Future.wait(
      outdated.map(
          (transaction) => fetchTransactionInfos(hash: transaction.id, height: transaction.height)),
    );
    infos
        .expand((info) => info)
        // Without all inputs the amount is unknown, the next update tries again
        .where((info) => info.additionalInfo["hasMissingInputTx"] != true)
        .forEach(transactionHistory.addOne);
    await transactionHistory.save();
  }

  bool _showsOutdatedToken(ElectrumTransactionInfo transaction) {
    final hidden = transaction.additionalInfo["hiddenTokens"] as List<dynamic>? ?? const [];
    final shown = transaction.amount.currency;

    return _tokens.any((token) => hidden.contains(token.category)) ||
        (shown is BitcoinCashToken &&
            !_tokens.any((token) =>
                token == shown &&
                token.name == shown.name &&
                token.symbol == shown.symbol &&
                token.decimal == shown.decimal));
  }

  Future<void> updateTokenBalances() async {
    final enabledTokens = _tokens.where((token) => token.enabled).toList();
    if (enabledTokens.isEmpty || !electrumClient.isConnected) return;

    try {
      final coins = await fetchTokenUnspents();
      if (coins == null) {
        printV("updateTokenBalances: incomplete answer, keeping existing balances");
        return;
      }

      for (final token in enabledTokens) {
        // The token can be switched off while its balance is on the way
        if (!token.enabled || !_tokens.contains(token)) continue;

        balance[token] = tokenBalance(token, coins);
      }
    } catch (e) {
      printV("updateTokenBalances failed: $e");
    }
  }

  @visibleForTesting
  static ElectrumBalance tokenBalance(
    BitcoinCashToken token,
    List<BitcoinCashTokenUnspent> coins,
  ) {
    var confirmed = Money.zero(token);
    var unconfirmed = Money.zero(token);

    for (final coin in coins) {
      if (!coin.isFungibleOnly || coin.token.category != token.category) continue;

      final amount = Money(coin.token.amount, token);
      if (coin.isConfirmed) {
        confirmed += amount;
      } else {
        unconfirmed += amount;
      }
    }

    return ElectrumBalance(
      confirmed: confirmed,
      unconfirmed: unconfirmed,
      frozen: Money.zero(token),
    );
  }

  /// The coins that carry a token, or null when the server did not answer for every address.
  ///
  /// They are kept apart from [unspentCoins], which a payment in BCH spends from.
  Future<List<BitcoinCashTokenUnspent>?> fetchTokenUnspents() async {
    final addressByScriptHash = {
      for (final address in walletAddresses.allAddresses) address.getScriptHash(network): address,
    };
    final scriptHashes = addressByScriptHash.keys.toList();
    final unspents = <String, List<Map<String, dynamic>>>{};

    if (shouldUseBatchFetching) {
      for (final chunk in scriptHashes.slices(ElectrumWalletBase.addressHistoryChunkSize)) {
        unspents.addAll(await electrumClient.getBatchUnspent(
          chunk,
          tokenFilter: ElectrumClient.tokensOnlyFilter,
        ));
      }
    } else {
      await Future.wait(scriptHashes.map((scriptHash) async {
        final result = await electrumClient.getListUnspent(
          scriptHash,
          tokenFilter: ElectrumClient.tokensOnlyFilter,
        );
        if (result != null) unspents[scriptHash] = result;
      }));
    }

    if (unspents.length != scriptHashes.length) return null;

    return [
      for (final entry in unspents.entries)
        for (final unspent in entry.value)
          // A server that doesn't know the filter returns coins without a token
          if (unspent["token_data"] != null)
            BitcoinCashTokenUnspent.fromJSON(addressByScriptHash[entry.key]!, unspent),
    ];
  }

  Money estimateTokenFee(TransactionPriority priority) =>
      Money(BitcoinCashTokenTransaction.estimateFee(feeRate(priority)), currency);

  @override
  Future<PendingTransaction> createTransaction(Object credentials) async {
    final transactionCredentials = credentials as BitcoinTransactionCredentials;
    final outputCurrency = transactionCredentials.outputs.first.cryptoAmount.currency;

    final tx = (outputCurrency is BitcoinCashToken
        ? await _createTokenTransaction(transactionCredentials, outputCurrency)
        : await super.createTransaction(credentials)) as PendingBitcoinTransaction;

    if (tx.shouldCommitUR()) {
      // The xpub does not tell the fingerprint of the seed
      final masterFingerprint = Uint8List(4);
      tx.unsignedPsbt = buildForkedPsbt(
        inputs: await _psbtInputs(tx.utxos, tx.publicKeys!, masterFingerprint),
        outputs: tx.outputs,
        publicKeys: tx.publicKeys!,
        masterFingerprint: masterFingerprint,
      );
    }
    return tx;
  }

  Future<PendingTransaction> _createTokenTransaction(
    BitcoinTransactionCredentials credentials,
    BitcoinCashToken token,
  ) async {
    if (!hasTokenSupport) throw const BitcoinCashTokenHardwareWalletException();

    final sendAll = credentials.outputs.any((output) => output.sendAll);
    if (sendAll && credentials.outputs.length > 1) {
      throw BitcoinTransactionWrongBalanceException();
    }

    final memo = credentials.outputs.first.memo;
    final recipients = [
      for (final output in credentials.outputs)
        BitcoinCashTokenRecipient(
          address: AddressUtils.parseTokenAddress(
            output.isParsedAddress ? output.extractedAddress! : output.address,
          ),
          amount: output.cryptoAmount.amount,
        ),
    ];

    await updateAllUnspents();
    final tokenCoins = await fetchTokenUnspents();
    if (tokenCoins == null) {
      throw const ConnectionException("The server did not return the coins of this wallet.");
    }

    final coins = (await spendableCoins(
      selection: credentials.coinSelection,
      coinType: credentials.coinTypeToSpendFrom,
    ))
        .cast<BitcoinUnspent>()
      ..shuffle(Random.secure());

    final changeAddress = await walletAddresses.getChangeAddress();
    final feeRateInt = credentials.feeRate ?? feeRate(credentials.priority!);

    final plan = BitcoinCashTokenTransaction.build(
      token: token,
      recipients: recipients,
      tokenCoins: tokenCoins,
      coins: coins,
      changeAddress: BitcoinCashAddress(changeAddress.address).baseAddress,
      feeRate: feeRateInt,
      dustAmount: networkDustAmount,
      sendAll: sendAll,
      memo: memo,
    );

    final publicKeys = publicKeysForRecords([
      for (final coin in plan.inputs) coin.bitcoinAddressRecord,
      changeAddress,
    ]);
    final utxos = tokenTransactionUtxos(plan, publicKeys);

    return PendingBitcoinTransaction(
      signTokenTransaction(plan, utxos, memo: memo),
      type,
      accountIndex: null,
      electrumClient: electrumClient,
      amount: plan.amount,
      fee: Money(plan.fee, currency),
      feeRate: feeRateInt.toString(),
      network: network,
      hasChange: plan.hasChange,
      isSendAll: sendAll,
      utxos: utxos,
      publicKeys: publicKeys,
      isViewOnly: keys.privateKey.isEmpty,
    )..addListener((transaction) async {
        transactionHistory.addOne(transaction);
        await updateAllUnspents();
        await updateBalance();
      });
  }

  @visibleForTesting
  Map<String, PublicKeyWithDerivationPath> publicKeysForRecords(
    List<BaseBitcoinAddressRecord> records,
  ) =>
      {
        for (final record in records)
          BitcoinCashAddress(record.address).baseAddress.pubKeyHash(): publicKeyForRecord(record),
      };

  @visibleForTesting
  List<UtxoWithAddress> tokenTransactionUtxos(
    BitcoinCashTokenTransaction plan,
    Map<String, PublicKeyWithDerivationPath> publicKeys,
  ) =>
      plan.inputs.map((coin) {
        final address = BitcoinCashAddress(coin.address).baseAddress;
        return UtxoWithAddress(
          utxo: BitcoinUtxo(
            txHash: coin.hash,
            value: BigInt.from(coin.value),
            vout: coin.vout,
            scriptType: P2pkhAddressType.p2pkh,
            token: coin is BitcoinCashTokenUnspent ? coin.token : null,
          ),
          ownerDetails: UtxoAddressDetails(
            publicKey: publicKeys[address.pubKeyHash()]!.publicKey,
            address: address,
          ),
        );
      }).toList();

  /// Without the keys the transaction stays unsigned, for a device that has them.
  @visibleForTesting
  BtcTransaction signTokenTransaction(
    BitcoinCashTokenTransaction plan,
    List<UtxoWithAddress> utxos, {
    String? memo,
  }) {
    final privateKeys = <String, ECPrivate>{
      if (keys.privateKey.isNotEmpty)
        for (var i = 0; i < utxos.length; i++)
          utxos[i].public().toHex(): generateECPrivate(
            hd: hdForAddressRecord(record: plan.inputs[i].bitcoinAddressRecord),
            index: plan.inputs[i].bitcoinAddressRecord.index,
            network: network,
          ),
    };

    return ForkedTransactionBuilder(
      utxos: utxos,
      outputs: plan.outputs,
      fee: plan.fee,
      network: BitcoinCashNetwork.mainnet,
      memo: memo,
      inputOrdering: BitcoinOrdering.shuffle,
      outputOrdering: BitcoinOrdering.shuffle,
    ).buildTransaction(
      (digest, utxo, publicKey, sighash) =>
          privateKeys[publicKey]?.signInput(digest, sigHash: sighash) ?? "",
    );
  }

  bitbox.ECPair generateKeyPair({required Bip32Slip10Secp256k1 hd, required int index}) =>
      bitbox.ECPair.fromPrivateKey(
        Uint8List.fromList(hd.childKey(Bip32KeyIndex(index)).privateKey.raw),
      );

  @override
  int calculateEstimatedFeeWithFeeRate(
    int feeRate,
    int? amount, {
    required List<Unspent> candidates,
    int? outputsCount,
    int? size,
  }) {
    int inputsCount = 0;
    int totalValue = 0;

    for (final input in candidates) {
      inputsCount++;
      totalValue += input.value;
      if (amount != null && totalValue >= amount) {
        break;
      }
    }

    if (amount != null && totalValue < amount) return 0;

    final _outputsCount = outputsCount ?? (amount != null ? 2 : 1);

    return feeAmountWithFeeRate(feeRate, inputsCount, _outputsCount);
  }

  @override
  int feeRate(TransactionPriority priority) {
    if (priority is BitcoinCashTransactionPriority) {
      switch (priority) {
        case BitcoinCashTransactionPriority.slow:
          return 1;
        case BitcoinCashTransactionPriority.medium:
          return 5;
        case BitcoinCashTransactionPriority.fast:
          return 10;
      }
    }

    return 0;
  }

  @override
  String signMessageWithKey(String message, Bip32Slip10Secp256k1 hd) {
    final priv = ECPrivate.fromWif(
      WifEncoder.encode(hd.privateKey.raw, netVer: network.wifNetVer),
      netVersion: network.wifNetVer,
    );
    return priv.signMessage(StringUtils.encode(message));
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

    final readyInputs = await _psbtInputs(utxos, publicKeys, masterFingerprint);

    final orderedOutputs = orderOutputs(outputs, outputOrdering).map((o) {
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

    final rawHex = await (hardwareWalletService! as BitcoinCashHardwareWalletService)
        .signBitcoinCashTransaction(
      outputs: orderedOutputs.toList(),
      inputs: readyInputs,
      publicKeys: publicKeys,
    );

    return BtcTransaction.fromRaw(rawHex);
  }

  Future<List<PSBTReadyUtxoWithAddress>> _psbtInputs(
    List<UtxoWithAddress> utxos,
    Map<String, PublicKeyWithDerivationPath> publicKeys,
    Uint8List masterFingerprint,
  ) async {
    final readyInputs = <PSBTReadyUtxoWithAddress>[];
    for (final utxo in utxos) {
      final rawTx = await electrumClient.getTransactionHex(hash: utxo.utxo.txHash);
      if (rawTx.isEmpty) {
        throw ServerResponseException("The server did not send transaction ${utxo.utxo.txHash}");
      }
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
    return readyInputs;
  }

  @override
  Uri coinControlUrl(String txId) => Uri.https("blockchair.com", "/bitcoin-cash/transaction/${txId}");
}
