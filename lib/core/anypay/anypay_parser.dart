import "package:cake_wallet/core/anypay/anypay_models.dart";
import "package:cake_wallet/core/universal_address_detector.dart";
import "package:cake_wallet/utils/payment_request.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/payment_uris.dart";

class AnyPayParser {
  static AnyPayRequest fromRaw(String input) {
    final rawInput = _paymentInput(input);
    final paymentRequest = PaymentRequest.fromString(rawInput);

    return AnyPayRequest(
      rawInput: rawInput,
      paymentRequest: paymentRequest,
      detection: UniversalAddressDetector.detectAddress(rawInput),
      chainBinding: _bindingFor(paymentRequest),
    );
  }

  static const _walletKeyParams = {"seed", "hexSeed", "private_key", "spend_key", "view_key"};

  static String _paymentInput(String input) {
    final uri = Uri.tryParse(input);
    if (uri == null) {
      return input;
    }

    final canonical = PaymentRequest.canonicalScheme(uri.scheme);
    if (canonical == uri.scheme) {
      return input;
    }

    return _carriesWalletKeys(uri) ? "" : canonical + input.substring(uri.scheme.length);
  }

  static bool _carriesWalletKeys(Uri uri) {
    try {
      return uri.queryParameters.keys.any(_walletKeyParams.contains);
    } on FormatException {
      return false;
    }
  }

  static AnyPayRequest fromPaymentRequest(PaymentRequest request) {
    final raw = _reconstructRawInput(request);

    return AnyPayRequest(
      rawInput: raw,
      paymentRequest: request,
      detection: UniversalAddressDetector.detectAddress(raw),
      chainBinding: _bindingFor(request),
    );
  }

  static String _reconstructRawInput(PaymentRequest request) {
    final scheme = request.scheme.toLowerCase();

    if (scheme.isEmpty || scheme == "lightning") {
      return request.address;
    }

    if (scheme == "ethereum") {
      return ERC681URI(
        address: request.address,
        amount: request.amount,
        contractAddress: request.contractAddress,
        chainId: request.chainId ?? 1,
        rawTokenAmount: request.rawTokenAmount,
      ).toString();
    }

    final amount = request.amount.isNotEmpty ? "?amount=${request.amount}" : "";
    return "${request.scheme}:${request.address}$amount";
  }

  static ChainBinding _bindingFor(PaymentRequest request) {
    final scheme = request.scheme.toLowerCase();

    if (scheme == "ethereum") {
      final chainId = request.chainId;
      return chainId != null ? ExplicitEvmChain(chainId) : const ChainlessEvm();
    }

    if (scheme.isNotEmpty) {
      try {
        final chainId = getChainIdByCryptoCurrency(CryptoCurrency.fromString(scheme));
        if (chainId != null) {
          return ExplicitEvmChain(chainId);
        }
      } catch (_) {}
    }

    return const NoEvmBinding();
  }
}
