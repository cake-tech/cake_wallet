import "package:cw_core/amount/money.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/enumerable_item.dart";
import "package:intl/intl.dart";

class FiatCurrency extends EnumerableItem<String>
    with Serializable<String>
    implements Currency, AmountFormatter {
  const FiatCurrency({
    required this.symbol,
    required this.countryCode,
    required this.fullName,
    required this.emoji,
    required this.symbolSign,
    this.symbolSignAfterAmount = false,
    this.decimals = 2,
    this.isoCountryCode,
  }) : super(title: symbol, raw: symbol);

  final String symbolSign;
  final bool symbolSignAfterAmount;
  final String countryCode;
  final String? isoCountryCode;

  @override
  final String fullName;

  @override
  final int decimals;

  @override
  String get apiString => "fiat.$title";

  @override
  final String symbol;

  String get apiCountryCode => isoCountryCode ?? countryCode.toUpperCase();

  final String emoji;

  static bool Function() showsIsoCode = () => false;

  static final _amountLead = RegExp(r"^[<>~≈=+\-\s]*");
  static final _endsWithLetterOrDot = RegExp(r"[\p{L}.]$", unicode: true);
  static const _leftToRightIsolate = "\u2066";
  static const _firstStrongIsolate = "\u2068";
  static const _popDirectionalIsolate = "\u2069";

  String get signAsPrefix {
    final sign = signFor(isoCode: showsIsoCode());

    return _hugsAmount(sign) ? sign : "$sign ";
  }

  String signFor({required bool isoCode}) => isoCode ? title : symbolSign;

  bool signAfterAmountFor({required bool isoCode}) => !isoCode && symbolSignAfterAmount;

  bool signTouchesAmountFor({required bool isoCode}) =>
      !signAfterAmountFor(isoCode: isoCode) && _hugsAmount(signFor(isoCode: isoCode));

  static bool _hugsAmount(String sign) =>
      sign.runes.length == 1 && !_endsWithLetterOrDot.hasMatch(sign);

  String get label => symbolSign == title ? title : "$title ($symbolSign)";

  String get isolatedSymbolSign => "$_firstStrongIsolate$symbolSign$_popDirectionalIsolate";

  @override
  String format(String amount) => formatFor(amount, isoCode: showsIsoCode());

  String formatFor(String amount, {required bool isoCode}) => amount.isEmpty
      ? amount
      : "$_leftToRightIsolate${_withSign(amount, isoCode)}$_popDirectionalIsolate";

  String _withSign(String amount, bool isoCode) {
    final sign = signFor(isoCode: isoCode);
    final isolatedSign =
        Bidi.hasAnyRtl(sign) ? "$_firstStrongIsolate$sign$_popDirectionalIsolate" : sign;

    if (signAfterAmountFor(isoCode: isoCode)) {
      return "$amount $isolatedSign";
    }

    final gap = signTouchesAmountFor(isoCode: isoCode) ? "" : " ";

    return amount.replaceFirstMapped(_amountLead, (lead) => "${lead[0]}$isolatedSign$gap");
  }

  static List<FiatCurrency> get all => _all.values.toList();

  static List<FiatCurrency> get currenciesAvailableToBuyWith => [
        amd,
        aud,
        bgn,
        brl,
        cad,
        chf,
        clp,
        cop,
        czk,
        dkk,
        egp,
        eur,
        gbp,
        gtq,
        hkd,
        hrk,
        huf,
        idr,
        ils,
        inr,
        isk,
        jpy,
        krw,
        mad,
        mxn,
        myr,
        ngn,
        nok,
        nzd,
        php,
        pkr,
        pln,
        ron,
        sek,
        sgd,
        thb,
        twd,
        usd,
        vnd,
        zar,
        tur,
        kes,
      ];

  static const amd = FiatCurrency(
    symbol: "AMD",
    countryCode: "arm",
    fullName: "Armenian Dram",
    emoji: "🇦🇲",
    symbolSign: "֏",
  );
  static const ars = FiatCurrency(
    symbol: "ARS",
    countryCode: "arg",
    fullName: "Argentine Peso",
    emoji: "🇦🇷",
    symbolSign: r"AR$",
  );
  static const aud = FiatCurrency(
    symbol: "AUD",
    countryCode: "aus",
    fullName: "Australian Dollar",
    emoji: "🇦🇺",
    symbolSign: r"A$",
  );
  static const bdt = FiatCurrency(
    symbol: "BDT",
    countryCode: "bgd",
    fullName: "Bangladeshi Taka",
    emoji: "🇧🇩",
    symbolSign: "৳",
  );
  static const bgn = FiatCurrency(
    symbol: "BGN",
    countryCode: "bgr",
    fullName: "Bulgarian Lev",
    emoji: "🇧🇬",
    symbolSign: "лв",
    symbolSignAfterAmount: true,
  );
  static const brl = FiatCurrency(
    symbol: "BRL",
    countryCode: "bra",
    fullName: "Brazilian Real",
    emoji: "🇧🇷",
    symbolSign: r"R$",
  );
  static const cad = FiatCurrency(
    symbol: "CAD",
    countryCode: "cad",
    fullName: "Canadian Dollar",
    emoji: "🇨🇦",
    symbolSign: r"C$",
    isoCountryCode: "CAN",
  );
  static const chf = FiatCurrency(
    symbol: "CHF",
    countryCode: "che",
    fullName: "Swiss Franc",
    emoji: "🇨🇭",
    symbolSign: "CHF",
    symbolSignAfterAmount: true,
  );
  static const clp = FiatCurrency(
    symbol: "CLP",
    countryCode: "chl",
    fullName: "Chilean Peso",
    emoji: "🇨🇱",
    symbolSign: "CLP",
  );
  static const cny = FiatCurrency(
    symbol: "CNY",
    countryCode: "chn",
    fullName: "Chinese Yuan",
    emoji: "🇨🇳",
    symbolSign: "CN¥",
  );
  static const cop = FiatCurrency(
    symbol: "COP",
    countryCode: "col",
    fullName: "Colombian Peso",
    emoji: "🇨🇴",
    symbolSign: "COP",
  );
  static const czk = FiatCurrency(
    symbol: "CZK",
    countryCode: "czk",
    fullName: "Czech Koruna",
    emoji: "🇨🇿",
    symbolSign: "Kč",
    symbolSignAfterAmount: true,
    isoCountryCode: "CZE",
  );
  static const dkk = FiatCurrency(
    symbol: "DKK",
    countryCode: "dnk",
    fullName: "Danish Krone",
    emoji: "🇩🇰",
    symbolSign: "Dkr",
    symbolSignAfterAmount: true,
  );
  static const egp = FiatCurrency(
    symbol: "EGP",
    countryCode: "egy",
    fullName: "Egyptian Pound",
    emoji: "🇪🇬",
    symbolSign: "E£",
  );
  static const eur = FiatCurrency(
    symbol: "EUR",
    countryCode: "eur",
    fullName: "Euro",
    emoji: "🇪🇺",
    symbolSign: "€",
    symbolSignAfterAmount: true,
    isoCountryCode: "DEU",
  );
  static const gbp = FiatCurrency(
    symbol: "GBP",
    countryCode: "gbr",
    fullName: "Pound Sterling",
    emoji: "🇬🇧",
    symbolSign: "£",
  );
  static const ghs = FiatCurrency(
    symbol: "GHS",
    countryCode: "gha",
    fullName: "Ghanaian Cedi",
    emoji: "🇬🇭",
    symbolSign: "GH₵",
  );
  static const gtq = FiatCurrency(
    symbol: "GTQ",
    countryCode: "gtm",
    fullName: "Guatemalan Quetzal",
    emoji: "🇬🇹",
    symbolSign: "Q",
  );
  static const hkd = FiatCurrency(
    symbol: "HKD",
    countryCode: "hkg",
    fullName: "Hong Kong Dollar",
    emoji: "🇭🇰",
    symbolSign: r"HK$",
  );
  static const hrk = FiatCurrency(
    symbol: "HRK",
    countryCode: "hrv",
    fullName: "Croatian Kuna",
    emoji: "🇭🇷",
    symbolSign: "kn",
    symbolSignAfterAmount: true,
  );
  static const huf = FiatCurrency(
    symbol: "HUF",
    countryCode: "hun",
    fullName: "Hungarian Forint",
    emoji: "🇭🇺",
    symbolSign: "Ft",
    symbolSignAfterAmount: true,
  );
  static const idr = FiatCurrency(
    symbol: "IDR",
    countryCode: "idn",
    fullName: "Indonesian Rupiah",
    emoji: "🇮🇩",
    symbolSign: "Rp",
  );
  static const ils = FiatCurrency(
    symbol: "ILS",
    countryCode: "isr",
    fullName: "Israeli New Shekel",
    emoji: "🇮🇱",
    symbolSign: "₪",
  );
  static const inr = FiatCurrency(
    symbol: "INR",
    countryCode: "ind",
    fullName: "Indian Rupee",
    emoji: "🇮🇳",
    symbolSign: "₹",
  );
  static const irr = FiatCurrency(
    symbol: "IRR",
    countryCode: "irn",
    fullName: "Iranian Rial",
    emoji: "🇮🇷",
    symbolSign: "Rls",
  );
  static const isk = FiatCurrency(
    symbol: "ISK",
    countryCode: "isl",
    fullName: "Icelandic Krona Króna",
    emoji: "🇮🇸",
    symbolSign: "Ikr",
    symbolSignAfterAmount: true,
  );
  static const jpy = FiatCurrency(
    symbol: "JPY",
    countryCode: "jpn",
    fullName: "Japanese Yen",
    emoji: "🇯🇵",
    symbolSign: "¥",
  );
  static const krw = FiatCurrency(
    symbol: "KRW",
    countryCode: "kor",
    fullName: "South Korean Won",
    emoji: "🇰🇷",
    symbolSign: "₩",
  );
  static const mad = FiatCurrency(
    symbol: "MAD",
    countryCode: "mar",
    fullName: "Moroccan Dirham",
    emoji: "🇲🇦",
    symbolSign: "د.م",
    symbolSignAfterAmount: true,
  );
  static const mxn = FiatCurrency(
    symbol: "MXN",
    countryCode: "mex",
    fullName: "Mexican Peso",
    emoji: "🇲🇽",
    symbolSign: r"MX$",
  );
  static const myr = FiatCurrency(
    symbol: "MYR",
    countryCode: "mys",
    fullName: "Malaysian Ringgit",
    emoji: "🇲🇾",
    symbolSign: "RM",
  );
  static const ngn = FiatCurrency(
    symbol: "NGN",
    countryCode: "nga",
    fullName: "Nigerian Naira",
    emoji: "🇳🇬",
    symbolSign: "₦",
  );
  static const nok = FiatCurrency(
    symbol: "NOK",
    countryCode: "nor",
    fullName: "Norwegian Krone",
    emoji: "🇳🇴",
    symbolSign: "NKr",
    symbolSignAfterAmount: true,
  );
  static const nzd = FiatCurrency(
    symbol: "NZD",
    countryCode: "nzl",
    fullName: "New Zealand Dollar",
    emoji: "🇳🇿",
    symbolSign: r"NZ$",
  );
  static const php = FiatCurrency(
    symbol: "PHP",
    countryCode: "phl",
    fullName: "Philippine Peso",
    emoji: "🇵🇭",
    symbolSign: "₱",
  );
  static const pkr = FiatCurrency(
    symbol: "PKR",
    countryCode: "pak",
    fullName: "Pakistani Rupee",
    emoji: "🇵🇰",
    symbolSign: "Rs",
  );
  static const pln = FiatCurrency(
    symbol: "PLN",
    countryCode: "pol",
    fullName: "Poland Zloty złoty",
    emoji: "🇵🇱",
    symbolSign: "zł",
    symbolSignAfterAmount: true,
  );
  static const ron = FiatCurrency(
    symbol: "RON",
    countryCode: "rou",
    fullName: "Romanian Leu",
    emoji: "🇷🇴",
    symbolSign: "Lei",
    symbolSignAfterAmount: true,
  );
  static const rub = FiatCurrency(
    symbol: "RUB",
    countryCode: "rus",
    fullName: "Russian Ruble",
    emoji: "🇷🇺",
    symbolSign: "₽",
    symbolSignAfterAmount: true,
  );
  static const sar = FiatCurrency(
    symbol: "SAR",
    countryCode: "sau",
    fullName: "Saudi Riyal",
    emoji: "🇸🇦",
    symbolSign: "﷼",
  );
  static const sek = FiatCurrency(
    symbol: "SEK",
    countryCode: "swe",
    fullName: "Swedish Krona",
    emoji: "🇸🇪",
    symbolSign: "kr",
    symbolSignAfterAmount: true,
  );
  static const sgd = FiatCurrency(
    symbol: "SGD",
    countryCode: "sgp",
    fullName: "Singapore Dollar",
    emoji: "🇸🇬",
    symbolSign: r"S$",
  );
  static const thb = FiatCurrency(
    symbol: "THB",
    countryCode: "tha",
    fullName: "Thai Baht",
    emoji: "🇹🇭",
    symbolSign: "฿",
  );
  static const twd = FiatCurrency(
    symbol: "TWD",
    countryCode: "twn",
    fullName: "New Thaiwan Dollar",
    emoji: "🇹🇼",
    symbolSign: r"NT$",
  );
  static const uah = FiatCurrency(
    symbol: "UAH",
    countryCode: "ukr",
    fullName: "Ukrainian Hryvnia",
    emoji: "🇺🇦",
    symbolSign: "₴",
  );
  static const usd = FiatCurrency(
    symbol: "USD",
    countryCode: "usa",
    fullName: "United States Dollar",
    emoji: "🇺🇸",
    symbolSign: r"$",
  );
  static const vef = FiatCurrency(
    symbol: "VEF",
    countryCode: "ven",
    fullName: "Venezuelan Bolivar Bolívar",
    emoji: "🇻🇪",
    symbolSign: "Bs.",
  );
  static const vnd = FiatCurrency(
    symbol: "VND",
    countryCode: "vnm",
    fullName: "Vietnamese Dong đồng",
    emoji: "🇻🇳",
    symbolSign: "₫",
    symbolSignAfterAmount: true,
  );
  static const zar = FiatCurrency(
    symbol: "ZAR",
    countryCode: "saf",
    fullName: "South African Rand",
    emoji: "🇿🇦",
    symbolSign: "R",
    isoCountryCode: "ZAF",
  );
  static const tur = FiatCurrency(
    symbol: "TRY",
    countryCode: "tur",
    fullName: "Turkish Lira",
    emoji: "🇹🇷",
    symbolSign: "₺",
  );
  static const kes = FiatCurrency(
    symbol: "KES",
    countryCode: "ken",
    fullName: "Kenyan Shillings",
    emoji: "🇰🇪",
    symbolSign: "Sh",
  );

  static final _all = {
    FiatCurrency.amd.raw: FiatCurrency.amd,
    FiatCurrency.ars.raw: FiatCurrency.ars,
    FiatCurrency.aud.raw: FiatCurrency.aud,
    FiatCurrency.bdt.raw: FiatCurrency.bdt,
    FiatCurrency.bgn.raw: FiatCurrency.bgn,
    FiatCurrency.brl.raw: FiatCurrency.brl,
    FiatCurrency.cad.raw: FiatCurrency.cad,
    FiatCurrency.chf.raw: FiatCurrency.chf,
    FiatCurrency.clp.raw: FiatCurrency.clp,
    FiatCurrency.cny.raw: FiatCurrency.cny,
    FiatCurrency.cop.raw: FiatCurrency.cop,
    FiatCurrency.czk.raw: FiatCurrency.czk,
    FiatCurrency.dkk.raw: FiatCurrency.dkk,
    FiatCurrency.egp.raw: FiatCurrency.egp,
    FiatCurrency.eur.raw: FiatCurrency.eur,
    FiatCurrency.gbp.raw: FiatCurrency.gbp,
    FiatCurrency.ghs.raw: FiatCurrency.ghs,
    FiatCurrency.gtq.raw: FiatCurrency.gtq,
    FiatCurrency.hkd.raw: FiatCurrency.hkd,
    FiatCurrency.hrk.raw: FiatCurrency.hrk,
    FiatCurrency.huf.raw: FiatCurrency.huf,
    FiatCurrency.idr.raw: FiatCurrency.idr,
    FiatCurrency.ils.raw: FiatCurrency.ils,
    FiatCurrency.inr.raw: FiatCurrency.inr,
    FiatCurrency.irr.raw: FiatCurrency.irr,
    FiatCurrency.isk.raw: FiatCurrency.isk,
    FiatCurrency.jpy.raw: FiatCurrency.jpy,
    FiatCurrency.krw.raw: FiatCurrency.krw,
    FiatCurrency.mad.raw: FiatCurrency.mad,
    FiatCurrency.mxn.raw: FiatCurrency.mxn,
    FiatCurrency.myr.raw: FiatCurrency.myr,
    FiatCurrency.ngn.raw: FiatCurrency.ngn,
    FiatCurrency.nok.raw: FiatCurrency.nok,
    FiatCurrency.nzd.raw: FiatCurrency.nzd,
    FiatCurrency.php.raw: FiatCurrency.php,
    FiatCurrency.pkr.raw: FiatCurrency.pkr,
    FiatCurrency.pln.raw: FiatCurrency.pln,
    FiatCurrency.ron.raw: FiatCurrency.ron,
    FiatCurrency.rub.raw: FiatCurrency.rub,
    FiatCurrency.sar.raw: FiatCurrency.sar,
    FiatCurrency.sek.raw: FiatCurrency.sek,
    FiatCurrency.sgd.raw: FiatCurrency.sgd,
    FiatCurrency.thb.raw: FiatCurrency.thb,
    FiatCurrency.twd.raw: FiatCurrency.twd,
    FiatCurrency.uah.raw: FiatCurrency.uah,
    FiatCurrency.usd.raw: FiatCurrency.usd,
    FiatCurrency.vef.raw: FiatCurrency.vef,
    FiatCurrency.vnd.raw: FiatCurrency.vnd,
    FiatCurrency.zar.raw: FiatCurrency.zar,
    FiatCurrency.tur.raw: FiatCurrency.tur,
    FiatCurrency.kes.raw: FiatCurrency.kes,
  };

  static FiatCurrency deserialize({required String raw}) => _all[raw] ?? FiatCurrency.usd;

  static FiatCurrency? tryDeserialize({required String raw}) => _all[raw];

  @override
  bool operator ==(Object other) => other is FiatCurrency && other.raw == raw;

  @override
  int get hashCode => raw.hashCode ^ title.hashCode;

  @override
  String get name => raw;

  @override
  String? get tag => null;

  @override
  String get iconPath => "assets/images/flags/$countryCode.png";

  @override
  Money parseAmount(String value) => Money.parse(value, this);

  @override
  Money? tryParseAmount(String value) => Money.tryParse(value, this);

  @override
  String get serialized => "fiat^$symbol";
}
