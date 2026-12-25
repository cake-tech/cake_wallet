import "package:cake_wallet/nano/nano.dart";
import "package:cw_core/amount/amount_sanitizer.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/format_fixed.dart";
import "package:cw_core/lnurl.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/utils/print_verbose.dart";

class PaymentRequest {
  PaymentRequest(
    this.address,
    this.amount,
    this.note,
    this.scheme,
    this.pjUri, {
    this.callbackUrl,
    this.callbackMessage,
    this.contractAddress,
    this.chainId,
    this.rawTokenAmount,
    this.amountRejected = false,
  });

  factory PaymentRequest.fromString(String input) {
    try {
      return PaymentRequest.fromBolt11(input);
    } catch (_) {
      try {
        return PaymentRequest.fromUri(Uri.parse(input));
      } catch (_) {
        return PaymentRequest(input, "", "", "", null);
      }
    }
  }

  factory PaymentRequest.fromBolt11(String invoice) {
    final amount = getBolt11Amount(invoice) ?? Money.zero(CryptoCurrency.btcln);
    return PaymentRequest(invoice, amount.toString(), "", "lightning", null);
  }

  factory PaymentRequest.fromUri(Uri? uri) {
    var address = "";
    var amount = "";
    var note = "";
    var scheme = "";
    String? walletType;
    String? callbackUrl;
    String? callbackMessage;
    String? pjUri;
    String? contractAddress;
    int? chainId;
    String? rawTokenAmount;
    var amountRejected = false;

    if (uri != null) {
      if (uri.queryParameters["pj"] != null) {
        pjUri = uri.toString();
      }

      address = uri.queryParameters["address"] ?? uri.path;
      try {
        final lnAmount = getBolt11Amount(uri.path) ?? Money.zero(CryptoCurrency.btcln);

        if (lnAmount != 0) {
          amount = lnAmount.toString();
        }
      } catch (_) {}
      if (amount.isEmpty) {
        amount = uri.queryParameters["tx_amount"] ?? uri.queryParameters["amount"] ?? "";
      }
      note = uri.queryParameters["tx_description"] ?? uri.queryParameters["message"] ?? "";
      scheme = uri.scheme;
      callbackUrl = uri.queryParameters["callback"];
      callbackMessage = uri.queryParameters["callbackMessage"];
      walletType = uri.queryParameters["type"];

      if (scheme == "ethereum") {
        final paymentUri = ERC681URI.fromUri(uri);
        final hasExplicitChainId = uri.path.contains("@");

        address = paymentUri.address;
        amount = paymentUri.amount;
        contractAddress = paymentUri.contractAddress;
        chainId = hasExplicitChainId ? paymentUri.chainId : null;
        rawTokenAmount = paymentUri.rawTokenAmount;
        // The URI carried an amount (value/uint256) that ERC-681 parsing
        // rejected as unusable, e.g. a sub-wei value. That is not the same
        // as a URI with no amount: applying it must not leave a previously
        // typed amount paired with this new address. A raw token amount
        // only counts as usable if resolveTokenAmount can parse it:
        // normalization can pass through a uint256 that is not a number
        // at all, which resolves to no amount just like a rejected one.
        final carriedAmount = [uri.queryParameters["value"], uri.queryParameters["uint256"]]
            .any((param) => param != null && param.trim().isNotEmpty);
        amountRejected =
            carriedAmount && amount.isEmpty && BigInt.tryParse(rawTokenAmount ?? "") == null;
      } else if (scheme == "tron") {
        final token = uri.queryParameters["token"];
        if (token != null && token.isNotEmpty) {
          contractAddress = token;
        }
      } else if (scheme == "solana") {
        final splToken = uri.queryParameters["spl-token"];
        if (splToken != null && splToken.isNotEmpty) {
          contractAddress = splToken;
        }
      }
    }

    amount = _expandScientific(amount);

    if (_isUnusableAmount(amount)) {
      // The URI carried an amount that must never be applied: scientific
      // notation _expandScientific refused (out of range or negative), a
      // negative amount, or a non-finite one. Leaving it verbatim is not
      // safe: applying it runs through withMaxDecimals, which truncates
      // the fraction to the currency decimals and can cut off the
      // exponent, turning e.g. a Nano "1.000...001e101" (fraction longer
      // than Nano's 30 decimals) into the apparently valid "1.000...000"
      // next to the scanned address. Reject it like a sub-wei ERC-681
      // value instead: no amount, and amountRejected so any previously
      // typed amount is cleared rather than paired with this address.
      // The raw token amount goes too, so resolveTokenAmount cannot
      // resurrect a usable amount from the same rejected URI.
      amount = "";
      amountRejected = true;
      rawTokenAmount = null;
    }

    if (scheme == "nano-gpt") {
      scheme = walletType ?? "nano";
    }

    if (nano != null) {
      if (amount.isNotEmpty) {
        if (!_isAlreadyUsableAmount(amount)) {
          if (address.contains("nano")) {
            amount = nanoUtil!.getRawAsUsableString(amount, nanoUtil!.rawPerNano);
          } else if (address.contains("ban")) {
            amount = nanoUtil!.getRawAsUsableString(amount, nanoUtil!.rawPerBanano);
          }
        }
      }
    }

    return PaymentRequest(
      address,
      amount,
      note,
      scheme,
      pjUri,
      callbackUrl: callbackUrl,
      callbackMessage: callbackMessage,
      contractAddress: contractAddress,
      chainId: chainId,
      rawTokenAmount: rawTokenAmount,
      amountRejected: amountRejected,
    );
  }

