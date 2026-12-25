import "dart:ui";

import "package:cake_wallet/entities/transaction_priority_localization.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_core/monero_transaction_priority.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_dogecoin/cw_dogecoin.dart";
import "package:cw_evm/evm_chain_transaction_priority.dart";
import "package:flutter_test/flutter_test.dart";

class _UnknownPriority extends TransactionPriority {
  const _UnknownPriority() : super(title: "Turbo", raw: 99);
}

// cw_decred is not part of every cakewallet flavor: the Linux/macOS
// configure (scripts/linux/app_config.sh, scripts/macos/app_config.sh, the
// one the unit-test CI runs) omits --decred, so importing it here breaks
// that flavor with "Couldn't resolve the package cw_decred". The other
// imports are in that configure: cw_core, cw_bitcoin (--bitcoin; it also
// provides the Litecoin and Bitcoin Cash priorities), cw_dogecoin
// (--dogecoin) and cw_evm (--ethereum and the other EVM chains).
// Decred is therefore mirrored as strings, exactly as in
// cw_decred/lib/transaction_priority.dart (titles, raw values, toString
// labels and the atom/byte rate label). Drift is caught where the real
// class is available: cw_decred/test/transaction_priority_test.dart pins
// DecredTransactionPriority.all, so a new or renamed Decred title fails
// there and forces this mirror and the localization map to be updated.
class _DecredPriority extends TransactionPriority {
  const _DecredPriority({required String title, required int raw, required this.label})
      : super(title: title, raw: raw);

  final String label;

  static const List<_DecredPriority> all = [fast, medium, slow];
  static const _DecredPriority slow =
      _DecredPriority(title: "Slow", raw: 0, label: "Slow ~24hrs");
  static const _DecredPriority medium =
      _DecredPriority(title: "Medium", raw: 1, label: "Medium");
  static const _DecredPriority fast = _DecredPriority(title: "Fast", raw: 2, label: "Fast");

  String labelWithRate(int rate) => "$label ($rate atom/byte)";
}

void main() {
  tearDownAll(() => S.delegate.load(const Locale("en")));

  // MoneroTransactionPriority.all also covers Wownero, Zano and Zcash.
  final all = <TransactionPriority>[
    ...MoneroTransactionPriority.all,
    ...BitcoinTransactionPriority.all,
    ...LitecoinTransactionPriority.all,
    ...BitcoinCashTransactionPriority.all,
    ...DogecoinTransactionPriority.all,
    ...EVMChainTransactionPriority.all,
    ..._DecredPriority.all,
  ];

  test("default locale gives the English titles without loading", () {
    expect(
      localizedTransactionPriorityTitle(const S(), MoneroTransactionPriority.medium),
      "Medium",
    );
    expect(
      localizedTransactionPriorityTitle(const S(), MoneroTransactionPriority.automatic),
      "Automatic",
    );
  });

  test("every title of every priority class is localized in Spanish", () async {
    final es = await S.delegate.load(const Locale("es"));
    const expected = {
      "Slow": "Lento",
      "Medium": "Media",
      "Fast": "Rápido",
      "Fastest": "El más rápido",
      "Automatic": "Automático",
      "Custom": "Personalizado",
    };

    expect(all.length, 24);
    expect(all.map((priority) => priority.title).toSet(), expected.keys.toSet());
    for (final priority in all) {
      final localized = localizedTransactionPriorityTitle(es, priority);
      expect(localized, expected[priority.title],
          reason: "${priority.runtimeType} ${priority.title}");
      expect(localized, isNot(priority.title),
          reason: "${priority.runtimeType} ${priority.title} stayed in English");
    }
  });

  test("labels keep their exact suffix and rate in Spanish", () async {
    final es = await S.delegate.load(const Locale("es"));

    const btcSlow = BitcoinTransactionPriority.slow;
    expect(
      localizedTransactionPriorityLabel(es, btcSlow, btcSlow.labelWithRate(2, null)),
      "Lento ~24hrs+ (2 sat/byte)",
    );

    // A null customRate renders as 0 in cw_bitcoin; pin that behavior here.
    const btcCustom = BitcoinTransactionPriority.custom;
    expect(
      localizedTransactionPriorityLabel(es, btcCustom, btcCustom.labelWithRate(5, null)),
      "Personalizado (0 sat/byte)",
    );
    expect(
      localizedTransactionPriorityLabel(es, btcCustom, btcCustom.labelWithRate(5, 7)),
      "Personalizado (7 sat/byte)",
    );

    const ltcSlow = LitecoinTransactionPriority.slow;
    expect(
      localizedTransactionPriorityLabel(es, ltcSlow, ltcSlow.labelWithRate(3, null)),
      "Lento (3 Litoshi/byte)",
    );

    const decredLabels = {
      "Slow": "Lento ~24hrs",
      "Medium": "Media",
      "Fast": "Rápido",
    };
    for (final decred in _DecredPriority.all) {
      expect(
        localizedTransactionPriorityLabel(es, decred, decred.label),
        decredLabels[decred.title],
        reason: "Decred ${decred.title}",
      );
    }
    expect(
      localizedTransactionPriorityLabel(
          es, _DecredPriority.slow, _DecredPriority.slow.labelWithRate(2)),
      "Lento ~24hrs (2 atom/byte)",
    );

    const evmMedium = EVMChainTransactionPriority.medium;
    expect(
      localizedTransactionPriorityLabel(es, evmMedium, evmMedium.toString()),
      "Media",
    );

    expect(localizedTransactionPriorityTitle(es, const _UnknownPriority()), "Turbo");
    expect(
      localizedTransactionPriorityLabel(es, const _UnknownPriority(), "Turbo ~1hr"),
      "Turbo ~1hr",
    );
  });
}
