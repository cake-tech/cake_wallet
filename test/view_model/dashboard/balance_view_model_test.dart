import "package:cake_wallet/entities/balance_display_mode.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/entities/sort_balance_types.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/dashboard/balance_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/transaction_history.dart";
import "package:cw_core/transaction_info.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" show ObservableMap;
import "package:mocktail/mocktail.dart";

class _MockAppStore extends Mock implements AppStore {}

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockWallet extends Mock
    implements WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> {}

class _TestBalance extends Balance {
  _TestBalance(Money available) : super(available, Money.zero(available.currency));
}

_TestBalance _balance(String amount, CryptoCurrency currency) =>
    _TestBalance(Money.parse(amount, currency));

BalanceViewModel _buildViewModel({
  required WalletType walletType,
  required CryptoCurrency currency,
  required Map<CryptoCurrency, Balance> balances,
  Map<CryptoCurrency, double> prices = const {},
  SortBalanceBy sortBalanceBy = SortBalanceBy.FiatBalance,
  bool pinNativeTokenAtTop = false,
}) {
  final settingsStore = _MockSettingsStore();
  when(() => settingsStore.fiatCurrency).thenReturn(FiatCurrency.usd);
  when(() => settingsStore.fiatApiMode).thenReturn(FiatApiMode.enabled);
  when(() => settingsStore.balanceDisplayMode).thenReturn(BalanceDisplayMode.fullBalance);
  when(() => settingsStore.languageCode).thenReturn("en");
  when(() => settingsStore.sortBalanceBy).thenReturn(sortBalanceBy);
  when(() => settingsStore.pinNativeTokenAtTop).thenReturn(pinNativeTokenAtTop);
  when(() => settingsStore.mwebAlwaysScan).thenReturn(false);

  final wallet = _MockWallet();
  when(() => wallet.type).thenReturn(walletType);
  when(() => wallet.currency).thenReturn(currency);
  when(() => wallet.balance).thenReturn(ObservableMap.of(balances));

  final appStore = _MockAppStore();
  when(() => appStore.wallet).thenReturn(wallet);

  final fiatConversionStore = FiatConversionStore(settingsStore)..prices.addAll(prices);

  return BalanceViewModel(
    appStore: appStore,
    settingsStore: settingsStore,
    fiatConversionStore: fiatConversionStore,
  );
}

