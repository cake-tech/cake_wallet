import "dart:ui";

import "package:cake_wallet/entities/transaction_priority_localization.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cw_bitcoin/bitcoin_transaction_priority.dart";
import "package:cw_core/monero_transaction_priority.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_decred/transaction_priority.dart";
import "package:cw_dogecoin/cw_dogecoin.dart";
import "package:cw_evm/evm_chain_transaction_priority.dart";
import "package:flutter_test/flutter_test.dart";

class _UnknownPriority extends TransactionPriority {
  const _UnknownPriority() : super(title: "Turbo", raw: 99);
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
    ...DecredTransactionPriority.all,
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

    const dcrSlow = DecredTransactionPriority.slow;
    expect(
      localizedTransactionPriorityLabel(es, dcrSlow, dcrSlow.toString()),
      "Lento ~24hrs",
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
