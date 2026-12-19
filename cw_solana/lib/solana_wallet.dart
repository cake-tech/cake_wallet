import 'dart:async';
import 'dart:convert';

import 'package:cw_core/amount/money.dart';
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
import "package:cw_core/transaction_dust.dart";
import 'package:cw_core/transaction_priority.dart';
import 'package:cw_core/utils/homoglyph_normalizer.dart';
import 'package:cw_core/utils/print_verbose.dart';
import "package:cw_core/utils/suspicious_token_text.dart";
import 'package:cw_core/wallet_addresses.dart';
import "package:cw_core/coin_control/coin_selection.dart";
import 'package:cw_core/wallet_base.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_keys_file.dart';
import 'package:cw_solana/default_spl_tokens.dart';
import 'package:cw_solana/solana_balance.dart';
import 'package:cw_solana/solana_client.dart';
import 'package:cw_solana/solana_exceptions.dart';
import 'package:cw_solana/solana_transaction_credentials.dart';
import 'package:cw_solana/solana_transaction_history.dart';
import 'package:cw_solana/solana_transaction_info.dart';
import 'package:cw_solana/solana_transaction_model.dart';
import 'package:cw_solana/solana_wallet_addresses.dart';
import 'package:cw_core/spl_token.dart';
import 'package:hex/hex.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:on_chain/solana/solana.dart' hide Store;
import 'package:cw_core/utils/bip39_seed.dart';
import 'package:blockchain_utils/blockchain_utils.dart';

part 'solana_wallet.g.dart';

class SolanaWallet = SolanaWalletBase with _$SolanaWallet;