void main() {
  group("formattedBalances", () {
    group("SortBalanceBy.FiatBalance", () {
      test("sorts by fiat balance in descending order", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            CryptoCurrency.xmr: _balance("1", CryptoCurrency.xmr),
            CryptoCurrency.btc: _balance("2", CryptoCurrency.btc),
            CryptoCurrency.zec: _balance("3", CryptoCurrency.zec),
          },
          prices: {CryptoCurrency.xmr: 150, CryptoCurrency.btc: 1000, CryptoCurrency.zec: 10},
          sortBalanceBy: SortBalanceBy.FiatBalance,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.btc,
          CryptoCurrency.xmr,
          CryptoCurrency.zec,
        ]);
      });

      test("treats assets without a fiat price as zero fiat balance", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            CryptoCurrency.doge: _balance("100", CryptoCurrency.doge),
            CryptoCurrency.zec: _balance("1", CryptoCurrency.zec),
            CryptoCurrency.xmr: _balance("1", CryptoCurrency.xmr),
          },
          prices: {CryptoCurrency.xmr: 150, CryptoCurrency.zec: 10},
          sortBalanceBy: SortBalanceBy.FiatBalance,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.xmr,
          CryptoCurrency.zec,
          CryptoCurrency.doge,
        ]);
      });

      test("treats potential scam assets as having zero fiat balance", () {
        const scamToken = CryptoCurrency(
          title: "SCAM",
          raw: 9999,
          name: "scam",
          decimals: 6,
          isPotentialScam: true,
        );
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            scamToken: _balance("1000", scamToken),
            CryptoCurrency.btc: _balance("1", CryptoCurrency.btc),
          },
          prices: {scamToken: 100000, CryptoCurrency.btc: 10},
          sortBalanceBy: SortBalanceBy.FiatBalance,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.btc,
          scamToken,
        ]);
      });

      test("pins the native token at the top when enabled", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            CryptoCurrency.xmr: _balance("1", CryptoCurrency.xmr),
            CryptoCurrency.btc: _balance("1", CryptoCurrency.btc),
            CryptoCurrency.zec: _balance("1", CryptoCurrency.zec),
          },
          prices: {CryptoCurrency.xmr: 1, CryptoCurrency.btc: 100, CryptoCurrency.zec: 1000},
          sortBalanceBy: SortBalanceBy.FiatBalance,
          pinNativeTokenAtTop: true,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.xmr,
          CryptoCurrency.zec,
          CryptoCurrency.btc,
        ]);
      });

      test("does not pin the native token when disabled", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            CryptoCurrency.xmr: _balance("1", CryptoCurrency.xmr),
            CryptoCurrency.btc: _balance("1", CryptoCurrency.btc),
            CryptoCurrency.zec: _balance("1", CryptoCurrency.zec),
          },
          prices: {CryptoCurrency.xmr: 1, CryptoCurrency.btc: 100, CryptoCurrency.zec: 1000},
          sortBalanceBy: SortBalanceBy.FiatBalance,
          pinNativeTokenAtTop: false,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.zec,
          CryptoCurrency.btc,
          CryptoCurrency.xmr,
        ]);
      });
    });

    group("SortBalanceBy.GrossBalance", () {
      test("sorts by gross balance in descending order regardless of prices", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            CryptoCurrency.xmr: _balance("2", CryptoCurrency.xmr),
            CryptoCurrency.btc: _balance("5", CryptoCurrency.btc),
            CryptoCurrency.zec: _balance("10", CryptoCurrency.zec),
          },
          prices: {CryptoCurrency.xmr: 1000, CryptoCurrency.btc: 100, CryptoCurrency.zec: 1},
          sortBalanceBy: SortBalanceBy.GrossBalance,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.zec,
          CryptoCurrency.btc,
          CryptoCurrency.xmr,
        ]);
      });

      test("sorts Haven assets with XHV before XUSD regardless of sort mode", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.haven,
          currency: CryptoCurrency.xhv,
          balances: {
            CryptoCurrency.xusd: _balance("100", CryptoCurrency.xusd),
            CryptoCurrency.xhv: _balance("1", CryptoCurrency.xhv),
          },
          prices: {CryptoCurrency.xhv: 1, CryptoCurrency.xusd: 1},
          sortBalanceBy: SortBalanceBy.GrossBalance,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.xhv,
          CryptoCurrency.xusd,
        ]);
      });
    });

    group("SortBalanceBy.GrossBalance", () {
      test("sorts alphabetically from A to Z", () {
        final viewModel = _buildViewModel(
          walletType: WalletType.monero,
          currency: CryptoCurrency.xmr,
          balances: {
            CryptoCurrency.zec: _balance("1", CryptoCurrency.zec),
            CryptoCurrency.btc: _balance("1", CryptoCurrency.btc),
            CryptoCurrency.xmr: _balance("1", CryptoCurrency.xmr),
          },
          sortBalanceBy: SortBalanceBy.Alphabetical,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          CryptoCurrency.btc,
          CryptoCurrency.xmr,
          CryptoCurrency.zec,
        ]);
      });

      test("sorts EVM tokens with a balance before tokens without a balance", () {
        final zeroToken = Erc20Token(
          name: "Alpha",
          symbol: "AAA",
          contractAddress: "0x0000000000000000000000000000000000000001",
          decimal: 18,
        );
        final tokenB = Erc20Token(
          name: "Bravo",
          symbol: "BBB",
          contractAddress: "0x0000000000000000000000000000000000000002",
          decimal: 18,
        );
        final tokenC = Erc20Token(
          name: "Charlie",
          symbol: "CCC",
          contractAddress: "0x0000000000000000000000000000000000000003",
          decimal: 18,
        );
        final viewModel = _buildViewModel(
          walletType: WalletType.ethereum,
          currency: CryptoCurrency.eth,
          balances: {
            zeroToken: _balance("0", zeroToken),
            tokenC: _balance("2", tokenC),
            tokenB: _balance("1", tokenB),
          },
          sortBalanceBy: SortBalanceBy.Alphabetical,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [
          tokenB,
          tokenC,
          zeroToken,
        ]);
      });

      test("sorts Solana tokens with a balance before tokens without a balance", () {
        final zeroToken = SPLToken(
          name: "Alpha",
          symbol: "AAA",
          mintAddress: "mintA",
          decimal: 6,
          mint: "mintA",
        );
        final heldToken = SPLToken(
          name: "Zulu",
          symbol: "ZZZ",
          mintAddress: "mintZ",
          decimal: 6,
          mint: "mintZ",
        );
        final viewModel = _buildViewModel(
          walletType: WalletType.solana,
          currency: CryptoCurrency.sol,
          balances: {zeroToken: _balance("0", zeroToken), heldToken: _balance("5", heldToken)},
          sortBalanceBy: SortBalanceBy.Alphabetical,
        );

        expect(viewModel.formattedBalances.map((record) => record.asset), [heldToken, zeroToken]);
      });
    });

    test("returns an empty list when the wallet has no balances", () {
      final viewModel = _buildViewModel(
        walletType: WalletType.monero,
        currency: CryptoCurrency.xmr,
        balances: {},
      );

      expect(viewModel.formattedBalances, isEmpty);
    });
  });
}
