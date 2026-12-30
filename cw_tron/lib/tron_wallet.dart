import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:cw_core/utils/bip39_seed.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/amount/money.dart';
import "package:cw_core/balance.dart";
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/encryption_file_utils.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/history_fetch_schedule.dart";
import 'package:cw_core/node.dart';
import 'package:cw_core/pathForWallet.dart';
import 'package:cw_core/pending_transaction.dart';
import "package:cw_core/periodic_updates.dart";
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_priority.dart';
import "package:cw_core/utils/homoglyph_normalizer.dart";
import "package:cw_core/utils/print_verbose.dart";
import 'package:cw_core/wallet_addresses.dart';
import "package:cw_core/coin_control/coin_selection.dart";
import 'package:cw_core/wallet_base.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_keys_file.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_tron/default_tron_tokens.dart';
import 'package:cw_tron/tron_abi.dart';
import 'package:cw_tron/tron_balance.dart';
import 'package:cw_tron/tron_client.dart';
import 'package:cw_tron/tron_exception.dart';
import 'package:cw_core/tron_token.dart';
import 'package:cw_tron/tron_transaction_credentials.dart';
import 'package:cw_tron/tron_transaction_history.dart';
import 'package:cw_tron/tron_transaction_info.dart';
import 'package:cw_tron/tron_wallet_addresses.dart';
import 'package:mobx/mobx.dart';
import 'package:on_chain/on_chain.dart';
import "package:shared_preferences/shared_preferences.dart";

part 'tron_wallet.g.dart';

class TronWallet = TronWalletBase with _$TronWallet;

