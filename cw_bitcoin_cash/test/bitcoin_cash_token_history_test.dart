import "dart:io";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_mnemonics_bip39.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _height = 960000;
const _seed = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon "
    "abandon about";

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _FakeClient extends ElectrumClient {
  final Map<String, BtcTransaction> transactions = {};
  final List<String> fetched = [];

  @override
  bool isConnected = true;

  String add(BtcTransaction transaction) {
    transactions[transaction.txId()] = transaction;
    return transaction.txId();
  }

  @override
  Future<List<Map<String, dynamic>>?> getListUnspent(
    String scriptHash, {
    String? tokenFilter,
  }) async =>
      [];

  @override
  Future<Map<String, dynamic>> getTransactionVerbose({required String hash}) async {
    fetched.add(hash);
    return {"hex": transactions[hash]!.toHex(), "time": 1700000000, "confirmations": 1};
  }

  @override
  Future<int?> getCurrentBlockChainTip() async => _height;
}

BitcoinCashToken _token({
  String name = "Test USD",
  String category = "ab",
  String symbol = "TUSD",
  int decimal = 2,
}) =>
    BitcoinCashToken(
      name: name,
      symbol: symbol,
      category: category * 32,
      decimal: decimal,
    );

P2pkhAddress _address(int seed) =>
    ECPrivate.fromBytes(List<int>.filled(32, seed)).getPublic().toP2pkhAddress();

TxOutput _output(P2pkhAddress address, int value, {BitcoinCashToken? token, int amount = 0}) =>
    TxOutput(
      amount: BigInt.from(value),
      scriptPubKey: address.toScriptPubKey(),
      cashToken: token == null
          ? null
          : CashToken(
              category: token.category,
              amount: BigInt.from(amount),
              bitfield: CashTokenUtils.buildBitfield(hasAmount: true),
            ),
    );

