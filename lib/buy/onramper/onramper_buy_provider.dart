import 'dart:convert';
import 'dart:developer';

import 'package:cake_wallet/.secrets.g.dart' as secrets;
import 'package:cake_wallet/buy/buy_provider.dart';
import 'package:cake_wallet/buy/buy_quote.dart';
import "package:cake_wallet/buy/buy_sell_exceptions.dart";
import 'package:cake_wallet/buy/pairs_utils.dart';
import 'package:cake_wallet/buy/payment_method.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/generated/i18n.dart';
import "package:cake_wallet/new-ui/services/onramper_headless_checkout/onramper_headless_client_service.dart";
import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/onramper_headless_checkout_args.dart";
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:flutter/material.dart';
import "package:onramper_flutter/onramper_flutter.dart";
import 'package:url_launcher/url_launcher.dart';

class OnramperSignatureException implements Exception {
  OnramperSignatureException(this.message);

  final String message;

  @override
  String toString() => "OnramperSignatureException: $message";
}

class OnRamperBuyProvider extends BuyProvider {
  OnRamperBuyProvider({
    required super.wallet,
    required OnramperHeadlessClientService headlessClientService,
    super.isTestEnvironment = false,
  })  : _headlessClientService = headlessClientService,
        super(
            hardwareWalletVM: null,
            supportedCryptoList: supportedCryptoToFiatPairs(
                notSupportedCrypto: _notSupportedCrypto, notSupportedFiat: _notSupportedFiat),
            supportedFiatList: supportedFiatToCryptoPairs(
                notSupportedFiat: _notSupportedFiat, notSupportedCrypto: _notSupportedCrypto));

  static const _baseUrl = 'buy.onramper.com';
  static const _stagingBaseUrl = 'buy.onramper.dev';
  static const _baseApiUrl = 'api.onramper.com';
  static const _cIdBaseUrl = 'exchange-helper.cakewallet.com';
  static const quotes = '/quotes';
  static const paymentTypes = '/payment-types';
  static const supported = '/supported';
  static const defaultsAll = '/defaults/all';

  static const List<CryptoCurrency> _notSupportedCrypto = [];
  static const List<FiatCurrency> _notSupportedFiat = [];
  static Map<String, dynamic> _onrampMetadata = {};

  final OnramperHeadlessClientService _headlessClientService;

  String? recommendedPaymentType;

  FiatCurrency? recommendedFiat;

  String get _apiKey => secrets.onramperApiKey;

  String get _exchangeHelperApiKey => secrets.exchangeHelperApiKey;

  @override
  String get title => 'Onramper';

  @override
  String get providerDescription => S.current.onramper_option_description;

  @override
  String get lightIcon => 'assets/images/onramper_light.png';

  @override
  String get darkIcon => 'assets/images/onramper_dark.png';

  @override
  bool get isAggregator => true;

  /// Asks the exchange helper to sign the widget URL fields (Onramper Signature V2).
  /// Returns the extra query parameters to append to the widget URL: the `sigV2*` params and the
  /// `endUserIpHash` the helper bound the session to (it is part of the signature).
  Future<Map<String, String>> getOnramperSignatureParams(Map<String, String> fields) async {
    final uri = Uri.https(_cIdBaseUrl, "/api/onramper/v2");

    final response = await ProxyWrapper().post(
      clearnetUri: uri,
      headers: {"Content-Type": "application/json", "x-api-key": _exchangeHelperApiKey},
      body: json.encode({"fields": fields}),
      // The helper binds the URL to the IP it sees; browsers open it over IPv6 when they can.
      preferIPv6: true,
    );

    if (response.statusCode != 200) {
      throw OnramperSignatureException(
          "Provider currently unavailable. Status: ${response.statusCode} ${response.body}");
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final signature = body["signature"] as Map<String, dynamic>;

    return {
      ...signature.map((key, value) => MapEntry(key, value as String)),
      "endUserIpHash": body["endUserIpHash"] as String,
    };
  }

  Future<void> fetchRecommendedDefaults(bool isBuyAction) async {
    final params = {'type': isBuyAction ? 'buy' : 'sell'};

    final url = Uri.https(_baseApiUrl, '$supported$defaultsAll', params);

    try {
      final response = await ProxyWrapper().get(
        clearnetUri: url,
        headers: {'Authorization': _apiKey, 'accept': 'application/json'},
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body) as Map<String, dynamic>;
        final recommended = data['message']['recommended'] as Map<String, dynamic>;

        recommendedPaymentType = recommended['paymentMethod'] as String?;

        // the recommendation is a source -> target pair, so which side is the
        // fiat one flips with the action
        final fiat = recommended[isBuyAction ? 'source' : 'target'] as String?;
        recommendedFiat =
            fiat == null ? null : FiatCurrency.tryDeserialize(raw: fiat.toUpperCase());
      } else {
        final responseBody = jsonDecode(response.body) as Map<String, dynamic>;
        printV('Failed to fetch recommended defaults: ${responseBody['message']}');
      }
    } catch (e) {
      printV('Failed to fetch recommended defaults: $e');
    }
  }