  PaymentRequest copyWith({
    String? address,
    String? amount,
    String? note,
    String? scheme,
    String? pjUri,
    String? callbackUrl,
    String? callbackMessage,
    String? contractAddress,
    int? chainId,
    String? rawTokenAmount,
    bool? amountRejected,
  }) =>
      PaymentRequest(
        address ?? this.address,
        amount ?? this.amount,
        note ?? this.note,
        scheme ?? this.scheme,
        pjUri ?? this.pjUri,
        callbackUrl: callbackUrl ?? this.callbackUrl,
        callbackMessage: callbackMessage ?? this.callbackMessage,
        contractAddress: contractAddress ?? this.contractAddress,
        chainId: chainId ?? this.chainId,
        rawTokenAmount: rawTokenAmount ?? this.rawTokenAmount,
        // Supplying a replacement amount supersedes the rejection.
        amountRejected:
            amountRejected ?? (amount != null && amount.isNotEmpty ? false : this.amountRejected),
      );

  final String address;
  final String amount;
  final String note;
  final String scheme;
  final String? pjUri;
  final String? callbackUrl;
  final String? callbackMessage;
  final String? contractAddress;
  final int? chainId;
  final String? rawTokenAmount;

  /// The source URI carried an amount that parsing rejected as unusable
  /// (see [PaymentRequest.fromUri]: a sub-wei ERC-681 value, an
  /// out-of-range or negative scientific amount, a negative or
  /// non-finite amount), leaving [amount] empty. Distinct from a
  /// request that simply has no amount, where a typed amount may be
  /// kept: a rejected amount must clear any previously typed amount
  /// instead of pairing it with the new address.
  final bool amountRejected;

  String? resolveTokenAmount(CryptoCurrency token) {
    if (amount.isNotEmpty) {
      return amount;
    }

    if (rawTokenAmount == null || rawTokenAmount!.isEmpty) {
      return null;
    }

    final raw = BigInt.tryParse(rawTokenAmount!);
    if (raw == null) {
      return null;
    }

    // 1e9 whole tokens is beyond any real payment, so a larger result means the QR
    // came from an old app version that encoded with 18 decimals regardless of token.
    if (token.decimals != 18 && raw > BigInt.from(10).pow(token.decimals + 9)) {
      printV("resolveTokenAmount: reading $rawTokenAmount with legacy 18 decimals");
      return formatFixed(raw, 18);
    }

    return formatFixed(raw, token.decimals);
  }