void main() {
  late _FakeClient client;
  late BitcoinCashWallet wallet;
  late String funding;
  late String tokenPayment;
  late String payment;

  setUp(() async {
    final root = Directory.systemTemp.createTempSync("bitcoin_cash_token_history_");
    SharedPreferences.setMockInitialValues({});
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initDb();
    addTearDown(() => db?.close());

    client = _FakeClient();
    wallet = BitcoinCashWallet(
      mnemonic: _seed,
      password: "",
      walletInfo: WalletInfo.external(
        id: "bitcoinCash_token_history",
        name: "token_history",
        type: WalletType.bitcoinCash,
        isRecovery: false,
        restoreHeight: 0,
        date: DateTime(2026),
        dirPath: "",
        path: "",
        address: "",
      ),
      derivationInfo: DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: "m/44'/145'/0'",
      ),
      encryptionFileUtils: encryptionFileUtilsFor(false),
      seedBytes: MnemonicBip39.toSeed(_seed),
      initialAddresses: [
        BitcoinAddressRecord(
          _address(1).toAddress(BitcoinCashNetwork.mainnet),
          index: 0,
          type: P2pkhAddressType.p2pkh,
          network: BitcoinCashNetwork.mainnet,
        ),
      ],
    )..electrumClient = client;
    await wallet.addToken(_token(category: "cd", symbol: "OTHER"));

    funding = client.add(
      BtcTransaction(
        inputs: [TxInput(txId: "11" * 32, txIndex: 0)],
        outputs: [_output(_address(4), 100000), _output(_address(4), 50000)],
      ),
    );
    tokenPayment = client.add(
      BtcTransaction(
        inputs: [TxInput(txId: funding, txIndex: 0)],
        outputs: [_output(_address(1), 1000, token: _token(), amount: 1234)],
      ),
    );
    payment = client.add(
      BtcTransaction(
        inputs: [TxInput(txId: funding, txIndex: 1)],
        outputs: [_output(_address(1), 49000)],
      ),
    );
    for (final id in [tokenPayment, payment]) {
      (await wallet.fetchTransactionInfos(hash: id, height: _height))
          .forEach(wallet.transactionHistory.addOne);
    }
    client.fetched.clear();
  });

  Money shown(String id) => wallet.transactionHistory.transactions[id]!.amount;

  group("a payment that came before its token was added", () {
    test("shows the token as soon as the user adds it", () async {
      expect(shown(tokenPayment), Money.fromInt(1000, CryptoCurrency.bch));

      await wallet.addToken(_token());

      expect(shown(tokenPayment), Money.fromInt(1234, _token()));
      expect(
        wallet.transactionHistory.transactions[tokenPayment]!.direction,
        TransactionDirection.incoming,
      );
      expect(shown(payment), Money.fromInt(49000, CryptoCurrency.bch));
    });

    test("is loaded once, and nothing else is", () async {
      await wallet.addToken(_token());
      expect(client.fetched, contains(tokenPayment));
      expect(client.fetched, isNot(contains(payment)));

      client.fetched.clear();
      await wallet.updateTokenTransactions();
      expect(client.fetched, isEmpty);
    });

    test("waits for the server when the wallet is offline", () async {
      client.isConnected = false;
      await wallet.addToken(_token());
      expect(client.fetched, isEmpty);
      expect(shown(tokenPayment).currency, CryptoCurrency.bch);

      // After a restart the history comes from the file
      await wallet.transactionHistory.save();
      await wallet.transactionHistory.init();
      client.isConnected = true;
      await wallet.updateTokenTransactions();
      expect(shown(tokenPayment), Money.fromInt(1234, _token()));
    });
  });

  test("a payment stays as it was when the server leaves out an input", () async {
    final input = client.transactions.remove(funding)!;
    await wallet.addToken(_token());
    expect(shown(tokenPayment), Money.fromInt(1000, CryptoCurrency.bch));

    client.add(input);
    await wallet.updateTokenTransactions();
    expect(shown(tokenPayment), Money.fromInt(1234, _token()));
  });

  for (final direction in TransactionDirection.values) {
    test("${direction.name} tokens show up once the server sends the input it left out", () async {
      final token = _token(category: "cd", symbol: "OTHER");
      final isIncoming = direction == TransactionDirection.incoming;
      TxOutput tokens({required bool isOwn}) =>
          _output(_address(isOwn ? 1 : 4), 1000, token: token, amount: 500);

      final input = BtcTransaction(
        inputs: [TxInput(txId: funding, txIndex: 1)],
        outputs: [tokens(isOwn: !isIncoming)],
      );
      final id = client.add(
        BtcTransaction(
          inputs: [TxInput(txId: input.txId(), txIndex: 0)],
          outputs: [tokens(isOwn: isIncoming)],
        ),
      );
      (await wallet.fetchTransactionInfos(hash: id, height: _height))
          .forEach(wallet.transactionHistory.addOne);
      await wallet.updateTokenTransactions();
      expect(shown(id).currency, CryptoCurrency.bch);

      client.add(input);
      await wallet.updateTokenTransactions();
      expect(shown(id), Money.fromInt(500, token));
      expect(wallet.transactionHistory.transactions[id]!.direction, direction);

      client.fetched.clear();
      await wallet.updateTokenTransactions();
      expect(client.fetched, isEmpty);
    });
  }

  test("a payment is one in BCH again when the user deletes its token", () async {
    await wallet.addToken(_token());
    await wallet.deleteToken(_token());
    expect(shown(tokenPayment), Money.fromInt(1000, CryptoCurrency.bch));

    client.fetched.clear();
    await wallet.updateTokenTransactions();
    expect(client.fetched, isEmpty);

    await wallet.addToken(_token());
    expect(shown(tokenPayment), Money.fromInt(1234, _token()));
  });

  test("a payment follows when the user corrects the decimals, the symbol or the name", () async {
    await wallet.addToken(_token(symbol: "TUDS", decimal: 0));
    expect(shown(tokenPayment).toString(), "1234");

    await wallet.addToken(_token(symbol: "TUDS"));
    expect(shown(tokenPayment).toString(), "12.34");

    await wallet.addToken(_token(name: "Tset USD"));
    expect((shown(tokenPayment).currency as BitcoinCashToken).symbol, "TUSD");

    await wallet.addToken(_token());
    expect((shown(tokenPayment).currency as BitcoinCashToken).name, "Test USD");
  });
}