  Future<List<PaymentMethod>> getAvailablePaymentTypes(
      String fiatCurrency, CryptoCurrency cryptoCurrency, bool isBuyAction) async {
    await fetchRecommendedDefaults(isBuyAction);

    final normalizedCryptoCurrency = cryptoCurrency.title + _getNormalizeNetwork(cryptoCurrency);

    final sourceCurrency = (isBuyAction ? fiatCurrency : normalizedCryptoCurrency).toLowerCase();
    final destinationCurrency =
        (isBuyAction ? normalizedCryptoCurrency : fiatCurrency).toLowerCase();

    final params = {'type': isBuyAction ? 'buy' : 'sell', 'destination': destinationCurrency};

    final url = Uri.https(_baseApiUrl, '$supported$paymentTypes/$sourceCurrency', params);

    try {
      final response = await ProxyWrapper()
          .get(clearnetUri: url, headers: {'Authorization': _apiKey, 'accept': 'application/json'});

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body) as Map<String, dynamic>;
        final List<dynamic> message = data['message'] as List<dynamic>;

        final allAvailablePaymentMethods = message
            .map((item) => PaymentMethod.fromOnramperJson(item as Map<String, dynamic>))
            .toList();

        return allAvailablePaymentMethods;
      } else {
        final responseBody = jsonDecode(response.body) as Map<String, dynamic>;
        printV('Failed to fetch available payment types: ${responseBody['message']}');
        return [];
      }
    } catch (e) {
      printV('Failed to fetch available payment types: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>> getOnrampMetadata() async {
    final url = Uri.https(_baseApiUrl, '$supported/onramps/all');

    try {
      final response = await ProxyWrapper()
          .get(clearnetUri: url, headers: {'Authorization': _apiKey, 'accept': 'application/json'});

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body) as Map<String, dynamic>;

        final List<dynamic> onramps = data['message'] as List<dynamic>;

        final Map<String, dynamic> result = {
          for (var onramp in onramps)
            (onramp['id'] as String): {
              'displayName': onramp['displayName'] as String,
              'svg': onramp['icons']['svg'] as String
            }
        };

        return result;
      } else {
        printV('Failed to fetch onramp metadata');
        return {};
      }
    } catch (e) {
      printV('Error occurred: $e');
      return {};
    }
  }

  @override
  Future<List<Quote>?> fetchQuote(
      {required CryptoCurrency cryptoCurrency,
      required FiatCurrency fiatCurrency,
      required double amount,
      required bool isBuyAction,
      required String walletAddress,
      PaymentType? paymentType,
      String? customPaymentMethodType,
      String? countryCode}) async {
    String? paymentMethod;

    if (isBuyAction &&
        cryptoCurrency == CryptoCurrency.xmr &&
        (paymentType == null || paymentType == PaymentType.all)) {
      paymentMethod = "debitcard";
    } else if (paymentType == PaymentType.all) {
      paymentMethod = recommendedPaymentType ?? (isBuyAction ? "creditcard" : null);
    } else if (paymentType == PaymentType.unknown) {
      paymentMethod = customPaymentMethodType;
    } else if (paymentType != null) {
      paymentMethod = normalizePaymentMethod(paymentType);
    }

    final actionType = isBuyAction ? 'buy' : 'sell';

    final normalizedCryptoCurrency =
        cryptoCurrency.title + _getNormalizeNetwork(cryptoCurrency).toUpperCase();

    final params = {
      'amount': amount.toString(),
      if (paymentMethod != null) 'paymentMethod': paymentMethod,
      'clientName': 'CakeWallet',
      if (actionType == 'sell') 'type': actionType,
    };

    log('Onramper: Fetching $actionType quote: ${isBuyAction ? normalizedCryptoCurrency : fiatCurrency.name} -> ${isBuyAction ? fiatCurrency.name : normalizedCryptoCurrency}, amount: $amount, paymentMethod: $paymentMethod');

    final sourceCurrency = isBuyAction ? fiatCurrency.name : normalizedCryptoCurrency;
    final destinationCurrency = isBuyAction ? normalizedCryptoCurrency : fiatCurrency.name;

    final url = Uri.https(_baseApiUrl, '$quotes/${sourceCurrency}/${destinationCurrency}', params);
    final headers = {'Authorization': _apiKey, 'accept': 'application/json'};

    try {
      final response = await ProxyWrapper().get(clearnetUri: url, headers: headers);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as List<dynamic>;
        if (data.isEmpty) return null;

        List<Quote> validQuotes = [];

        if (_onrampMetadata.isEmpty) _onrampMetadata = await getOnrampMetadata();

        for (var item in data) {
          if (item['errors'] != null) continue;

          final paymentMethod = (item as Map<String, dynamic>)['paymentMethod'] as String;

          final rampId = item['ramp'] as String?;
          final rampMetaData = _onrampMetadata[rampId] as Map<String, dynamic>?;

          if (rampMetaData == null) continue;

          final quotePaymentType = _getPaymentTypeByString(paymentMethod);
          final quote = Quote.fromOnramperJson(
            item,
            isBuyAction,
            _onrampMetadata,
            quotePaymentType,
            quotePaymentType == PaymentType.unknown ? paymentMethod : customPaymentMethodType,
          );
          quote.setFiatCurrency = fiatCurrency;
          quote.setCryptoCurrency = cryptoCurrency;
          validQuotes.add(quote);
        }

        if (validQuotes.isEmpty) return null;

        return validQuotes;
      } else {
        printV('Onramper: Failed to fetch rate');
        return null;
      }
    } catch (e) {
      printV('Onramper: Failed to fetch rate $e');
      return null;
    }
  }

  Future<void>? launchProvider(
      {required BuildContext context,
      required Quote quote,
      required double amount,
      required bool isBuyAction,
      required String cryptoCurrencyAddress,
      String? countryCode}) async {
    final actionType = isBuyAction ? 'buy' : 'sell';

    final primaryColor = getColorStr(
      Theme.of(context).colorScheme.primary,
    );
    final secondaryColor = getColorStr(Theme.of(context).colorScheme.surface);
    final primaryTextColor = getColorStr(Theme.of(context).colorScheme.onSurface);
    final secondaryTextColor = getColorStr(Theme.of(context).colorScheme.onSurfaceVariant);
    final containerColor = getColorStr(Theme.of(context).colorScheme.surface);
    var cardColor = getColorStr(Theme.of(context).colorScheme.surfaceContainer);

    final defaultCrypto =
        quote.cryptoCurrency.title + _getNormalizeNetwork(quote.cryptoCurrency).toLowerCase();

    final paymentMethod = quote.paymentType == PaymentType.unknown
        ? quote.customPaymentMethodType
        : normalizePaymentMethod(quote.paymentType);

    final networkWallets =
        '${_tagToNetwork(quote.cryptoCurrency.tag ?? quote.cryptoCurrency.title).toLowerCase()}:$cryptoCurrencyAddress';

    final signedFields = {"apiKey": _apiKey, "networkWallets": networkWallets};
    final signatureParams = await getOnramperSignatureParams(signedFields);

    final uri = Uri.https(isTestEnvironment ? _stagingBaseUrl : _baseUrl, '', {
      ...signedFields,
      'txnType': actionType,
      'txnFiat': quote.fiatCurrency.name,
      'txnCrypto': defaultCrypto,
      'txnAmount': amount.toString(),
      'skipTransactionScreen': "true",
      if (paymentMethod != null) 'txnPaymentMethod': paymentMethod,
      'txnOnramp': quote.rampId,
      'supportSwap': "false",
      'primaryColor': primaryColor,
      'secondaryColor': secondaryColor,
      'containerColor': containerColor,
      'primaryTextColor': primaryTextColor,
      'secondaryTextColor': secondaryTextColor,
      'cardColor': cardColor,
      ...signatureParams,
    });

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      throw BuySellLaunchException('Could not launch URL ${uri.toString()}');
    }
  }

  bool supportsHeadlessCheckout(Quote quote, {required bool isBuyAction}) =>
      isBuyAction && quote.paymentType == PaymentType.applePay && _headlessClientService.isSupported;

  OnramperHeadlessCheckoutArgs headlessCheckoutArgs({
    required Quote quote,
    required double amount,
    required String cryptoCurrencyAddress,
    required CheckoutButtonStyle buttonStyle,
  }) =>
      OnramperHeadlessCheckoutArgs(
        fiat: quote.fiatCurrency,
        curr: quote.cryptoCurrency,
        fiatAmount: amount,
        quotedRate: quote.rate,
        destinationId:
            (quote.cryptoCurrency.title + _getNormalizeNetwork(quote.cryptoCurrency)).toLowerCase(),
        network: _networkId(quote.cryptoCurrency),
        walletAddress: cryptoCurrencyAddress,
        paymentMethod: normalizePaymentMethod(PaymentType.applePay)!,
        buttonStyle: buttonStyle,
        rampId: quote.rampId,
      );

  String _networkId(CryptoCurrency currency) => currency.tag != null
      ? _tagToNetwork(currency.tag!).toLowerCase()
      : (currency.fullName ?? currency.title).replaceAll(" ", "").toLowerCase();

  List<CryptoCurrency> mainCurrency = [
    CryptoCurrency.btc,
    CryptoCurrency.eth,
    CryptoCurrency.sol,
  ];

  String _tagToNetwork(String tag) {
    switch (tag) {
      case 'POL':
        return 'POLYGON';
      case 'ARB':
        return 'ARBITRUM';
      case 'ETH':
        return 'ETHEREUM';
      case 'TRX':
        return 'TRON';
      case 'SOL':
        return 'SOLANA';
      case 'ZEC':
        return 'ZCASH';
      default:
        return tag;
    }
  }

  String _getNormalizeNetwork(CryptoCurrency currency) {
    if (mainCurrency.contains(currency)) return '';

    if (currency == CryptoCurrency.eos) return '_EOSIO';

    if (currency.tag != null) return '_' + _tagToNetwork(currency.tag!);

    return '_' + (currency.fullName?.replaceAll(' ', '') ?? currency.title);
  }

  String? normalizePaymentMethod(PaymentType paymentType) {
    switch (paymentType) {
      case PaymentType.bankTransfer:
        return 'banktransfer';
      case PaymentType.creditCard:
        return 'creditcard';
      case PaymentType.debitCard:
        return 'debitcard';
      case PaymentType.applePay:
        return 'applepay';
      case PaymentType.googlePay:
        return 'googlepay';
      case PaymentType.revolutPay:
        return 'revolutpay';
      case PaymentType.neteller:
        return 'neteller';
      case PaymentType.skrill:
        return 'skrill';
      case PaymentType.sepa:
        return 'sepabanktransfer';
      case PaymentType.sepaInstant:
        return 'sepainstant';
      case PaymentType.ach:
        return 'ach';
      case PaymentType.achInstant:
        return 'iach';
      case PaymentType.Khipu:
        return 'khipu';
      case PaymentType.palomaBanktTansfer:
        return 'palomabanktransfer';
      case PaymentType.ovo:
        return 'ovo';
      case PaymentType.zaloPay:
        return 'zalopay';
      case PaymentType.zaloBankTransfer:
        return 'zalobanktransfer';
      case PaymentType.gcash:
        return 'gcash';
      case PaymentType.imps:
        return 'imps';
      case PaymentType.dana:
        return 'dana';
      case PaymentType.ideal:
        return 'ideal';
      case PaymentType.pixPay:
        return 'pix';
      default:
        return null;
    }
  }

  PaymentType _getPaymentTypeByString(String paymentMethod) {
    switch (paymentMethod.toLowerCase()) {
      case 'banktransfer':
        return PaymentType.bankTransfer;
      case 'creditcard':
        return PaymentType.creditCard;
      case 'debitcard':
        return PaymentType.debitCard;
      case 'applepay':
        return PaymentType.applePay;
      case 'googlepay':
        return PaymentType.googlePay;
      case 'revolutpay':
        return PaymentType.revolutPay;
      case 'neteller':
        return PaymentType.neteller;
      case 'skrill':
        return PaymentType.skrill;
      case 'sepabanktransfer':
        return PaymentType.sepa;
      case 'sepainstant':
        return PaymentType.sepaInstant;
      case 'ach':
        return PaymentType.ach;
      case 'iach':
        return PaymentType.achInstant;
      case 'khipu':
        return PaymentType.Khipu;
      case 'palomabanktransfer':
        return PaymentType.palomaBanktTansfer;
      case 'ovo':
        return PaymentType.ovo;
      case 'zalopay':
        return PaymentType.zaloPay;
      case 'zalobanktransfer':
        return PaymentType.zaloBankTransfer;
      case 'gcash':
        return PaymentType.gcash;
      case 'imps':
        return PaymentType.imps;
      case 'dana':
        return PaymentType.dana;
      case 'ideal':
        return PaymentType.ideal;
      case 'pix':
        return PaymentType.pixPay;
      default:
        return PaymentType.unknown;
    }
  }

  String getColorStr(Color color) =>
      color.toARGB32().toRadixString(16).replaceAll(RegExp(r'^ff'), "");
}
