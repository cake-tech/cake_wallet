import 'dart:convert';

import 'package:cw_core/amount/money.dart';
import 'package:cw_core/balance.dart';
import "package:cw_core/crypto_currency.dart";
import 'package:cw_core/currency.dart';

class ElectrumBalance extends Balance {

  factory ElectrumBalance.zero(CryptoCurrency currency) => ElectrumBalance(
    confirmed: Money.zero(currency),
    unconfirmed: Money.zero(currency),
    frozen: Money.zero(currency),
  );

  ElectrumBalance({
    required this.confirmed,
    required this.unconfirmed,
    required this.frozen,
    this.secondConfirmed,
    this.secondUnconfirmed,
  }) : super(confirmed, unconfirmed,
            secondAvailable: secondConfirmed, secondUnavailable: secondUnconfirmed);

  Money confirmed;
  Money unconfirmed;
  Money? secondConfirmed;
  Money? secondUnconfirmed;

  @override
  Money get available => (confirmed + unconfirmed) - frozen;

  @override
  Money get unavailable => unconfirmed;

  @override
  Money frozen;

  @override
  Money get total => confirmed + unconfirmed;

  ElectrumBalance copyWith({Money? frozen}) => ElectrumBalance(
        confirmed: confirmed,
        unconfirmed: unconfirmed,
        frozen: frozen ?? this.frozen,
        secondConfirmed: secondConfirmed,
        secondUnconfirmed: secondUnconfirmed,
      );

  ElectrumBalance copy() => ElectrumBalance(
        confirmed: confirmed,
        unconfirmed: unconfirmed,
        frozen: frozen,
        secondConfirmed: secondConfirmed,
        secondUnconfirmed: secondUnconfirmed,
      );

  static ElectrumBalance? fromJSON(String? jsonSource, Currency currency) {
    if (jsonSource == null) return null;

    final decoded = json.decode(jsonSource) as Map;

    return ElectrumBalance(
      confirmed: Money.fromInt(decoded['confirmed'] as int? ?? 0, currency),
      unconfirmed: Money.fromInt(decoded['unconfirmed'] as int? ?? 0, currency),
      frozen: Money.fromInt(decoded['frozen'] as int? ?? 0, currency),
      secondConfirmed: Money.fromInt(decoded['secondConfirmed'] as int? ?? 0, currency),
      secondUnconfirmed: Money.fromInt(decoded['secondUnconfirmed'] as int? ?? 0, currency),
    );
  }

  String toJSON() => json.encode({
        'confirmed': confirmed.amount.toInt(),
        'unconfirmed': unavailable.amount.toInt(),
        'frozen': frozen.amount.toInt(),
        'secondConfirmed': secondAvailable?.amount.toInt() ?? 0,
        'secondUnconfirmed': secondUnavailable?.amount.toInt() ?? 0,
      });

  // Value equality so instances can be compared/deduped (e.g. by MobX reactions via MapEquality)
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ElectrumBalance &&
          other.confirmed == confirmed &&
          other.unconfirmed == unconfirmed &&
          other.frozen == frozen &&
          other.secondConfirmed == secondConfirmed &&
          other.secondUnconfirmed == secondUnconfirmed);

  @override
  int get hashCode => Object.hash(
        confirmed,
        unconfirmed,
        frozen,
        secondConfirmed,
        secondUnconfirmed,
      );

  bool get isZero => confirmed.isZero && unconfirmed.isZero;
}