  /// Whether an amount that survived [_expandScientific] must be
  /// rejected outright instead of being applied to the send form.
  ///
  /// Scientific notation still present at this point is exactly what
  /// expansion refused (exponent magnitude over 100, over-long input,
  /// negative, or no digits), and no legitimate amount contains an
  /// "e": plain decimals, raw Nano/Banano integers and ERC-681 amounts
  /// are digits with an optional decimal separator. Negative and
  /// non-finite amounts ("Infinity"/"NaN", or a plain integer large
  /// enough to overflow double) are likewise never usable. Rejecting here,
  /// rather than leaving the text for the amount validator, matters
  /// because applying an amount truncates its fraction with
  /// withMaxDecimals, which can drop an exponent and leave a
  /// valid-looking decimal behind.
  static bool _isUnusableAmount(String amount) {
    final trimmed = amount.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (trimmed.startsWith("-") || trimmed.contains(RegExp(r"[eE]"))) {
      return true;
    }
    final parsed = double.tryParse(trimmed.sanitized());
    return parsed != null && !parsed.isFinite;
  }

  /// Expands a scientific-notation amount (e.g. "2.218E-5") into an exact
  /// decimal string ("0.00002218") by shifting digits, never via double.
  ///
  /// Some wallets emit scientific notation in QR codes even though URI
  /// schemes such as BIP21 define the amount as a plain decimal, so this is
  /// input leniency only. A comma decimal separator is accepted, matching
  /// the amount sanitizer. Anything out of range (exponent magnitude over
  /// 100, input over 120 characters) or negative is returned verbatim
  /// for [_isUnusableAmount] to reject instead of silently changing it.
  /// A zero mantissa is exactly "0" whatever the exponent says.
  ///
  /// This runs after the ERC-681 branch, whose `value` is denominated in
  /// wei: a sub-wei value such as "1.5e-1" is rejected there as an empty
  /// amount, so it can never reach this method and be misread as 0.15 ETH.
  static String _expandScientific(String amount) {
    if (amount.length > 120) {
      return amount;
    }
    final match = RegExp(r"^([+-]?)(\d*)(?:[.,](\d*))?[eE]([+-]?\d+)$").firstMatch(amount.trim());
    if (match == null || match.group(1) == "-") {
      return amount;
    }
    final intPart = match.group(2)!;
    final fracPart = match.group(3) ?? "";
    final digits = intPart + fracPart;
    if (digits.isEmpty) {
      return amount;
    }
    if (digits.replaceAll("0", "").isEmpty) {
      return "0";
    }
    final exp = int.tryParse(match.group(4)!);
    if (exp == null || exp.abs() > 100) {
      return amount;
    }
    final point = intPart.length + exp;
    final String expanded;
    if (point <= 0) {
      expanded = "0.${"0" * (-point)}$digits";
    } else if (point >= digits.length) {
      expanded = "$digits${"0" * (point - digits.length)}";
    } else {
      expanded = "${digits.substring(0, point)}.${digits.substring(point)}";
    }
    return expanded.contains(".") ? expanded.replaceFirst(RegExp(r"\.?0+$"), "") : expanded;
  }

  /// Checks if the amount string is already in a usable format (e.g., "123.45") and doesn't need to be converted from raw format.
  ///
  /// This was causing an error for us when we scan Nano QRs with amounts in them, the amounts are already in usable format so when the parsing was done, it returns 0 wrongly.
  static bool _isAlreadyUsableAmount(String amount) {
    if (amount.isEmpty) {
      return false;
    }

    final parsed = double.tryParse(amount.sanitized());
    if (parsed == null) {
      return false;
    }
    if (!parsed.isFinite || parsed < 0 || amount.contains(RegExp(r"[eE]"))) {
      // Negative, non-finite and still-scientific amounts never reach
      // this point: _isUnusableAmount rejects them in fromUri, because
      // leaving them verbatim let withMaxDecimals truncate an exponent
      // into a valid-looking decimal. This stays as a guard so the raw
      // conversion can never reinterpret such an amount, and so toInt()
      // below never sees a non-finite value (it throws on those).
      return true;
    }
    if (amount.contains(".") && parsed > 0 && parsed < 1000000000) {
      return true;
    }

    // If it's a small integer (less than 1 billion), it's likely already usable.
    // The bound is checked first so toInt() never sees a huge finite value.
    if (parsed < 1000000000 && parsed == parsed.toInt()) {
      return true;
    }

    return false;
  }
}