abstract class TronWalletBase
    extends WalletBase<TronBalance, TronTransactionHistory, TronTransactionInfo>
    with Store, WalletKeysFile, PeriodicUpdates {
  TronWalletBase({
    required WalletInfo walletInfo,
    required DerivationInfo derivationInfo,
    String? mnemonic,
    String? privateKey,
    required String password,
    TronBalance? initialBalance,
    required this.encryptionFileUtils,
    this.passphrase,
  })  : syncStatus = const NotConnectedSyncStatus(),
        _password = password,
        _mnemonic = mnemonic,
        _hexPrivateKey = privateKey,
        _client = TronClient(),
        walletAddresses = TronWalletAddresses(walletInfo),
        balance = ObservableMap<CryptoCurrency, TronBalance>.of(
          {CryptoCurrency.trx: initialBalance ?? TronBalance(Money.zero(CryptoCurrency.trx))},
        ),
        super(walletInfo, derivationInfo) {
    this.walletInfo = walletInfo;
    transactionHistory = TronTransactionHistory(
        walletInfo: walletInfo, password: password, encryptionFileUtils: encryptionFileUtils);
  }

  final String? _mnemonic;
  final String? _hexPrivateKey;
  final String _password;
  final EncryptionFileUtils encryptionFileUtils;

  final ObservableList<TronToken> _tronTokens = ObservableList<TronToken>();
  Future<Map<CryptoCurrency, TronBalance>?>? _heldTokenBalancesInFlight;

  late final TronPrivateKey _tronPrivateKey;

  late final TronPublicKey _tronPublicKey;

  TronPublicKey get tronPublicKey => _tronPublicKey;

  TronPrivateKey get tronPrivateKey => _tronPrivateKey;

  late String _tronAddress;

  late final TronClient _client;

  @override
  final historyFetchSchedule =
      HistoryFetchSchedule(firstRefreshInterval: const Duration(minutes: 1));

  @override
  Duration get updateInterval => const Duration(seconds: 30);

  /// TRC20 symbol and decimals by contract address; they never change on-chain.
  final Map<String, CryptoCurrency> _trc20Currencies = {};

  @override
  WalletAddresses walletAddresses;

  @observable
  Money? nativeTxEstimatedFee;

  @observable
  Money? trc20EstimatedFee;

  @override
  @observable
  SyncStatus syncStatus;

  @override
  @observable
  late ObservableMap<CryptoCurrency, TronBalance> balance;

  Future<void> init() async {
    await initTronTokens();

    await walletAddresses.init();
    await transactionHistory.init();
    _tronPrivateKey = await getPrivateKey(
      mnemonic: _mnemonic,
      privateKey: _hexPrivateKey,
      password: _password,
      passphrase: passphrase,
    );

    _tronPublicKey = _tronPrivateKey.publicKey();

    _tronAddress = _tronPublicKey.toAddress().toString();

    walletAddresses.address = _tronAddress;

    await save();
  }

  static Future<TronWallet> open({
    required String name,
    required String password,
    required WalletInfo walletInfo,
    required EncryptionFileUtils encryptionFileUtils,
  }) async {
    final hasKeysFile = await WalletKeysFile.hasKeysFile(name, walletInfo.type);
    final path = await pathForWallet(name: name, type: walletInfo.type);

    Map<String, dynamic>? data;
    try {
      final jsonSource = await encryptionFileUtils.read(path: path, password: password);

      data = json.decode(jsonSource) as Map<String, dynamic>;
    } catch (e) {
      if (!hasKeysFile) rethrow;
    }

    final balance = TronBalance.fromJSON(data?['balance'] as String?, CryptoCurrency.trx) ??
        TronBalance(Money.zero(CryptoCurrency.trx));

    final WalletKeysData keysData;
    // Migrate wallet from the old scheme to then new .keys file scheme
    if (!hasKeysFile) {
      final mnemonic = data!['mnemonic'] as String?;
      final privateKey = data['private_key'] as String?;
      final passphrase = data['passphrase'] as String?;

      keysData = WalletKeysData(mnemonic: mnemonic, privateKey: privateKey, passphrase: passphrase);
    } else {
      keysData = await WalletKeysFile.readKeysFile(
        name,
        walletInfo.type,
        password,
        encryptionFileUtils,
      );
    }

    final derivationInfo = await walletInfo.getDerivationInfo();

    return TronWallet(
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      password: password,
      mnemonic: keysData.mnemonic,
      privateKey: keysData.privateKey,
      passphrase: keysData.passphrase,
      initialBalance: balance,
      encryptionFileUtils: encryptionFileUtils,
    );
  }

  Future<void> addInitialTokens() async {
    final initialTronTokens = DefaultTronTokens().initialTronTokens;

    for (var token in initialTronTokens) {
      final existingToken = _findCachedToken(token.contractAddress);

      final newToken = TronToken.copyWith(
        token,
        enabled: existingToken?.enabled ?? token.enabled,
        walletName: walletInfo.name,
      );

      await newToken.save();
      _upsertCachedToken(newToken);
    }
  }

  Future<void> initTronTokens() async {
    final tokens = await TronToken.getAllForWallet(walletInfo.name);
    _tronTokens
      ..clear()
      ..addAll(tokens);
  }

  TronToken? _findCachedToken(String contractAddress) {
    for (final token in _tronTokens) {
      if (token.contractAddress == contractAddress) return token;
    }

    return null;
  }

  @action
  void _upsertCachedToken(TronToken token) {
    _tronTokens.removeWhere((t) => t.contractAddress == token.contractAddress);
    _tronTokens.add(token);
  }

  String idFor(String name, WalletType type) => '${walletTypeToString(type).toLowerCase()}_$name';

  Future<TronPrivateKey> getPrivateKey({
    String? mnemonic,
    String? privateKey,
    required String password,
    String? passphrase,
  }) async {
    assert(mnemonic != null || privateKey != null);

    if (privateKey != null) return TronPrivateKey(privateKey);

    final seed = bip39MnemonicToSeed(mnemonic!, passphrase: passphrase ?? '');

    // Derive a TRON private key from the seed
    final bip44 = Bip44.fromSeed(seed, Bip44Coins.tron);

    final childKey = bip44.deriveDefaultPath;

    return TronPrivateKey.fromBytes(childKey.privateKey.raw);
  }

  @override
  Future<int> calculateEstimatedFee(TransactionPriority priority, int? amount,
          {CoinSelection selection = const AllCoinSelection()}) async =>
      0;

  @override
  Future<void> changePassword(String password) => throw UnimplementedError("changePassword");

  @override
  Future<void> close({bool shouldCleanup = false}) async => stopUpdateTimer();

  @action
  @override
  Future<void> connectToNode({required Node node}) async {
    try {
      syncStatus = ConnectingSyncStatus();

      final isConnected = _client.connect(node);

      if (!isConnected) {
        throw ConnectionException("${walletInfo.type.name.toUpperCase()} Node connection failed");
      }

      startUpdateTimer();

      syncStatus = ConnectedSyncStatus();
    } catch (e) {
      syncStatus = FailedSyncStatus();
    }
  }

  Future<void> _getEstimatedFees() async {
    final nativeFee = await _getNativeTxFee();
    nativeTxEstimatedFee = Money.fromInt(nativeFee, currency);

    final trc20Fee = await _getTrc20TxFee();
    trc20EstimatedFee = Money.fromInt(trc20Fee, currency);

    log('Native Estimated Fee: $nativeTxEstimatedFee');
    log('TRC20 Estimated Fee: $trc20EstimatedFee');
  }

  Future<int> _getNativeTxFee() async {
    try {
      final fee = await _client.getEstimatedFee(_tronPublicKey.toAddress());
      return fee;
    } catch (e) {
      log(e.toString());
      return 0;
    }
  }

  Future<int> _getTrc20TxFee() async {
    try {
      final trc20fee = await _client.getTRCEstimatedFee(_tronPublicKey.toAddress());
      return trc20fee;
    } catch (e) {
      log(e.toString());
      return 0;
    }
  }

  @action
  @override
  Future<void> startSync() async {
    try {
      syncStatus = AttemptingSyncStatus();

      // Verify node health before attempting to sync
      final isHealthy = await checkNodeHealth();
      if (!isHealthy) {
        syncStatus = FailedSyncStatus();
        return;
      }

      unawaited(_getEstimatedFees());

      await _updateBalance();

      unawaited(updateTransactionsHistory());

      syncStatus = SyncedSyncStatus();
    } catch (e) {
      syncStatus = FailedSyncStatus();
    }
  }

  @override
  Future<PendingTransaction> createTransaction(Object credentials) async {
    final tronCredentials = credentials as TronTransactionCredentials;

    final outputs = tronCredentials.outputs;

    final hasMultiDestination = outputs.length > 1;

    final transactionCurrency = resolveTransactionCurrency(tronCredentials.currency, balance.keys);

    final tokenBalance = balance[transactionCurrency]!;
    if (tokenBalance.isUnknown) {
      throw ConnectionException("Could not fetch the ${transactionCurrency.title} balance.");
    }
    final walletBalanceForCurrency = tokenBalance.balance;

    var totalAmount = Money.zero(transactionCurrency);
    var shouldSendAll = false;
    if (hasMultiDestination) {
      // Tron does not have multi Destination right now
      throw TronTransactionCreationException(transactionCurrency);
    } else {
      final output = outputs.first;

      shouldSendAll = output.sendAll;

      if (shouldSendAll) {
        totalAmount = walletBalanceForCurrency;
      } else {
        totalAmount = output.cryptoAmount.copyWith(currency: transactionCurrency);
      }

      if (walletBalanceForCurrency < totalAmount || totalAmount < Money.zero(transactionCurrency)) {
        throw TronTransactionCreationException(transactionCurrency);
      }
    }

    final tronBalance = balance[CryptoCurrency.trx]?.balance ?? Money.zero(CryptoCurrency.trx);

    final pendingTransaction = await _client.signTransaction(
      ownerPrivKey: _tronPrivateKey,
      toAddress: tronCredentials.outputs.first.isParsedAddress
          ? tronCredentials.outputs.first.extractedAddress!
          : tronCredentials.outputs.first.address,
      amount: totalAmount,
      tronBalance: tronBalance.amount,
      sendAll: shouldSendAll,
    );

    return pendingTransaction;
  }

  static CryptoCurrency resolveTransactionCurrency(
    CryptoCurrency requestedCurrency,
    Iterable<CryptoCurrency> availableCurrencies,
  ) =>
      availableCurrencies.firstWhere(
        requestedCurrency.isSameAsset,
        orElse: () => throw TransactionGenerationException(
          "Currency ${requestedCurrency.title} ${requestedCurrency.tag} is not accessible in the wallet, try to enable it first.",
        ),
      );

  @override
  Future<void> updateTransactionsHistory() async {
    if (historyFetchSchedule.isFetching) {
      return;
    }

    historyFetchSchedule.onFetchStarted(balance);
    bool isComplete = true;

    Future<void> fetchPart(Future<void> request) async {
      try {
        await request;
      } catch (e) {
        printV("Error fetching transactions: $e");
        isComplete = false;
      }
    }

    await fetchPart(fetchTransactions());
    await fetchPart(fetchTrc20ExcludedTransactions());

    historyFetchSchedule.onFetchFinished(isComplete: isComplete);
  }

  Future<bool> checkIfScanProviderIsEnabled() async {
    try {
      return (await SharedPreferences.getInstance()).getBool("use_trongrid") ?? true;
    } catch (e) {
      printV("Could not read the TronGrid preference: $e");
      return false;
    }
  }

  @override
  Future<Map<String, TronTransactionInfo>> fetchTransactions() async {
    if (!await checkIfScanProviderIsEnabled()) {
      return transactionHistory.transactions;
    }

    final address = _tronAddress;

    final transactions = await _client.fetchTransactions(address);

    final Map<String, TronTransactionInfo> result = {};

    final contract = ContractABI.fromJson(trc20Abi, isTron: true);

    final ownerAddress = TronAddress(_tronAddress);

    // Looked up once per token contract in this update, not once per transaction.
    final Map<String, CryptoCurrency> trc20Currencies = {};

    for (var transactionModel in transactions) {
      // A transaction that can't be parsed must not drop the rest of the history.
      try {
        if (transactionModel.isError) {
          continue;
        }

        // Filter out spam transactions that involve receiving TRC10 assets transaction, we deal with TRX and TRC20 transactions
        if (transactionModel.contracts?.first.type == "TransferAssetContract") {
          continue;
        }

        final saved = transactionHistory.transactions[transactionModel.hash];
        if (!transactionModel.isTrc20TransferCall &&
            saved != null &&
            saved.amount.currency.symbol != currency.symbol) {
          continue;
        }

        // Only a TRC20 transfer moves tokens, any other contract call is a TRX transaction.
        var txCurrency = currency;
        if (transactionModel.isTrc20TransferCall) {
          final contractAddress = transactionModel.contractAddress!;
          txCurrency = trc20Currencies[contractAddress] ??=
              await _getTrc20Currency(contractAddress, contract, ownerAddress);
        }

        result[transactionModel.hash] = TronTransactionInfo(
          id: transactionModel.hash,
          amount: Money(transactionModel.amount ?? BigInt.zero, txCurrency),
          direction: TronAddress(transactionModel.from!, visible: false).toAddress() == address
              ? TransactionDirection.outgoing
              : TransactionDirection.incoming,
          blockTime: transactionModel.date,
          fee: transactionModel.fee != null ? Money.fromInt(transactionModel.fee!, currency) : null,
          to: transactionModel.to,
          from: transactionModel.from,
          isPending: false,
        );
      } catch (e) {
        printV("Skipping Tron transaction ${transactionModel.txID}: $e");
      }
    }

    transactionHistory.addMany(result);

    await transactionHistory.save();

    return transactionHistory.transactions;
  }

  Future<CryptoCurrency> _getTrc20Currency(
    String contractAddress,
    ContractABI contract,
    TronAddress ownerAddress,
  ) async {
    final cachedCurrency = _trc20Currencies[contractAddress];
    if (cachedCurrency != null) {
      return cachedCurrency;
    }

    final tokenAddress = TronAddress(contractAddress);

    final tokenSymbol = await _client.getTokenDetail(
      contract,
      "symbol",
      ownerAddress,
      tokenAddress,
    ) as String?;

    final decimals = (await _client.getTokenDetail(
      contract,
      "decimals",
      ownerAddress,
      tokenAddress,
    ) as BigInt?)
        ?.toInt();

    final txCurrency = CryptoCurrency(
      name: tokenSymbol ?? "",
      title: tokenSymbol ?? "",
      decimals: decimals ?? currency.decimals,
    );

    // Failed lookups aren't cached, so the next history update retries them.
    if (tokenSymbol != null && decimals != null) {
      _trc20Currencies[contractAddress] = txCurrency;
    }

    return txCurrency;
  }

  Future<void> fetchTrc20ExcludedTransactions() async {
    if (!await checkIfScanProviderIsEnabled()) {
      return;
    }

    final address = _tronAddress;

    final transactions = await _client.fetchTrc20ExcludedTransactions(address);

    final Map<String, TronTransactionInfo> result = {};

    for (final transactionModel in transactions) {
      try {
        final saved = transactionHistory.transactions[transactionModel.hash];
        if (saved != null && saved.amount.currency.symbol != currency.symbol) {
          continue;
        }

        result[transactionModel.hash] = TronTransactionInfo(
          id: transactionModel.hash,
          amount: Money(transactionModel.amount ?? BigInt.zero, transactionModel.currency),
          direction: transactionModel.from! == address
              ? TransactionDirection.outgoing
              : TransactionDirection.incoming,
          blockTime: transactionModel.date,
          // The TRC20 index has no real fee (its model reports 0), so keep the saved TRX row's.
          fee: saved?.fee ??
              (transactionModel.fee != null
                  ? Money.fromInt(transactionModel.fee!, currency)
                  : null),
          to: transactionModel.to,
          from: transactionModel.from,
          isPending: false,
        );
      } catch (e) {
        printV("Skipping Tron TRC20 transaction ${transactionModel.transactionId}: $e");
      }
    }

    transactionHistory.addMany(result);

    await transactionHistory.save();
  }

  @override
  Object get keys => throw UnimplementedError("keys");

  @override
  Future<void> rescan({required int height}) => throw UnimplementedError("rescan");

  @override
  Future<void> save() async {
    if (!(await WalletKeysFile.hasKeysFile(walletInfo.name, walletInfo.type))) {
      await saveKeysFile(_password, encryptionFileUtils);
      saveKeysFile(_password, encryptionFileUtils, true);
    }

    await walletAddresses.updateAddressesInBox();
    final path = await makePath();
    await encryptionFileUtils.write(path: path, password: _password, data: toJSON());
    await transactionHistory.save();
  }

  @override
  String? get seed => _mnemonic;

  @override
  String get privateKey => _tronPrivateKey.toHex();

  @override
  WalletKeysData get walletKeysData => WalletKeysData(
        mnemonic: _mnemonic,
        privateKey: privateKey,
        passphrase: passphrase,
      );

  String toJSON() => json.encode({
        'mnemonic': _mnemonic,
        'private_key': privateKey,
        'balance': balance[currency]!.toJSON(),
        'passphrase': passphrase,
      });

  Future<void> _updateBalance() async {
    final previousBalance = balance[currency]!.available;
    balance[currency] = await _fetchTronBalance();

    for (final token in _tronTokens.where((token) => token.enabled).toList()) {
      await _updateTronTokenBalance(token);
    }

    // This runs on every poll and saving re-encrypts the wallet files, so only save if there is a
    // change. The native balance is the only balance stored in the wallet file.
    if (balance[currency]!.available != previousBalance) {
      await save();
    }
  }

  Future<TronBalance> _fetchTronBalance() async {
    try {
      final amount = await _client.getBalance(_tronPublicKey.toAddress());
      return TronBalance(Money(amount, CryptoCurrency.trx));
    } catch (e) {
      printV("Failed to fetch the TRX balance: $e");
      return balance[currency]!;
    }
  }

  Future<void> _updateTronTokenBalance(TronToken token) async {
    if (!token.enabled) {
      balance.remove(token);
      return;
    }

    final previous = balance[token];
    TronBalance fetched;
    try {
      fetched = await fetchTokenBalance(token);
    } catch (e) {
      printV("Failed to fetch the ${token.symbol} balance: $e");
      if (!identical(balance[token], previous)) {
        return;
      }
      fetched = TronBalance(
        previous?.available ?? Money.zero(token),
        status: previous == null || previous.isUnknown ? BalanceStatus.unknown : BalanceStatus.stale,
      );
    }
    if (identical(_findCachedToken(token.contractAddress), token)) {
      balance[token] = fetched;
    }
  }

  @override
  Future<void>? updateBalance() async => await _updateBalance();

  @override
  Future<bool> checkNodeHealth() async {
    try {
      // Check native balance
      await _client.getBalance(_tronPublicKey.toAddress());

      // Check USDT token balance
      final usdtContractAddress = DefaultTronTokens().usdt.contractAddress;
      await _client.fetchTronTokenBalances(_tronAddress, usdtContractAddress,
          throwOnError: true, currency: CryptoCurrency.usdttrc20);

      return true;
    } catch (e) {
      return false;
    }
  }

  @override
  List<TronToken> getTokens() => _tronTokens.toList();

  Future<Map<CryptoCurrency, TronBalance>?> discoverTokenBalances() =>
      _heldTokenBalancesInFlight ??= _discoverTokenBalances().whenComplete(() {
        _heldTokenBalancesInFlight = null;
      });

  Future<Map<CryptoCurrency, TronBalance>?> _discoverTokenBalances() async {
    if (!await checkIfScanProviderIsEnabled()) {
      return null;
    }

    final amounts = await _client.fetchHeldTokenAmounts(_tronAddress);
    final known = _tronTokens.map((token) => token.contractAddress).toSet();
    final missing = amounts.keys.where((address) => !known.contains(address)).toList();
    final protectedSymbols = {
      currency.title,
      for (final token in DefaultTronTokens().initialTronTokens) token.title,
    };

    const batchSize = 5;
    for (var i = 0; i < missing.length; i += batchSize) {
      final batch = missing.skip(i).take(batchSize);
      final tokens = await Future.wait(batch.map(getTronToken));
      final discovered = <TronToken>[];
      for (final token in tokens.whereType<TronToken>()) {
        if (_findCachedToken(token.contractAddress) != null) {
          continue;
        }

        final newToken = TronToken(
          name: token.name,
          symbol: token.symbol,
          contractAddress: token.contractAddress,
          decimal: token.decimal,
          enabled: false,
          isPotentialScam: protectedSymbols.contains(normalizeHomoglyphs(token.title.trim())),
          walletName: walletInfo.name,
        );
        await newToken.save();
        discovered.add(newToken);
      }
      _tronTokens.addAll(discovered);
    }

    return {
      for (final token in _tronTokens)
        token: TronBalance(Money(amounts[token.contractAddress] ?? BigInt.zero, token)),
    };
  }

  Future<void> addTronToken(TronToken token) async {
    String? iconPath;
    if ((token.iconPath == null || token.iconPath!.isEmpty) && !token.isPotentialScam) {
      try {
        iconPath = CryptoCurrency.all
            .firstWhere((element) => element.title.toUpperCase() == token.symbol.toUpperCase())
            .iconPath;
      } catch (_) {}
    } else if (!token.isPotentialScam) {
      iconPath = token.iconPath;
    }

    final newToken = TronToken(
      name: token.name,
      symbol: token.symbol,
      contractAddress: token.contractAddress,
      decimal: token.decimal,
      enabled: token.enabled,
      tag: token.tag ?? "TRX",
      iconPath: iconPath,
      isPotentialScam: token.isPotentialScam,
      walletName: walletInfo.name,
    );

    await newToken.save();
    _upsertCachedToken(newToken);
    await _updateTronTokenBalance(newToken);
  }

  Future<void> deleteTronToken(TronToken token) async {
    await TronToken.deleteForWallet(walletInfo.name, token.contractAddress);
    _tronTokens.removeWhere((t) => t.contractAddress == token.contractAddress);

    balance.remove(token);
    await _removeTokenTransactionsInHistory(token);
    unawaited(updateTransactionsHistory());
    _updateBalance();
  }

  Future<void> _removeTokenTransactionsInHistory(TronToken token) async {
    transactionHistory.transactions
        .removeWhere((key, value) => value.amount.currency.symbol == token.title);
    await transactionHistory.save();
  }

  Future<TronToken?> getTronToken(String contractAddress) async =>
      await _client.getTronToken(contractAddress, _tronAddress);

  @override
  Future<TronBalance> fetchTokenBalance(CryptoCurrency token) => _client.fetchTronTokenBalances(
        _tronAddress,
        (token as TronToken).contractAddress,
        currency: token,
        throwOnError: true,
      );

  @override
  Future<String> signMessage(String message, {String? address}) async {
    return _tronPrivateKey.signPersonalMessage(ascii.encode(message));
  }

  @override
  Future<bool> verifyMessage(String message, String signature, {String? address}) async {
    if (address == null) return false;

    final pubKey = TronPublicKey.fromPersonalSignature(ascii.encode(message), signature)!;
    return pubKey.toAddress().toString() == address;
  }

  String getTronBase58AddressFromHex(String hexAddress) => TronAddress(hexAddress).toAddress();

  void updateScanProviderUsageState(bool isEnabled) {
    if (isEnabled) {
      unawaited(updateTransactionsHistory());
      startUpdateTimer();
    }
  }

  @override
  String get password => _password;

  @override
  final String? passphrase;
}
