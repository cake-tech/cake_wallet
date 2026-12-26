import "dart:math" as math;

import "package:cake_wallet/entities/fiat_currency.dart";
import "package:flutter/painting.dart";
import "package:flutter_test/flutter_test.dart";
import "package:intl/intl.dart" show Bidi;

String ltr(String amount) => "\u2066$amount\u2069";

List<String> visualOrder(
  String text,
  List<String> parts, {
  TextDirection direction = TextDirection.ltr,
}) {
  final painter = TextPainter(text: TextSpan(text: text), textDirection: direction)..layout();
  final lefts = <String, double>{};
  for (final part in parts) {
    final start = text.indexOf(part);
    final boxes = painter.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + part.length),
    );
    lefts[part] = boxes.map((box) => box.left).reduce(math.min);
  }
  painter.dispose();

  return [...parts]..sort((a, b) => lefts[a]!.compareTo(lefts[b]!));
}

void main() {
  group("FiatCurrency.symbolSign", () {
    const before = false;
    const after = true;

    test("follows the CW-1209 table, with ¥ and CN¥ before the number, £ and COP", () {
      final shown = {
        for (final currency in FiatCurrency.all)
          currency.title: (currency.symbolSign, currency.symbolSignAfterAmount),
      };

      expect(shown, {
        "AMD": ("֏", before),
        "ARS": (r"AR$", before),
        "AUD": (r"A$", before),
        "BDT": ("৳", before),
        "BGN": ("лв", after),
        "BRL": (r"R$", before),
        "CAD": (r"C$", before),
        "CHF": ("CHF", after),
        "CLP": ("CLP", before),
        "CNY": ("CN¥", before),
        "COP": ("COP", before),
        "CZK": ("Kč", after),
        "DKK": ("Dkr", after),
        "EGP": ("E£", before),
        "EUR": ("€", after),
        "GBP": ("£", before),
        "GHS": ("GH₵", before),
        "GTQ": ("Q", before),
        "HKD": (r"HK$", before),
        "HRK": ("kn", after),
        "HUF": ("Ft", after),
        "IDR": ("Rp", before),
        "ILS": ("₪", before),
        "INR": ("₹", before),
        "IRR": ("Rls", before),
        "ISK": ("Ikr", after),
        "JPY": ("¥", before),
        "KES": ("Sh", before),
        "KRW": ("₩", before),
        "MAD": ("د.م", after),
        "MXN": (r"MX$", before),
        "MYR": ("RM", before),
        "NGN": ("₦", before),
        "NOK": ("NKr", after),
        "NZD": (r"NZ$", before),
        "PHP": ("₱", before),
        "PKR": ("Rs", before),
        "PLN": ("zł", after),
        "RON": ("Lei", after),
        "RUB": ("₽", after),
        "SAR": ("﷼", before),
        "SEK": ("kr", after),
        "SGD": (r"S$", before),
        "THB": ("฿", before),
        "TRY": ("₺", before),
        "TWD": (r"NT$", before),
        "UAH": ("₴", before),
        "USD": (r"$", before),
        "VEF": ("Bs.", before),
        "VND": ("₫", after),
        "ZAR": ("R", before),
      });
    });

    test("never shows two currencies with the same symbol", () {
      final currenciesBySign = <String, List<String>>{};
      for (final currency in FiatCurrency.all) {
        currenciesBySign.putIfAbsent(currency.symbolSign, () => []).add(currency.title);
      }

      expect(currenciesBySign.values.where((codes) => codes.length > 1), isEmpty);
    });
  });

  group("FiatCurrency.formatFor", () {
    test("puts a one-character sign directly in front of the amount", () {
      expect(FiatCurrency.usd.formatFor("1,234.56", isoCode: false), ltr(r"$1,234.56"));
      expect(FiatCurrency.gbp.formatFor("1,234.56", isoCode: false), ltr("£1,234.56"));
      expect(FiatCurrency.jpy.formatFor("1,234", isoCode: false), ltr("¥1,234"));
      expect(FiatCurrency.inr.formatFor("500.00", isoCode: false), ltr("₹500.00"));
    });

    test("separates a longer sign, or one that is a letter", () {
      expect(FiatCurrency.ars.formatFor("10,000", isoCode: false), ltr(r"AR$ 10,000"));
      expect(FiatCurrency.cad.formatFor("12.34", isoCode: false), ltr(r"C$ 12.34"));
      expect(FiatCurrency.cny.formatFor("12.34", isoCode: false), ltr("CN¥ 12.34"));
      expect(FiatCurrency.ghs.formatFor("5", isoCode: false), ltr("GH₵ 5"));
      expect(FiatCurrency.cop.formatFor("12", isoCode: false), ltr("COP 12"));
      expect(FiatCurrency.idr.formatFor("12.34", isoCode: false), ltr("Rp 12.34"));
      expect(FiatCurrency.vef.formatFor("12.34", isoCode: false), ltr("Bs. 12.34"));
      expect(FiatCurrency.zar.formatFor("12.34", isoCode: false), ltr("R 12.34"));
    });

    test("touches the amount only with a one-character sign before it that isn't a letter", () {
      final touching = FiatCurrency.all
          .where((currency) => currency.signTouchesAmountFor(isoCode: false))
          .map((currency) => currency.title);

      expect(
        touching,
        unorderedEquals([
          "AMD", "BDT", "GBP", "ILS", "INR", "JPY", "KRW", //
          "NGN", "PHP", "SAR", "THB", "TRY", "UAH", "USD",
        ]),
      );
    });

    test("writes a prefix that follows the same spacing for any currency", () {
      expect(FiatCurrency.usd.signAsPrefixFor(isoCode: false), r"$");
      expect(FiatCurrency.eur.signAsPrefixFor(isoCode: false), "€");
      expect(FiatCurrency.ars.signAsPrefixFor(isoCode: false), r"AR$ ");
      expect(FiatCurrency.idr.signAsPrefixFor(isoCode: false), "Rp ");
      expect(FiatCurrency.zar.signAsPrefixFor(isoCode: false), "R ");
    });

    test("puts the symbol after the amount where the design does, with a space", () {
      expect(FiatCurrency.eur.formatFor("1.234,56", isoCode: false), ltr("1.234,56 €"));
      expect(FiatCurrency.sek.formatFor("12,34", isoCode: false), ltr("12,34 kr"));
      expect(FiatCurrency.chf.formatFor("12.34", isoCode: false), ltr("12.34 CHF"));
      expect(FiatCurrency.pln.formatFor("9,99", isoCode: false), ltr("9,99 zł"));
      expect(FiatCurrency.czk.formatFor("12,34", isoCode: false), ltr("12,34 Kč"));
      expect(FiatCurrency.vnd.formatFor("1.000", isoCode: false), ltr("1.000 ₫"));
    });

    test("keeps a leading comparison, approximation, equals or minus in front", () {
      expect(FiatCurrency.usd.formatFor("< 0.01", isoCode: false), ltr(r"< $0.01"));
      expect(FiatCurrency.idr.formatFor("< 0.01", isoCode: false), ltr("< Rp 0.01"));
      expect(FiatCurrency.eur.formatFor("< 0.01", isoCode: false), ltr("< 0.01 €"));
      expect(FiatCurrency.usd.formatFor("-5.00", isoCode: false), ltr(r"-$5.00"));
      expect(FiatCurrency.usd.formatFor("~12.34", isoCode: false), ltr(r"~$12.34"));
      expect(FiatCurrency.eur.formatFor("≈ 5.00", isoCode: false), ltr("≈ 5.00 €"));
      expect(FiatCurrency.usd.formatFor("= 12.34", isoCode: false), ltr(r"= $12.34"));
    });

    test("keeps a hidden amount hidden", () {
      expect(FiatCurrency.usd.formatFor("●●●●●", isoCode: false), ltr(r"$●●●●●"));
      expect(FiatCurrency.eur.formatFor("●●●●●", isoCode: false), ltr("●●●●● €"));
    });

    test("leaves an empty amount empty", () {
      expect(FiatCurrency.usd.formatFor("", isoCode: false), "");
      expect(FiatCurrency.eur.formatFor("", isoCode: false), "");
    });
  });

  group("right-to-left symbols", () {
    testWidgets("stay on their side of the amount", (tester) async {
      expect(
        visualOrder(FiatCurrency.sar.formatFor("1,234.56", isoCode: false), ["﷼", "1,234.56"]),
        ["﷼", "1,234.56"],
      );
      expect(
        visualOrder(FiatCurrency.mad.formatFor("1,234.56", isoCode: false), ["1,234.56", "د.م"]),
        ["1,234.56", "د.م"],
      );
    });

    testWidgets("keep the text around them in reading order", (tester) async {
      for (final currency in [FiatCurrency.sar, FiatCurrency.mad]) {
        final low = currency.formatFor("5.00", isoCode: false);
        final high = currency.formatFor("100.00", isoCode: false);
        final range = "$low - $high";
        final redirect = "$high → 0.00123 BTC";

        expect(visualOrder(range, ["5.00", "100.00"]), ["5.00", "100.00"], reason: currency.title);
        expect(
          visualOrder(redirect, ["100.00", "→", "0.00123"]),
          ["100.00", "→", "0.00123"],
          reason: currency.title,
        );
      }
    });
  });

  group("in a right-to-left UI", () {
    testWidgets("reads every amount as it does in English", (tester) async {
      final amounts = {
        FiatCurrency.usd.formatFor("1,234.56", isoCode: false): [r"$", "1,234.56"],
        FiatCurrency.eur.formatFor("1.234,56", isoCode: false): ["1.234,56", "€"],
        FiatCurrency.idr.formatFor("< 0.01", isoCode: false): ["<", "Rp", "0.01"],
        FiatCurrency.usd.formatFor("-5.00", isoCode: false): ["-", r"$", "5.00"],
        FiatCurrency.usd.formatFor("~12.34", isoCode: false): ["~", r"$", "12.34"],
        FiatCurrency.eur.formatFor("≈ 5.00", isoCode: false): ["≈", "5.00", "€"],
        FiatCurrency.usd.formatFor("= 12.34", isoCode: false): ["=", r"$", "12.34"],
        FiatCurrency.usd.formatFor("●●●●●", isoCode: false): [r"$", "●●●●●"],
        FiatCurrency.sar.formatFor("1,234.56", isoCode: false): ["﷼", "1,234.56"],
        FiatCurrency.mad.formatFor("1,234.56", isoCode: false): ["1,234.56", "د.م"],
      };

      for (final MapEntry(key: amount, value: parts) in amounts.entries) {
        expect(visualOrder(amount, parts, direction: TextDirection.rtl), parts, reason: amount);
      }
    });

    testWidgets("keeps an isolated symbol in order inside right-to-left text", (tester) async {
      for (final currency in FiatCurrency.all) {
        final symbol = currency.symbolSign;
        if (symbol.length < 2 || Bidi.hasAnyRtl(symbol)) {
          continue;
        }
        final head = symbol.substring(0, symbol.length - 1);
        final tail = symbol.substring(symbol.length - 1);
        final option = "الرمز (${currency.isolatedSymbolSign})";

        expect(
          visualOrder(option, [head, tail], direction: TextDirection.rtl),
          [head, tail],
          reason: currency.title,
        );
      }
    });

    testWidgets("keeps an amount in order inside right-to-left text", (tester) async {
      final sentence = "المبلغ ${FiatCurrency.eur.formatFor("5.00", isoCode: false)}";

      expect(visualOrder(sentence, ["5.00", "€"], direction: TextDirection.rtl), ["5.00", "€"]);
    });
  });

  group("ISO code format", () {
    test("puts the code in front of every amount", () {
      expect(FiatCurrency.usd.formatFor("1,234.56", isoCode: true), ltr("USD 1,234.56"));
      expect(FiatCurrency.eur.formatFor("1.234,56", isoCode: true), ltr("EUR 1.234,56"));
      expect(FiatCurrency.jpy.formatFor("1,234", isoCode: true), ltr("JPY 1,234"));
      expect(FiatCurrency.usd.formatFor("< 0.01", isoCode: true), ltr("< USD 0.01"));
    });

    test("uses the code as the sign, before the amount and spaced from it", () {
      for (final currency in FiatCurrency.all) {
        expect(currency.signFor(isoCode: true), currency.title);
        expect(currency.signAfterAmountFor(isoCode: true), isFalse, reason: currency.title);
        expect(currency.signTouchesAmountFor(isoCode: true), isFalse, reason: currency.title);
        expect(
          currency.signAsPrefixFor(isoCode: true),
          "${currency.title} ",
          reason: currency.title,
        );
      }
    });

    test("keeps the symbol in the currency name", () {
      expect(FiatCurrency.cad.label, r"CAD (C$)");
      expect(FiatCurrency.cad.symbolSign, r"C$");
    });
  });

  group("FiatCurrency.label", () {
    test("names the currency by code with its symbol", () {
      expect(FiatCurrency.usd.label, r"USD ($)");
      expect(FiatCurrency.eur.label, "EUR (€)");
      expect(FiatCurrency.cad.label, r"CAD (C$)");
      expect(FiatCurrency.sek.label, "SEK (kr)");
    });

    test("is the bare code when the symbol is the code", () {
      expect(FiatCurrency.chf.label, "CHF");
      expect(FiatCurrency.clp.label, "CLP");
      expect(FiatCurrency.cop.label, "COP");
    });
  });

  test("THB and TWD use the correct full names and country flags", () {
    expect(FiatCurrency.thb.symbol, "THB");
    expect(FiatCurrency.thb.fullName, "Thai Baht");
    expect(FiatCurrency.thb.countryCode, "tha");

    expect(FiatCurrency.twd.symbol, "TWD");
    expect(FiatCurrency.twd.fullName, "New Taiwan Dollar");
    expect(FiatCurrency.twd.countryCode, "twn");
  });

  group("FiatCurrency as a value sent to providers and storage", () {
    test("still serializes to the ISO code", () {
      for (final currency in FiatCurrency.all) {
        final code = currency.raw;

        expect(code, matches(RegExp(r"^[A-Z]{3}$")));
        expect(currency.toString(), code);
        expect(currency.title, code);
        expect(currency.symbol, code);
        expect(currency.name, code);
        expect(currency.serialize(), code);
      }
    });
  });
}
