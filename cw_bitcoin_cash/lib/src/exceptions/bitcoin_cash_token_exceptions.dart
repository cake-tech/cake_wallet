import "package:cw_core/exceptions/cake_exception.dart";

class BitcoinCashTokenAddressException extends TransactionGenerationException {
  const BitcoinCashTokenAddressException()
      : super("The recipient has to be a token address, which starts with z or r. "
            "Tokens that are sent to another address can be lost.");
}

class BitcoinCashTokenFeeException extends TransactionGenerationException {
  const BitcoinCashTokenFeeException()
      : super("You don't have enough BCH to cover the network fee of this token transaction.");
}

class BitcoinCashTokenHardwareWalletException extends TransactionGenerationException {
  const BitcoinCashTokenHardwareWalletException()
      : super("Hardware wallets can't send Bitcoin Cash tokens yet.");
}
