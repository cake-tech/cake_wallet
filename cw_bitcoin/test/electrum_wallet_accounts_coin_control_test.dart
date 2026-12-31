
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";

import "helpers/fakes.dart";
import "helpers/fixtures.dart";

ElectrumWallet buildWallet({int currentAccountIndex = 0}) => testElectrumWallet(
      walletInfo: testWalletInfo("accounts_test", currentAccountIndex: currentAccountIndex),
    );

BitcoinUnspent coin(String hash, {required int accountIndex, int value = 1000}) => BitcoinUnspent(
      testRecord("addr-$hash", accountIndex: accountIndex),
      hash,
      value,
      0,
    );

Future<void> refreshAccountBalances(ElectrumWallet wallet) async {
  wallet.accounts.setBalancesFromCoins(
    wallet.unspentCoins,
    frozenIds: await wallet.frozenIds(),
  );
}

void main() {
  final originalStore = FrozenCoinsStore.instance;

  late ElectrumWallet wallet;

  final first = coin("aa", accountIndex: 0, value: 100);
  final second = coin("bb", accountIndex: 0, value: 200);
  final other = coin("cc", accountIndex: 1, value: 400);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FrozenCoinsStore.instance = FakeFrozenCoinsStore();
    wallet = buildWallet()
      ..unspentCoins = [first, second, other]
      ..accounts.getOrCreate(1);
  });

  tearDown(() => FrozenCoinsStore.instance = originalStore);

  group("unspents", () {
    test("lists only the current account's coins", () {
      expect(wallet.unspents.map((coin) => coin.id), [first.id, second.id]);

      final accountOne = buildWallet(currentAccountIndex: 1)
        ..unspentCoins = [first, second, other]
        ..accounts.getOrCreate(1);

      expect(accountOne.unspents.map((coin) => coin.id), [other.id]);
    });
  });

  group("spendableCoins", () {
    test("never offers another account's coins", () async {
      final spendable = await wallet.spendableCoins();

      expect(spendable.map((coin) => coin.id), [first.id, second.id]);
    });

    test("excludes a frozen coin of the current account", () async {
      await wallet.setFrozen(second.id, true);

      final spendable = await wallet.spendableCoins();

      expect(spendable.map((coin) => coin.id), [first.id]);
    });
  });

  group("freezing", () {
    test("counts only the current account's frozen coins", () async {
      await wallet.setFrozen(other.id, true);
      await wallet.setFrozen(first.id, true);

      expect(await wallet.frozenBalance(), first.value);
      expect(wallet.balance[CryptoCurrency.btc]!.frozen, Money.fromInt(first.value, CryptoCurrency.btc));
    });

    test("keeps each account's frozen amount after switching accounts", () async {
      await wallet.setFrozen(first.id, true);
      await refreshAccountBalances(wallet);

      final accountOne = buildWallet(currentAccountIndex: 1)
        ..unspentCoins = [first, second, other]
        ..accounts.getOrCreate(1);
      await accountOne.setFrozen(other.id, true);
      await refreshAccountBalances(accountOne);

      expect(wallet.accounts[0]!.balance.frozen, Money.fromInt(first.value, CryptoCurrency.btc));
      expect(accountOne.accounts[1]!.balance.frozen, Money.fromInt(other.value, CryptoCurrency.btc));
      expect(accountOne.balance[CryptoCurrency.btc]!.frozen, Money.fromInt(other.value, CryptoCurrency.btc));
    });
  });
}
