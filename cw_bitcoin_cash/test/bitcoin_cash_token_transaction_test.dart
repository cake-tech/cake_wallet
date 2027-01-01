import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_mnemonics_bip39.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/exceptions.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

const _feeRate = 1;
final _dust = BigInt.from(546);
final _musd = DefaultBitcoinCashTokens().initialTokens.first;
final _pusd = DefaultBitcoinCashTokens().initialTokens.last;

final _wallet = BitcoinCashWallet(
  mnemonic: "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon "
      "abandon about",
  password: "",
  walletInfo: WalletInfo.external(
    id: "bitcoin_cash_tokens_test",
    name: "tokens_test",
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
  seedBytes: MnemonicBip39.toSeed("abandon abandon abandon abandon abandon abandon abandon "
      "abandon abandon abandon abandon about"),
);

BitcoinAddressRecord _record(int index) => BitcoinAddressRecord(
      _wallet.walletAddresses.getAddress(
        index: index,
        hd: _wallet.hdForAddressRecord(
          record: BitcoinAddressRecord(
            "",
            index: index,
            type: P2pkhAddressType.p2pkh,
            network: null,
          ),
        ),
      ),
      index: index,
      type: P2pkhAddressType.p2pkh,
      network: BitcoinCashNetwork.mainnet,
    );

BitcoinCashTokenUnspent _tokenCoin(
  int amount, {
  BitcoinCashToken? token,
  int vout = 0,
  bool isConfirmed = true,
  List<int> commitment = const [],
  bool hasNFT = false,
}) =>
    BitcoinCashTokenUnspent(
      _record(0),
      "11" * 32,
      1000,
      vout,
      token: CashToken(
        category: (token ?? _musd).category,
        amount: BigInt.from(amount),
        commitment: commitment,
        bitfield: CashTokenUtils.buildBitfield(
          hasAmount: amount > 0,
          hasCommitmentLength: commitment.isNotEmpty,
          hasNFT: hasNFT,
        ),
      ),
      isConfirmed: isConfirmed,
    );

BitcoinUnspent _coin(int value, {int vout = 0}) =>
    BitcoinUnspent(_record(1), "22" * 32, value, vout);

final _recipient =
    AddressUtils.parseTokenAddress("bitcoincash:zr6m7j9njldwwzlg9v7v53unlr4jkmx6eycnjehshe");

BitcoinCashTokenTransaction _build({
  List<int> amounts = const [60],
  List<BitcoinCashTokenUnspent>? tokenCoins,
  List<BitcoinUnspent>? coins,
  bool sendAll = false,
  int feeRate = _feeRate,
  String? memo,
}) =>
    BitcoinCashTokenTransaction.build(
      token: _musd,
      recipients: [
        for (final amount in amounts)
          BitcoinCashTokenRecipient(address: _recipient, amount: BigInt.from(amount)),
      ],
      tokenCoins: tokenCoins ?? [_tokenCoin(100)],
      coins: coins ?? [_coin(100000)],
      changeAddress: BitcoinCashAddress(_record(2).address).baseAddress,
      feeRate: feeRate,
      dustAmount: _dust,
      sendAll: sendAll,
      memo: memo,
    );

BtcTransaction _sign(BitcoinCashTokenTransaction plan, {String? memo}) {
  final publicKeys =
      _wallet.publicKeysForRecords([for (final coin in plan.inputs) coin.bitcoinAddressRecord]);
  return _wallet.signTokenTransaction(
    plan,
    _wallet.tokenTransactionUtxos(plan, publicKeys),
    memo: memo,
  );
}

List<int> _tokenAmounts(BitcoinCashTokenTransaction plan) =>
    plan.outputs.whereType<BitcoinTokenOutput>().map((e) => e.token.amount.toInt()).toList();

List<int> _changeValues(BitcoinCashTokenTransaction plan) =>
    plan.outputs.whereType<BitcoinOutput>().map((e) => e.value.toInt()).toList();

int _valueIn(BitcoinCashTokenTransaction plan) =>
    plan.inputs.fold(0, (sum, coin) => sum + coin.value);

int _valueOut(BitcoinCashTokenTransaction plan) =>
    plan.outputs.fold(0, (sum, output) => sum + output.toOutput.amount.toInt());

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db!.execute(
      "CREATE TABLE walletInfoAddress "
      "(walletInfoAddressId INTEGER PRIMARY KEY, walletInfoId INTEGER, type INTEGER, "
      "address TEXT)",
    );
  });

  tearDownAll(() => db?.close());

  group("tokens", () {
    test("that are left over come back as change", () {
      final plan = _build(amounts: [99]);

      expect(_tokenAmounts(plan), [99, 1]);
      expect(plan.amount, Money(BigInt.from(99), _musd));
      expect(plan.hasChange, isTrue);
    });

    test("leave no change when the amount uses them up", () {
      expect(_tokenAmounts(_build(amounts: [100])), [100]);
    });

    test("can't be sent beyond the balance", () {
      expect(() => _build(amounts: [101]), throwsA(isA<TransactionWrongBalanceException>()));
    });

    test("can't be sent with an amount of zero", () {
      expect(() => _build(amounts: [0]), throwsA(isA<TransactionNoDustException>()));
      expect(() => _build(amounts: [50, 0]), throwsA(isA<TransactionNoDustException>()));
    });

    test("go to several recipients", () {
      final plan = _build(amounts: [30, 20]);

      expect(_tokenAmounts(plan), [30, 20, 50]);
      expect(plan.amount, Money(BigInt.from(50), _musd));
    });

    test("are taken from the largest coin first", () {
      final small = _tokenCoin(10, vout: 1);
      final large = _tokenCoin(90, vout: 2);

      expect(_build(amounts: [90], tokenCoins: [small, large]).inputs, isNot(contains(small)));
      expect(_build(amounts: [91], tokenCoins: [small, large]).inputs, containsAll([small, large]));
    });

    test("are all sent with send all", () {
      final plan = _build(
        amounts: [0],
        tokenCoins: [_tokenCoin(10, vout: 1), _tokenCoin(90, vout: 2)],
        sendAll: true,
      );

      expect(_tokenAmounts(plan), [100]);
    });

    test("are not spent from a coin that holds an NFT or another token", () {
      final nft = _tokenCoin(500, vout: 1, hasNFT: true);
      final other = _tokenCoin(500, vout: 2, token: _pusd);
      final coins = [_tokenCoin(100), nft, other];

      expect(_build(amounts: [100], tokenCoins: coins).inputs, isNot(contains(nft)));
      expect(_build(sendAll: true, tokenCoins: coins).amount, Money(BigInt.from(100), _musd));
      expect(() => _build(amounts: [101], tokenCoins: coins),
          throwsA(isA<TransactionWrongBalanceException>()));
    });
  });

  group("network fee", () {
    late BitcoinCashTokenTransaction withChange;
    late int fee;
    late int needed;

    setUp(() {
      withChange = _build();
      // Without an output for change
      fee = withChange.fee.toInt() - 34;
      // Two outputs with 1000 satoshis each, one of them is paid by the token coin
      needed = 1000 + fee;
    });

    test("is paid by the coins without a token", () {
      expect(withChange.inputs.length, 2);
      expect(_valueIn(withChange) - _valueOut(withChange), withChange.fee.toInt());
    });

    test("can use up a coin to the last satoshi", () {
      final plan = _build(coins: [_coin(needed)]);

      expect(plan.fee.toInt(), fee);
      expect(_changeValues(plan), isEmpty);
      expect(_valueIn(plan) - _valueOut(plan), fee);
    });

    test("that is one satoshi short is refused", () {
      expect(
          () => _build(coins: [_coin(needed - 1)]), throwsA(isA<BitcoinCashTokenFeeException>()));
      expect(() => _build(coins: []), throwsA(isA<BitcoinCashTokenFeeException>()));
    });

    test("takes change that is only dust", () {
      final dust = _build(coins: [_coin(needed + 34 + 546)]);
      final change = _build(coins: [_coin(needed + 34 + 547)]);

      expect(_changeValues(dust), isEmpty);
      expect(dust.fee.toInt(), fee + 34 + 546);
      expect(_changeValues(change), [547]);
      expect(change.fee.toInt(), fee + 34);
    });

    test("takes as many coins as it needs", () {
      final plan = _build(coins: [_coin(600, vout: 1), _coin(600, vout: 2), _coin(600, vout: 3)]);

      expect(plan.inputs.length, 4);
    });

    test("grows with the fee rate and the memo", () {
      expect(_build(feeRate: 3).fee, withChange.fee * BigInt.from(3));
      // OP_RETURN output: value, script length, opcode, push and five bytes
      expect(_build(memo: "hello").fee, withChange.fee + BigInt.from(8 + 1 + 1 + 1 + 5));
    });

    test("estimate fits a typical payment", () {
      expect(BitcoinCashTokenTransaction.estimateFee(2), BigInt.from(494 * 2));
      expect(withChange.fee.toInt(), inInclusiveRange(494 - 16, 494));
    });
  });

  group("signed transaction", () {
    test("carries the tokens and fits the fee", () {
      final plan = _build(amounts: [60]);
      final transaction = _sign(plan);
      final parsed = BtcTransaction.fromRaw(transaction.toHex());

      expect(parsed.inputs.length, 2);
      expect(
        parsed.outputs.map((e) => e.cashToken?.amount.toInt()),
        unorderedEquals([60, 40, null]),
      );
      expect(
        parsed.outputs.where((e) => e.cashToken != null).map((e) => e.cashToken!.category),
        everyElement(_musd.category),
      );
      // A signature is up to two bytes smaller than the largest one that the fee allows for
      expect(transaction.getSize(), inInclusiveRange(plan.fee.toInt() - 6, plan.fee.toInt()));
    });

    test("has room for a memo", () {
      final plan = _build(memo: "hello");
      final transaction = _sign(plan, memo: "hello");

      expect(transaction.outputs.length, 4);
      expect(transaction.getSize(), inInclusiveRange(plan.fee.toInt() - 6, plan.fee.toInt()));
    });
  });

  group("balance", () {
    test("counts confirmed and unconfirmed coins of one token", () {
      final balance = BitcoinCashWalletBase.tokenBalance(_musd, [
        _tokenCoin(100),
        _tokenCoin(20, vout: 1, isConfirmed: false),
        _tokenCoin(500, vout: 2, token: _pusd),
        _tokenCoin(500, vout: 3, hasNFT: true),
      ]);

      expect(balance.confirmed, Money(BigInt.from(100), _musd));
      expect(balance.unconfirmed, Money(BigInt.from(20), _musd));
    });
  });

  group("server answer", () {
    test("is read as a coin with a token", () {
      final coin = BitcoinCashTokenUnspent.fromJSON(_record(0), {
        "height": 960000,
        "tx_hash": "33" * 32,
        "tx_pos": 1,
        "value": 1000,
        "token_data": {"amount": "9223372036854775807", "category": _musd.category},
      });

      expect(coin.token.amount, BigInt.parse("9223372036854775807"));
      expect(coin.token.category, _musd.category);
      expect(coin.isFungibleOnly, isTrue);
      expect(coin.isConfirmed, isTrue);
    });

    test("tells an NFT and an unconfirmed coin apart", () {
      final coin = BitcoinCashTokenUnspent.fromJSON(_record(0), {
        "height": 0,
        "tx_hash": "33" * 32,
        "tx_pos": 1,
        "value": 1000,
        "token_data": {
          "amount": "5",
          "category": _musd.category,
          "nft": {"capability": "none", "commitment": "0a"},
        },
      });

      expect(coin.isFungibleOnly, isFalse);
      expect(coin.isConfirmed, isFalse);
    });
  });
}