abstract class SolanaWalletBase
    extends WalletBase<SolanaBalance, SolanaTransactionHistory, SolanaTransactionInfo>
    with Store, WalletKeysFile, PeriodicUpdates {
  SolanaWalletBase({
    required WalletInfo walletInfo,
    required DerivationInfo derivationInfo,
    String? mnemonic,
    String? privateKey,
    required String password,
    SolanaBalance? initialBalance,
    required this.encryptionFileUtils,
    this.passphrase,
  })  : syncStatus = const NotConnectedSyncStatus(),
        _password = password,
        _mnemonic = mnemonic,
        _hexPrivateKey = privateKey,
        _client = SolanaWalletClient(),
        walletAddresses = SolanaWalletAddresses(walletInfo),
        balance = ObservableMap<CryptoCurrency, SolanaBalance>.of(
            {CryptoCurrency.sol: initialBalance ?? SolanaBalance.zero(CryptoCurrency.sol)}),
        super(walletInfo, derivationInfo) {
    this.walletInfo = walletInfo;
    transactionHistory = SolanaTransactionHistory(
      walletInfo: walletInfo,
      password: password,
      encryptionFileUtils: encryptionFileUtils,
    );

    _sharedPrefs.complete(SharedPreferences.getInstance());
  }

  final String _password;
  final String? _mnemonic;
  final String? _hexPrivateKey;
  final EncryptionFileUtils encryptionFileUtils;

  late final SolanaWalletClient _client;

  SolanaWalletClient get client => _client;

  @observable
  Money? estimatedFee;

  @override
  final historyFetchSchedule =
      HistoryFetchSchedule(firstRefreshInterval: const Duration(minutes: 1));

  @override
  Duration get updateInterval => const Duration(seconds: 30);

  Future<void>? _currentRefresh;

  Future<void>? _tokenRowsRefetch;

  final Set<String> _refetchedSignatures = {};

  List<SPLToken> _splTokens = [];

  @override
  WalletAddresses walletAddresses;

  @override
  @observable
  SyncStatus syncStatus;

  @override
  @observable
  ObservableMap<CryptoCurrency, SolanaBalance> balance =
      ObservableMap<CryptoCurrency, SolanaBalance>();

  final Completer<SharedPreferences> _sharedPrefs = Completer();

  @override
  Object get keys => throw UnimplementedError("keys");

  late final SolanaPrivateKey _solanaPrivateKey;

  late final SolanaPublicKey _solanaPublicKey;

  SolanaPublicKey get solanaPublicKey => _solanaPublicKey;

  SolanaPrivateKey get solanaPrivateKey => _solanaPrivateKey;

  String get solanaAddress => _solanaPublicKey.toAddress().address;

  @override
  String? get seed => _mnemonic;

  @override
  String get privateKey => _solanaPrivateKey.seedHex();

  @override
  WalletKeysData get walletKeysData => WalletKeysData(
        mnemonic: _mnemonic,
        privateKey: privateKey,
        passphrase: passphrase,
      );

  Future<void> init() async {
    _splTokens = await SPLToken.getAllForWallet(walletInfo.name);

    await _checkForExistingScamTokens();

    // Create the privatekey using either the mnemonic or the privateKey
    _solanaPrivateKey = await getPrivateKey(
      mnemonic: _mnemonic,
      privateKey: _hexPrivateKey,
      passphrase: passphrase,
    );

    // Extract the public key and wallet address
    _solanaPublicKey = _solanaPrivateKey.publicKey();

    walletInfo.address = _solanaPublicKey.toAddress().address;

    await walletAddresses.init();

    if (!await transactionHistory.init()) {
      await clearLastSyncedSignatures(walletInfo.name);
    }

    _removeSavedDustInTxHistory();

    await save();
  }

  String get _scamCheckDoneKey => 'solana_scam_check_v2_done_${walletInfo.name}';

  Future<void> _checkForExistingScamTokens() async {
    final prefs = await _sharedPrefs.future;
    if (prefs.getBool(_scamCheckDoneKey) == true) return;

    final defaultMints = DefaultSPLTokens().initialSPLTokens.map((t) => t.mintAddress).toSet();
    final defaultSymbolsUpper =
        DefaultSPLTokens().initialSPLTokens.map((t) => t.symbol.toUpperCase()).toSet();

    for (final token in _splTokens) {
      final suspicious = isTokenPropertiesSuspicious(
        token,
        cachedDefaultMints: defaultMints,
        cachedDefaultSymbolsUpper: defaultSymbolsUpper,
      );
      if (suspicious && !token.isPotentialScam) {
        token.isPotentialScam = true;
        await token.save();
      }
    }

    await prefs.setBool(_scamCheckDoneKey, true);
  }

  Future<SolanaPrivateKey> getPrivateKey({
    String? mnemonic,
    String? privateKey,
    String? passphrase,
  }) async {
    assert(mnemonic != null || privateKey != null);

    if (mnemonic != null) {
      final seed = bip39MnemonicToSeed(mnemonic, passphrase: passphrase ?? '');

      // Derive a Solana private key from the seed
      final bip44 = Bip44.fromSeed(seed, Bip44Coins.solana);

      final childKey = bip44.deriveDefaultPath.change(Bip44Changes.chainExt);

      return SolanaPrivateKey.fromSeed(childKey.privateKey.raw);
    }

    try {
      final keypairBytes = Base58Decoder.decode(privateKey!);
      return SolanaPrivateKey.fromBytes(keypairBytes);
    } catch (_) {
      final privateKeyBytes = HEX.decode(privateKey!);
      return SolanaPrivateKey.fromSeed(privateKeyBytes);
    }
  }

  @override
  Future<int> calculateEstimatedFee(TransactionPriority priority, int? amount,
          {CoinSelection selection = const AllCoinSelection()}) async =>
      0;

  @override
  Future<void> changePassword(String password) => throw UnimplementedError("changePassword");

  @override
  Future<void> close({bool shouldCleanup = false}) async {
    _client.stop();
    stopUpdateTimer();
  }

  @action
  @override
  Future<void> connectToNode({required Node node}) async {
    try {
      syncStatus = ConnectingSyncStatus();

      final isConnected = _client.connect(node);

      if (!isConnected) {
        throw ConnectionException("Solana Node connection failed");
      }

      startUpdateTimer();

      syncStatus = ConnectedSyncStatus();
    } catch (e) {
      syncStatus = FailedSyncStatus();
    }
  }

  Future<void> _getEstimatedFees() async {
    try {
      estimatedFee = await _client.getEstimatedFee(_solanaPublicKey, Commitment.confirmed);
    } catch (e) {
      estimatedFee = Money.zero(currency);
    }
  }

  @override
  Future<PendingTransaction> createTransaction(Object credentials) async {
    final solCredentials = credentials as SolanaTransactionCredentials;

    final outputs = solCredentials.outputs;

    final hasMultiDestination = outputs.length > 1;

    await updateTokenBalance();

    final transactionCurrency = resolveTransactionCurrency(credentials.currency, balance.keys);

    final walletBalanceForCurrency = balance[transactionCurrency]!.available;

    final solBalance = balance[CryptoCurrency.sol]!.available;

    var totalAmount = Money.zero(transactionCurrency);
    var isSendAll = false;

    if (hasMultiDestination) {
      // Solana doesn't have multi destination right now
      throw SolanaTransactionCreationException(transactionCurrency);
    } else {
      final output = outputs.first;

      isSendAll = output.sendAll;

      if (isSendAll) {
        totalAmount = walletBalanceForCurrency;
      } else {
        totalAmount = output.cryptoAmount.copyWith(currency: transactionCurrency);
      }

      if (walletBalanceForCurrency < totalAmount) {
        throw SolanaTransactionWrongBalanceException(transactionCurrency);
      }
    }

    String? tokenMint;
    if (transactionCurrency is SPLToken) {
      tokenMint = transactionCurrency.mintAddress;
    }

    return _client.signSolanaTransaction(
      tokenMint: tokenMint,
      inputAmount: totalAmount,
      ownerPrivateKey: _solanaPrivateKey,
      destinationAddress: solCredentials.outputs.first.isParsedAddress
          ? solCredentials.outputs.first.extractedAddress!
          : solCredentials.outputs.first.address,
      isSendAll: isSendAll,
      solBalance: solBalance,
    );
  }

  static CryptoCurrency resolveTransactionCurrency(
    CryptoCurrency requestedCurrency,
    Iterable<CryptoCurrency> availableCurrencies,
  ) {
    final matches = requestedCurrency is SPLToken
        ? availableCurrencies
            .where((currency) =>
                currency is SPLToken && currency.mintAddress == requestedCurrency.mintAddress)
            .toList(growable: false)
        : availableCurrencies
            .where((currency) =>
                currency.title == requestedCurrency.title && currency.tag == requestedCurrency.tag)
            .toList(growable: false);

    if (matches.isEmpty) {
      throw BadCurrencyException(
        "Currency ${requestedCurrency.title} ${requestedCurrency
            .tag} is not accessible in the wallet, try to enable it first.", requestedCurrency,
      );
    }

    if (matches.length > 1) {
      throw SolanaAmbiguousTokenSymbolException(requestedCurrency.title);
    }

    return matches.first;
  }

  Future<Set<String>> heldTokenMints() => _client.fetchHeldTokenMints(walletAddresses.address);

  Future<PendingTransaction> sendNFT({
    required String mintAddress,
    required String destinationAddress,
    String? name,
  }) async {
    if (!await _client.isSupplyOfOne(mintAddress, throwOnError: true)) {
      throw SolanaNotAnNFTException();
    }

    final nftCurrency = SPLToken(
      name: name ?? "NFT",
      symbol: "NFT",
      mintAddress: mintAddress,
      decimal: 0,
      mint: mintAddress,
    );

    final solBalance = await _client.getBalance(walletAddresses.address, throwOnError: true);

    return _client.signSolanaTransaction(
      tokenMint: mintAddress,
      inputAmount: Money(BigInt.one, nftCurrency),
      ownerPrivateKey: _solanaPrivateKey,
      destinationAddress: destinationAddress,
      isSendAll: false,
      solBalance: solBalance,
      closeSenderAccountWhenEmptied: true,
    );
  }

  @override
  Future<Map<String, SolanaTransactionInfo>> fetchTransactions() async => {};

  @override
  Future<void> updateTransactionsHistory({List<String>? specificTokenMints}) async {
    if (historyFetchSchedule.isFetching) {
      return;
    }

    historyFetchSchedule.onFetchStarted(balance);

    try {
      _seedTokenInfoCache();
      await _reparseUnresolvedTokenTransactionsOnce();

      await Future.wait([
        _updateNativeSOLTransactions(),
        updateSPLTokenTransactions(specificMints: specificTokenMints),
      ]);
    } finally {
      historyFetchSchedule.onFetchFinished(isComplete: !_client.hasUnfinishedHistory);
    }

    unawaited(
      _tokenRowsRefetch ??=
          _refetchTokenRowsWithoutMint().whenComplete(() => _tokenRowsRefetch = null),
    );
  }

  static const _nativeSource = 'native';

  String _lastSyncedSignatureKey(String source) =>
      'solana_last_synced_signature_${walletInfo.name}_$source';

  Future<String?> _lastSyncedSignature(String source) async {
    final prefs = await _sharedPrefs.future;

    return prefs.getString(_lastSyncedSignatureKey(source));
  }

  Future<void> _saveLastSyncedSignature(String source, String? signature) async {
    if (signature == null) return;

    final prefs = await _sharedPrefs.future;

    await prefs.setString(_lastSyncedSignatureKey(source), signature);
  }

  Future<void> _clearLastSyncedSignature(String source) async {
    _client.clearFetchedSignatures();

    final prefs = await _sharedPrefs.future;

    await prefs.remove(_lastSyncedSignatureKey(source));
  }

  static Future<void> clearLastSyncedSignatures(String walletName) async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs
        .getKeys()
        .where((key) => key.startsWith("solana_last_synced_signature_${walletName}_"));

    for (final key in keys) {
      await prefs.remove(key);
    }
  }

  void _seedTokenInfoCache() {
    for (final token in _splTokens) {
      _client.tokenInfoCache[token.mintAddress] = token;
    }
  }

  Future<void> _reparseUnresolvedTokenTransactionsOnce() async {
    final prefs = await _sharedPrefs.future;
    final key = "solana_unresolved_token_reparse_done_${walletInfo.name}";

    if (prefs.getBool(key) ?? false) {
      return;
    }

    final hasUnresolvedTransactions = transactionHistory.transactions.values.any(
      (transaction) =>
          transaction.amount.currency.symbol == SolanaWalletClient.unresolvedTokenTitle,
    );

    if (hasUnresolvedTransactions) {
      await _clearLastSyncedSignature(_nativeSource);
    }

    await prefs.setBool(key, true);
  }

  /// Polls for a specific transaction by signature with exponential backoff
  /// I'm using this in case we make the call to fetch the transaction and it has not finished its confirmations on the solana network and been indexed by the node networks we use.
  Future<void> pollForTransaction({
    required String signature,
    Duration initialDelay = const Duration(seconds: 1),
    int maxRetries = 5,
  }) async {
    final walletAddress = _solanaPublicKey.toAddress().address;
    _seedTokenInfoCache();

    for (int i = 0; i < maxRetries; i++) {
      await Future.delayed(initialDelay * (i + 1));

      try {
        final result = await _client.fetchTransactionBySignature(
          signature: signature,
          walletAddress: walletAddress,
        );

        if (result != null && result.transactions.isNotEmpty) {
          await addTransactionsToTransactionHistory(result.transactions);

          // Update only the tokens involved in this transaction
          if (result.tokenMints.isNotEmpty) {
            await Future.wait([
              updateSPLTokenTransactions(specificMints: result.tokenMints),
              updateTokenBalance(tokenMints: result.tokenMints),
            ]);
          } else {
            // If no token mints, still update SOL balance
            await updateTokenBalance(tokenMints: []);
          }

          return;
        }
      } catch (e) {
        printV('Error polling for transaction (attempt ${i + 1}/$maxRetries): $e');
      }
    }

    // Fallback to full refresh if not found after max retries
    printV('Transaction not found after $maxRetries attempts, falling back to full refresh');
    await updateTransactionsHistory();
  }

  void updateTransactions(List<SolanaTransactionModel> updatedTx) => _addTransactions(updatedTx);

  /// Fetches the native SOL transactions linked to the wallet Public Key
  Future<void> _updateNativeSOLTransactions() async {
    final result = await _client.fetchTransactions(
      _solanaPublicKey.toAddress(),
      untilSignature: await _lastSyncedSignature(_nativeSource),
      onUpdate: updateTransactions,
    );

    await _updateStateWhenSyncForTheSourceEnds(_nativeSource, result);
  }

  Future<void> _updateStateWhenSyncForTheSourceEnds(
    String source,
    TransactionSyncResult result,
  ) async {
    if (result.transactions.isNotEmpty) {
      final isSaved = await transactionHistory.saveAndConfirm();

      if (!isSaved) return;
    }

    await _saveLastSyncedSignature(source, result.newestSignature);
  }

  Future<void> updateSPLTokenTransactions({List<String>? specificMints}) async {
    final allTokens = _splTokens.where((t) => t.enabled).toList(growable: false);

    // Filter to specific mints if provided
    final tokens = specificMints != null
        ? allTokens.where((t) => specificMints.contains(t.mintAddress)).toList(growable: false)
        : allTokens;

    if (tokens.isEmpty) return;

    const int batchSize = 5;

    for (var i = 0; i < tokens.length; i += batchSize) {
      final batch = tokens.sublist(
        i,
        i + batchSize > tokens.length ? tokens.length : i + batchSize,
      );

      await Future.wait(
        batch.map((token) async {
          try {
            final result = await _client.getSPLTokenTransfers(
              mintAddress: token.mintAddress,
              splToken: token,
              privateKey: _solanaPrivateKey,
              untilSignature: await _lastSyncedSignature(token.mintAddress),
              onUpdate: updateTransactions,
            );

            if (splTokenByMint(token.mintAddress)?.enabled != true) {
              return;
            }

            await _updateStateWhenSyncForTheSourceEnds(token.mintAddress, result);
          } catch (e) {
            printV('Error fetching spl token (${token.symbol}) transfers ${e.toString()}');
          }
        }),
      );
    }
  }

  static final _swapIdSuffixPattern = RegExp(r"_(outgoing|incoming)$");

  void _addTransactions(List<SolanaTransactionModel> transactions) {
    final Map<String, SolanaTransactionInfo> result = {};

    for (var transactionModel in transactions) {
      if (_isSpam(transactionModel)) {
        continue;
      }

      result[transactionModel.id] = SolanaTransactionInfo(
        id: transactionModel.id,
        to: transactionModel.to,
        from: transactionModel.from,
        date: transactionModel.blockTime,
        direction: transactionModel.isOutgoingTx
            ? TransactionDirection.outgoing
            : TransactionDirection.incoming,
        amount: transactionModel.amount,
        isPending: false,
        fee: transactionModel.fee,
        tokenMintAddress: transactionModel.tokenMintAddress,
      );

      final baseSignature = transactionModel.id.replaceFirst(_swapIdSuffixPattern, "");
      if (baseSignature != transactionModel.id) {
        transactionHistory.transactions.remove(baseSignature);
      }
    }

    transactionHistory.addMany(result);
  }

  bool _isSpam(SolanaTransactionModel transaction) {
    if (transaction.isSignedByWallet) {
      return false;
    }

    final mint = transaction.tokenMintAddress;

    if (mint == null) {
      return !transaction.isOutgoingTx && isNativeDust(transaction.amount);
    }

    final token = splTokenByMint(mint);

    if (token == null || !token.enabled) {
      return true;
    }

    return !transaction.isOutgoingTx && isStablecoinDust(token.title, transaction.amount);
  }

  void _removeSavedDustInTxHistory() {
    transactionHistory.transactions.removeWhere((id, transaction) {
      if (transaction.direction != TransactionDirection.incoming ||
          transaction.tokenMintAddress != null ||
          _swapIdSuffixPattern.hasMatch(id)) {
        return false;
      }

      final amount = transaction.amount;

      if (amount.currency.symbol == CryptoCurrency.sol.symbol) {
        return isNativeDust(amount);
      }

      return isStablecoinDust(amount.currency.symbol, amount);
    });
  }

  static const _maxRefetchesPerUpdate = 100;

  static const _refetchesPerBatch = 10;

  bool _isTokenRowWithoutMint(SolanaTransactionInfo transaction) =>
      transaction.tokenMintAddress == null &&
      transaction.amount.currency.symbol != CryptoCurrency.sol.symbol;

  Future<void> _refetchTokenRowsWithoutMint() async {
    try {
      final signatures = transactionHistory.transactions.values
          .where(_isTokenRowWithoutMint)
          .map((transaction) => transaction.txHash)
          .where((signature) => !_refetchedSignatures.contains(signature))
          .toSet()
          .take(_maxRefetchesPerUpdate)
          .toList();

      _refetchedSignatures.addAll(signatures);

      final walletAddress = _solanaPublicKey.toAddress().address;
      bool hasChanges = false;

      for (int i = 0; i < signatures.length; i += _refetchesPerBatch) {
        if (_client.isStopped) {
          break;
        }

        if (i > 0) {
          await Future.delayed(const Duration(milliseconds: 100));
        }

        final replaced = await Future.wait(
          signatures.skip(i).take(_refetchesPerBatch).map((signature) async {
            final result = await _client.fetchTransactionBySignature(
              signature: signature,
              walletAddress: walletAddress,
            );

            return result != null &&
                await _replaceTokenRowsWithoutMint(signature, result.transactions);
          }),
        );

        if (replaced.contains(true)) {
          hasChanges = true;
        }
      }

      if (hasChanges) {
        await transactionHistory.save();
      }
    } catch (e) {
      printV("Error refetching Solana token rows without a mint: $e");
    }
  }

  Future<bool> _replaceTokenRowsWithoutMint(
    String signature,
    List<SolanaTransactionModel> parsed,
  ) async {
    final rowsWithoutMint = transactionHistory.transactions.values
        .where(
            (transaction) => transaction.txHash == signature && _isTokenRowWithoutMint(transaction))
        .toList();

    if (rowsWithoutMint.isEmpty) {
      return false;
    }

    for (final transaction in parsed) {
      final mint = transaction.tokenMintAddress;
      final token = mint == null ? null : splTokenByMint(mint);

      if (token != null && !token.enabled && !transaction.isSignedByWallet) {
        await _clearLastSyncedSignature(token.mintAddress);
      }
    }

    _addTransactions(parsed);

    for (final row in rowsWithoutMint) {
      if (identical(transactionHistory.transactions[row.id], row)) {
        transactionHistory.transactions.remove(row.id);
      }
    }

    return true;
  }

  Future<void> addTransactionsToTransactionHistory(
    List<SolanaTransactionModel> transactions,
  ) async {
    _addTransactions(transactions);

    await transactionHistory.save();
  }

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

  // we want to handle the case where multiple refresh triggers (our users can swipe down
  // multiple times), so we track the currrent refresh and join it instead of starting
  // another one
  Future<void> _refresh() {
    return _currentRefresh ??= Future.wait([
      updateTokenBalance().then((_) => updateTransactionsHistory()),
      _getEstimatedFees(),
    ]).whenComplete(() => _currentRefresh = null);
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

      await _refresh();

      syncStatus = SyncedSyncStatus();
    } catch (e) {
      syncStatus = FailedSyncStatus();
    }
  }

  String toJSON() => json.encode({
        'mnemonic': _mnemonic,
        'private_key': _hexPrivateKey,
        'balance': balance[currency]!.toJSON(),
        'passphrase': passphrase,
      });

  static Future<SolanaWallet> open({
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

    final balance = SolanaBalance.fromJSON(data?['balance'] as String?, CryptoCurrency.sol) ??
        SolanaBalance.zero(CryptoCurrency.sol);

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

    return SolanaWallet(
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      password: password,
      passphrase: keysData.passphrase,
      mnemonic: keysData.mnemonic,
      privateKey: keysData.privateKey,
      initialBalance: balance,
      encryptionFileUtils: encryptionFileUtils,
    );
  }

  Future<void> updateTokenBalance({List<String>? tokenMints}) async {
    // Fetch SOL and SPL token balances in parallel for better performance
    await Future.wait([
      _fetchSOLBalance().then((solBalance) {
        if (solBalance != null) {
          balance[CryptoCurrency.sol] = solBalance;
        }
      }),
      _updateSplTokenBalancesInternal(tokenMints: tokenMints),
    ]);

    await save();
  }

  Future<SolanaBalance?> _fetchSOLBalance() async {
    try {
      return SolanaBalance(
        await _client.getBalance(solanaAddress, throwOnError: true),
      );
    } catch (e) {
      printV("Error fetching SOL balance: ${e.toString()}");
      return null;
    }
  }

  /// Internal helper to update SPL token balances.
  /// When [tokenMints] is null or empty, updates all enabled tokens.
  Future<void> _updateSplTokenBalancesInternal({
    List<String>? tokenMints,
  }) async {
    // Remove disabled tokens first to keep state clean
    for (var token in _splTokens.where((t) => !t.enabled)) {
      balance.remove(token);
    }

    final enabledTokens = _splTokens.where((t) => t.enabled).toList(growable: false);
    if (enabledTokens.isEmpty) return;

    final tokens = tokenMints == null || tokenMints.isEmpty
        ? enabledTokens
        : enabledTokens.where((t) => tokenMints.contains(t.mintAddress)).toList(growable: false);

    if (tokens.isEmpty) return;

    const int batchSize = 5;

    for (var i = 0; i < tokens.length; i += batchSize) {
      final batch = tokens.sublist(
        i,
        i + batchSize > tokens.length ? tokens.length : i + batchSize,
      );

      final results = await Future.wait(batch.map((token) async {
        try {
          final fetched = await _client.getSplTokenBalance(token, solanaAddress);
          return MapEntry(token, fetched);
        } catch (e) {
          printV('Error fetching spl token (${token.symbol}) balance ${e.toString()}');
          return MapEntry<SPLToken, SolanaBalance?>(token, null);
        }
      }));

      for (final entry in results) {
        final token = entry.key;
        final fetchedBalance = entry.value;
        final currentBalance = balance[token] ?? SolanaBalance.zero(token);
        balance[token] = fetchedBalance ?? currentBalance;
      }
    }
  }

  @override
  Future<void>? updateBalance() async {
    await Future.wait([
      updateTokenBalance(),
      if (estimatedFee?.isZero ?? true) _getEstimatedFees(),
    ]);
  }

  @override
  Future<bool> checkNodeHealth() async {
    try {
      // Check native balance
      await _client.getBalance(solanaAddress, throwOnError: true);

      // Check USDC token balance
      final usdcMintAddress = DefaultSPLTokens().usdc;
      await _client.getSplTokenBalance(usdcMintAddress, solanaAddress, throwOnError: true);

      return true;
    } catch (e) {
      return false;
    }
  }

  List<SPLToken> get splTokenCurrencies => _splTokens.toList();

  SPLToken? splTokenBySymbol(String symbol) {
    for (final token in _splTokens) {
      if (token.symbol == symbol) return token;
    }

    return null;
  }

  SPLToken? splTokenByMint(String mintAddress) {
    for (final token in _splTokens) {
      if (token.mintAddress == mintAddress) return token;
    }

    return null;
  }

  void _upsertCachedToken(SPLToken token) {
    _splTokens.removeWhere((t) => t.mintAddress == token.mintAddress);
    _splTokens.add(token);
  }

  Future<void> addInitialTokens() async {
    final initialSPLTokens = DefaultSPLTokens().initialSPLTokens;

    for (var token in initialSPLTokens) {
      final existingToken = splTokenByMint(token.mintAddress);

      final newToken = SPLToken.copyWith(
        token,
        enabled: existingToken?.enabled ?? token.enabled,
        walletName: walletInfo.name,
      );

      await newToken.save();
      _upsertCachedToken(newToken);
    }
  }

  Future<SolanaMoralisDiscoveryResult> discoverTokensFromMoralis() async {
    try {
      final address = walletAddresses.address;
      if (address.isEmpty) return SolanaMoralisDiscoveryResult.empty;

      final walletTokens = await _client.fetchWalletTokensFromMoralis(address);
      final defaultMints = DefaultSPLTokens().initialSPLTokens.map((t) => t.mintAddress).toSet();

      final customMints = {
        for (final token in walletTokens) token.mint,
        for (final token in _splTokens) token.mintAddress,
      }.difference(defaultMints);

      final ratings = await _client.fetchJupiterRatings(customMints.toList());
      await _recheckSavedTokens(ratings);

      final existingMints = {
        for (final token in _splTokens) token.mintAddress: token,
      };

      final newTokens = <DiscoveredSPLToken>[];

      for (final moralisToken in walletTokens) {
        final mint = moralisToken.mint;

        final existingToken = existingMints[mint];
        if (existingToken != null) {
          if (defaultMints.contains(mint) && !existingToken.enabled) {
            existingToken.enabled = true;
            await existingToken.save();
            await addSPLToken(existingToken);
          }
          continue;
        }

        final tokenInfo = await _client.fetchSPLTokenInfo(mint);
        if (tokenInfo == null) continue;

        final discoveredToken = SPLToken(
          name: tokenInfo.name,
          symbol: tokenInfo.symbol,
          mintAddress: mint,
          decimal: tokenInfo.decimal,
          mint: tokenInfo.mint,
          iconPath: tokenInfo.iconPath,
          tag: 'SOL',
        );

        final rating = ratings[mint];
        discoveredToken.isPotentialScam = _isPotentialScam(discoveredToken, rating);

        newTokens.add(
          DiscoveredSPLToken(
            token: discoveredToken,
            balance: moralisToken.amount,
            isVerified: rating?.isVerified ?? false,
          ),
        );
      }

      return SolanaMoralisDiscoveryResult(newTokens: newTokens);
    } catch (e) {
      printV('Error discovering SPL tokens from Moralis: ${e.toString()}');
      return SolanaMoralisDiscoveryResult.empty;
    }
  }

  Future<void> _recheckSavedTokens(Map<String, JupiterRating> ratings) async {
    for (final token in _splTokens.toList()) {
      final rating = ratings[token.mintAddress];

      if (rating == null) {
        continue;
      }

      final isPotentialScam = _isPotentialScam(token, rating);

      if (isPotentialScam != token.isPotentialScam && (isPotentialScam || rating.isVerified)) {
        token.isPotentialScam = isPotentialScam;
        await token.save();

        final tokenBalance = balance.remove(token);

        if (tokenBalance != null) {
          balance[token] = tokenBalance;
        }
      }
    }
  }

  static const _knownNonSolanaNativeSymbols = {
    'BTC',
    'ETH',
    'BNB',
    'AVAX',
    'MATIC',
    'POL',
    'ICP',
    'TRX',
    'ATOM',
    'DOT',
    'ADA',
    'XRP',
    'XLM',
    'XMR',
    'ALGO',
    'NEAR',
    'TON',
    'HBAR',
    'APT',
    'SUI',
    'KAS',
  };

  Future<bool> isPotentialScam(SPLToken token) async {
    final ratings = await _client.fetchJupiterRatings([token.mintAddress]);

    return _isPotentialScam(token, ratings[token.mintAddress]);
  }

  bool _isPotentialScam(SPLToken token, JupiterRating? rating) {
    final isVerified = rating?.isVerified ?? false;

    if (isTokenPropertiesSuspicious(token, isVerified: isVerified)) {
      return true;
    }

    return !isVerified && (rating?.isSuspicious ?? false);
  }

  bool isTokenPropertiesSuspicious(
    SPLToken token, {
    bool isVerified = false,
    Set<String>? cachedDefaultMints,
    Set<String>? cachedDefaultSymbolsUpper,
  }) {
    final defaultMints =
        cachedDefaultMints ?? DefaultSPLTokens().initialSPLTokens.map((t) => t.mintAddress).toSet();
    final defaultSymbolsUpper = cachedDefaultSymbolsUpper ??
        DefaultSPLTokens().initialSPLTokens.map((t) => t.symbol.toUpperCase()).toSet();

    if (defaultMints.contains(token.mintAddress)) {
      return false;
    }

    final normalizedSymbol = normalizeHomoglyphs(token.symbol.trim().toUpperCase());

    if (normalizedSymbol == "SOL" || defaultSymbolsUpper.contains(normalizedSymbol)) {
      return true;
    }

    if (isVerified) {
      return false;
    }

    return _knownNonSolanaNativeSymbols.contains(normalizedSymbol) ||
        hasSuspiciousTokenText(token.name) ||
        hasSuspiciousTokenText(token.symbol);
  }

  Future<void> addSPLToken(SPLToken token) async {
    token.walletName = walletInfo.name;
    await token.save();
    _upsertCachedToken(token);

    if (token.enabled) {
      final tokenBalance = await _client.getSplTokenBalance(token, solanaAddress) ??
          balance[token] ??
          SolanaBalance.zero(token);

      balance.remove(token);
      balance[token] = tokenBalance;
    } else {
      balance.remove(token);
    }
  }

  Future<void> deleteSPLToken(SPLToken token) async {
    final sources = <String>{token.mintAddress};

    if (token.symbol == CryptoCurrency.sol.symbol) {
      sources.add(_nativeSource);
    }

    sources.addAll(_splTokens.where((t) => t.symbol == token.symbol).map((t) => t.mintAddress));

    await SPLToken.deleteForWallet(walletInfo.name, token.mintAddress);
    _splTokens.removeWhere((t) => t.mintAddress == token.mintAddress);

    balance.remove(token);
    await _removeTokenTransactionsInHistory(token);

    for (final source in sources) {
      await _clearLastSyncedSignature(source);
    }

    unawaited(updateTransactionsHistory());

    await updateTokenBalance();
  }

  Future<void> _removeTokenTransactionsInHistory(SPLToken token) async {
    transactionHistory.transactions
        .removeWhere((key, value) => value.amount.currency.symbol == token.symbol);
    await transactionHistory.save();
  }

  Future<List<List<int>?>?> getAccountsData(List<String> addresses) =>
      _client.getAccountsData(addresses);

  Future<SPLToken?> getSPLToken(String mintAddress) async {
    try {
      return await _client.fetchSPLTokenInfo(mintAddress);
    } catch (e, s) {
      printV('Error fetching token: ${e.toString()}, ${s.toString()}');
      return null;
    }
  }

  Future<bool?> isTokenVerifiedOnJupiter(String mintAddress) =>
      _client.isTokenVerifiedOnJupiter(mintAddress);

  @override
  Future<String> signMessage(String message, {String? address}) async {
    // Convert the message to bytes
    final messageBytes = utf8.encode(message);

    // Sign the message bytes with the wallet's private key
    final signature = (_solanaPrivateKey.sign(messageBytes));

    return Base58Encoder.encode(signature);
  }

  @override
  Future<bool> verifyMessage(String message, String signature, {String? address}) async {
    if (address == null || address.isEmpty) {
      return false;
    }

    try {
      final signatureBytes = Base58Decoder.decode(signature);

      final publicKey = SolanaPublicKey.fromBytes(SolAddrDecoder().decodeAddr(address));

      return publicKey.verify(
        message: utf8.encode(message),
        signature: signatureBytes,
      );
    } catch (e) {
      printV("Error verifying solana message: ${e.toString()}");
      return false;
    }
  }

  SolanaRPC? get solanaProvider => _client.getSolanaProvider;

  @override
  String get password => _password;

  @override
  final String? passphrase;
}

class DiscoveredSPLToken {
  final SPLToken token;
  final double balance;
  final bool isVerified;

  const DiscoveredSPLToken({
    required this.token,
    required this.balance,
    required this.isVerified,
  });
}

class SolanaMoralisDiscoveryResult {
  final List<DiscoveredSPLToken> newTokens;

  const SolanaMoralisDiscoveryResult({required this.newTokens});

  static const SolanaMoralisDiscoveryResult empty = SolanaMoralisDiscoveryResult(newTokens: []);
}
