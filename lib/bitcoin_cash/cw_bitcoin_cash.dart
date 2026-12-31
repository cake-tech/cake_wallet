part of 'bitcoin_cash.dart';

class CWBitcoinCash extends BitcoinCash {
  @override
  String getCashAddrFormat(String address) => AddressUtils.getCashAddrFormat(address);

  @override
  WalletService createBitcoinCashWalletService(bool isDirect) {
    return BitcoinCashWalletService(isDirect);
  }

  @override
  WalletCredentials createBitcoinCashNewWalletCredentials({
    required String name,
    WalletInfo? walletInfo,
    String? password,
    String? passphrase,
    String? mnemonic,
  }) =>
      BitcoinCashNewWalletCredentials(
        name: name,
        walletInfo: walletInfo,
        password: password,
        passphrase: passphrase,
        mnemonic: mnemonic,
      );

  @override
  WalletCredentials createBitcoinCashRestoreWalletFromSeedCredentials(
          {required String name,
          required String mnemonic,
          required String password,
          String? passphrase}) =>
      BitcoinCashRestoreWalletFromSeedCredentials(
          name: name, mnemonic: mnemonic, password: password, passphrase: passphrase);

  @override
  WalletCredentials createBitcoinCashWalletFromKeys({
    required String name,
    required String password,
    required String xpub,
    HardwareWalletType? hardwareWalletType,
  }) =>
      BitcoinCashWalletFromKeysCredentials(
          name: name, password: password, xpub: xpub, hardwareWalletType: hardwareWalletType);

  @override
  TransactionPriority deserializeBitcoinCashTransactionPriority(int raw) =>
      BitcoinCashTransactionPriority.deserialize(raw: raw);

  @override
  TransactionPriority getDefaultTransactionPriority() => BitcoinCashTransactionPriority.medium;

  @override
  List<TransactionPriority> getTransactionPriorities() => BitcoinCashTransactionPriority.all;

  @override
  TransactionPriority getBitcoinCashTransactionPrioritySlow() =>
      BitcoinCashTransactionPriority.slow;

  @override
  HardwareWalletService getLedgerHardwareWalletService(ledger.LedgerConnection connection) =>
      BitcoinCashLedgerService(connection);

  @override
  bool hasTokenSupport(WalletBase wallet) => (wallet as BitcoinCashWallet).hasTokenSupport;

  @override
  List<BitcoinCashToken> getTokenCurrencies(WalletBase wallet) =>
      (wallet as BitcoinCashWallet).cashTokens;

  @override
  Future<void> addToken(WalletBase wallet, CryptoCurrency token, String category) =>
      (wallet as BitcoinCashWallet).addToken(
        token is BitcoinCashToken
            ? token
            : BitcoinCashToken(
                name: token.name,
                symbol: token.title,
                category: category,
                decimal: token.decimals,
                iconPath: token.iconPath,
                isPotentialScam: token.isPotentialScam,
              ),
      );

  @override
  Future<void> deleteToken(WalletBase wallet, CryptoCurrency token) =>
      (wallet as BitcoinCashWallet).deleteToken(token as BitcoinCashToken);

  @override
  BitcoinCashToken? getToken(WalletBase wallet, String category) =>
      [...getTokenCurrencies(wallet), ...getDefaultTokens()]
          .firstWhereOrNull((token) => token.category == category.toLowerCase());

  @override
  String getTokenAddress(CryptoCurrency asset) => (asset as BitcoinCashToken).category;

  @override
  String getTokenReceiveAddress(String address) => AddressUtils.toTokenAddress(address);

  @override
  List<BitcoinCashToken> getDefaultTokens() => DefaultBitcoinCashTokens().initialTokens;

  @override
  List<String> getDefaultTokenContractAddresses() =>
      getDefaultTokens().map((token) => token.category).toList();

  @override
  List<String> getDefaultTokenSymbols() =>
      getDefaultTokens().map((token) => token.symbol.toUpperCase()).toList();

  @override
  bool isTokenAlreadyAdded(WalletBase wallet, String category) =>
      getTokenCurrencies(wallet).any((token) => token.category == category.toLowerCase());

  @override
  Money getTokenEstimatedFee(WalletBase wallet, TransactionPriority priority) =>
      (wallet as BitcoinCashWallet).estimateTokenFee(priority);
}
