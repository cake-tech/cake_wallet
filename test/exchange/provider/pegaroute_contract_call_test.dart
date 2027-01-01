import "dart:convert";

import "package:cake_wallet/entities/confidential_mode.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/exchange/exchange_provider_description.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import "package:cake_wallet/exchange/trade_request.dart";
import "package:cake_wallet/exchange/utils/evm_approval.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";

import "fakes.dart";
import "mock_proxy_wrapper.dart";
import "mocks/pegaroute_mock.dart";

const _usdt = "0xdac17f958d2ee523a2206206994597c13d831ec7";
const _otherToken = "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48";
const _router = "0x1111111111111111111111111111111111111111";
const _required = 2000000;
const _swapHash = "swap-hash";
const _approvalHash = "approval-hash";
const _squidSignatureWithout0x =
    "ababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababababab";
const _squidSignature = "0x$_squidSignatureWithout0x";

class _Settings extends FakeSettingsStore {
  @override
  bool useBlinkProtection = false;

  @override
  TransactionPriority? getPriority(WalletType walletType, {int? chainId}) => null;

  @override
  final ObservableMap<String, bool> pegarouteProviderStates = ObservableMap.of({
    "instaswap": true,
    "thorchain": true,
    "maya": true,
    "squid": true,
    "openocean": true,
  });

  @override
  ConfidentialMode get confidentialMode => ConfidentialMode.standard;
}

class _FakeEvm implements EVM {
  _FakeEvm({BigInt? allowance}) : allowance = allowance ?? BigInt.zero;

  BigInt allowance;
  final List<String> log = [];
  final List<(BigInt, String, String)> approvals = [];
  (String, String, BigInt)? rawCall;

  @override
  Future<bool> isApprovalRequired(
    WalletBase wallet,
    String tokenContract,
    String spender,
    BigInt requiredAmount,
  ) async => allowance < requiredAmount;

  @override
  Future<BigInt?> getAllowance(WalletBase wallet, String tokenContract, String spender) async =>
      allowance;

  @override
  Future<PendingTransaction> createTokenApproval(
    WalletBase wallet,
    Money amount,
    String spender,
    TransactionPriority? priority, {
    bool useBlinkProtection = true,
  }) async {
    final token = (amount.currency as Erc20Token).contractAddress;
    if (wallet.chainId == 1 &&
        token.toLowerCase() == _usdt &&
        allowance > BigInt.zero &&
        amount.amount > BigInt.zero) {
      throw StateError("usdt approval signed before the allowance was reset");
    }

    approvals.add((amount.amount, spender, token));
    log.add("sign approve ${amount.amount}");
    return _FakeTx(
      "approve ${amount.amount}",
      log,
      hash: _approvalHash,
      onSent: () => allowance = amount.amount,
    );
  }

  @override
  Future<PendingTransaction> createRawCallDataTransaction(
    WalletBase wallet,
    String to,
    String dataHex,
    Money valueWei,
    TransactionPriority? priority, {
    bool useBlinkProtection = true,
    String? sourceTokenAddress,
    BigInt? sourceTokenAmount,
  }) async {
    rawCall = (to, dataHex, valueWei.amount);
    log.add("sign swap");
    return _FakeTx("swap", log, hash: _swapHash);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked on _FakeEvm");
}

class _FakeTx with PendingTransaction {
  _FakeTx(this.name, this._log, {required this.hash, this.onSent});

  final String name;
  final String hash;
  final List<String> _log;
  final void Function()? onSent;

  @override
  String get id => name;

  @override
  Money get amount => Money.zero(CryptoCurrency.eth);

  @override
  Money get fee => Money.zero(CryptoCurrency.eth);

  @override
  String get amountFormatted => "0";

  @override
  String get hex => name;

  @override
  String? get evmTxHashFromRawHex => hash;

  @override
  Future<void> commit() async {
    _log.add("send $name");
    onSent?.call();
  }

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();
}

class _FakeWallet implements WalletBase {
  _FakeWallet({this.isHardwareWallet = false, String? signature})
    : signature = signature ?? _squidSignatureWithout0x;

  @override
  int? get chainId => 1;

  @override
  final bool isHardwareWallet;
  final String signature;

  final List<String> signedMessages = [];

  @override
  final ObservableMap<CryptoCurrency, Balance> balance = ObservableMap.of({
    CryptoCurrency.eth: _FakeBalance(Money.zero(CryptoCurrency.eth)),
  });

  @override
  WalletType get type => WalletType.ethereum;

  @override
  CryptoCurrency get currency => CryptoCurrency.eth;

  @override
  Future<String> signMessage(String message, {String? address}) async {
    signedMessages.add(message);
    return signature;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError("${invocation.memberName} is not faked on _FakeWallet");
}

class _FakeBalance extends Balance {
  _FakeBalance(Money available) : super(available, Money.zero(available.currency));
}

Erc20Token _token(String contract) =>
    Erc20Token(name: "Token", symbol: "TKN", contractAddress: contract, decimal: 6, tag: "ETH");

PegarouteExchangeProvider _provider(MockProxyWrapper mock, {bool hardwareWallet = false}) =>
    PegarouteExchangeProvider(
      description: ExchangeProviderDescription.pegaroute,
      routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
      settingsStore: _Settings(),
      isHardwareWallet: () => hardwareWallet,
      proxyWrapper: mock,
      apiKey: pegarouteTestApiKey,
    );

String _quote({String provider = "instaswap"}) => jsonEncode({
  "quoteId": pegarouteQuoteId,
  "expiresAt": "2030-01-01T00:00:00.000Z",
  "routes": [
    {
      "provider": provider,
      "providerType": "api-provider",
      "expectedOutput": "500",
      "estimatedTimeSeconds": 120,
      "inputAmount": "2",
      "minAmount": "0.001",
      "memo": null,
      "inboundAddress": pegarouteDepositAddress,
    },
  ],
  "warnings": [],
});

String _swap(Map<String, dynamic> execution, {String provider = "instaswap"}) => jsonEncode({
  "transactionId": pegarouteSwapId,
  "status": "pending",
  "providerType": "api-provider",
  "route": {"provider": provider, "expectedOutput": "500", "estimatedTimeSeconds": 120},
  "execution": execution,
  "provider": {"name": provider, "referenceId": null, "details": null},
});

Map<String, dynamic> _nativeExecution({Map<String, dynamic>? signature}) => {
  "family": "evm",
  "mode": "contract-call",
  "chainId": 1,
  "to": _router,
  "data": "0x123456",
  "value": {"display": "2", "baseUnits": "2000000000000000000"},
  "gasLimit": "21000",
  "memo": null,
  "approval": null,
  "transferAmount": null,
  "signature": ?signature,
};

Map<String, dynamic> _tokenExecution({
  String token = _otherToken,
  Map<String, dynamic>? signature,
}) => {
  "family": "evm",
  "mode": "contract-call",
  "chainId": 1,
  "to": _router,
  "data": "0xabcdef",
  "value": null,
  "gasLimit": "100000",
  "memo": null,
  "approval": {
    "spender": _router,
    "tokenAddress": token,
    "amount": {"display": "2", "baseUnits": "$_required"},
  },
  "transferAmount": null,
  "signature": ?signature,
};

PegarouteMockProxyWrapper _mock(Map<String, dynamic> execution, {String provider = "instaswap"}) =>
    PegarouteMockProxyWrapper(
      onRoute: (request) {
        if (request.method == "GET" &&
            request.path == "/tokens" &&
            request.query["chain"] == "ETH") {
          return MockResponse(
            jsonEncode({
              "chain": "ETH",
              "tokens": [
                {"id": "ETH", "symbol": "ETH"},
                {"id": "USDT-$_usdt", "symbol": "USDT"},
                {"id": "TKN-$_otherToken", "symbol": "TKN"},
              ],
            }),
          );
        }
        if (request.method == "GET" && request.path == "/quote") {
          return MockResponse(_quote(provider: provider));
        }
        if (request.method == "POST" && request.path == "/swap") {
          return MockResponse(_swap(execution, provider: provider));
        }
        return null;
      },
    );

Future<PegarouteTrade> _create(
  PegarouteMockProxyWrapper mock, {
  CryptoCurrency from = CryptoCurrency.eth,
  bool hardwareWallet = false,
}) async =>
    await _provider(mock, hardwareWallet: hardwareWallet).createTrade(
          request: TradeRequest(
            refundAddress: "refund-address",
            payoutAddress: "payout-address",
            depositAmount: Money.parse("2", from),
            payoutAmount: Money.parse("500", CryptoCurrency.eth),
            isFixedRate: false,
          ),
        )
        as PegarouteTrade;

void main() {
  late EVM? realEvm;

  setUp(() => realEvm = evm);
  tearDown(() => evm = realEvm);

  test("builds the swap from the contract call execution fields", () async {
    final chain = _FakeEvm();
    evm = chain;
    final trade = await _create(_mock(_nativeExecution()));

    final tx = await _provider(_mock(_nativeExecution())).createTransaction(_FakeWallet(), trade);

    expect(tx, isNotNull);
    expect(chain.log, ["sign swap"]);
    expect(chain.rawCall, (_router, "0x123456", BigInt.parse("2000000000000000000")));
  });

  test("wraps the swap in an exact-amount approval when allowance is missing", () async {
    final chain = _FakeEvm();
    evm = chain;
    final mock = _mock(_tokenExecution());
    final token = _token(_otherToken);
    final trade = await _create(mock, from: token);

    final tx = await _provider(mock).createTransaction(_FakeWallet(), trade);

    expect(tx, isA<ApproveThenSwapTransaction>());
    expect(chain.log, ["sign approve $_required"]);
    expect(chain.approvals, [(BigInt.from(_required), _router, _otherToken)]);

    await tx!.commit();

    expect(chain.log, [
      "sign approve $_required",
      "send approve $_required",
      "sign swap",
      "send swap",
    ]);
    expect(chain.rawCall, (_router, "0xabcdef", BigInt.zero));
    expect(tx.evmTxHashFromRawHex, _swapHash);
  });

  test("builds the swap without approval when allowance is already enough", () async {
    final chain = _FakeEvm(allowance: BigInt.from(_required));
    evm = chain;
    final mock = _mock(_tokenExecution());
    final token = _token(_otherToken);
    final trade = await _create(mock, from: token);

    final tx = await _provider(mock).createTransaction(_FakeWallet(), trade);

    expect(tx, isNot(isA<ApproveThenSwapTransaction>()));
    expect(chain.log, ["sign swap"]);
    expect(chain.approvals, isEmpty);
  });

  test("USDT on Ethereum mainnet resets allowance before approving the call", () async {
    final chain = _FakeEvm(allowance: BigInt.from(5));
    evm = chain;
    final mock = _mock(_tokenExecution(token: _usdt));
    final token = _token(_usdt);
    final trade = await _create(mock, from: token);

    final tx = await _provider(mock).createTransaction(_FakeWallet(), trade);
    await tx!.commit();

    expect(chain.log, [
      "sign approve 0",
      "send approve 0",
      "sign approve $_required",
      "send approve $_required",
      "sign swap",
      "send swap",
    ]);
    expect(chain.approvals, [
      (BigInt.zero, _router, _usdt),
      (BigInt.from(_required), _router, _usdt),
    ]);
    expect(tx.evmTxHashFromRawHex, _swapHash);
  });

  test("registers only the swap hash, never the approval hash", () async {
    final chain = _FakeEvm();
    evm = chain;
    final mock = _mock(_tokenExecution());
    final token = _token(_otherToken);
    final provider = _provider(mock);
    final trade = await _create(mock, from: token);

    final tx = await provider.createTransaction(_FakeWallet(), trade);
    await tx!.commit();
    final swapHash = tx.evmTxHashFromRawHex ?? tx.id;
    await provider.registerTransaction(trade, swapHash);

    final body =
        jsonDecode(mock.requestsTo("/swap/$pegarouteSwapId/txhash").single.body!)
            as Map<String, dynamic>;
    expect(swapHash, _swapHash);
    expect(body["txHash"], _swapHash);
    expect(body.containsKey("signature"), isFalse);
    expect(body["txHash"], isNot(_approvalHash));
  });

  test("signs the Squid personal_sign message and sends the signature on registration", () async {
    final chain = _FakeEvm();
    evm = chain;
    final mock = _mock(
      _nativeExecution(signature: {"method": "personal_sign", "message": "0xorderhash"}),
      provider: "squid",
    );
    final wallet = _FakeWallet();
    final provider = _provider(mock);
    final trade = await _create(mock);

    final tx = await provider.createTransaction(wallet, trade);
    await tx!.commit();

    expect(wallet.signedMessages, ["0xorderhash"]);
    expect(trade.signature, _squidSignature);

    await provider.registerTransaction(trade, tx.evmTxHashFromRawHex ?? tx.id);

    final body =
        jsonDecode(mock.requestsTo("/swap/$pegarouteSwapId/txhash").single.body!)
            as Map<String, dynamic>;
    expect(body["txHash"], _swapHash);
    expect(body["signature"], _squidSignature);
  });

  test("rejects a malformed Squid signature", () async {
    final chain = _FakeEvm();
    evm = chain;
    final mock = _mock(
      _nativeExecution(signature: {"method": "personal_sign", "message": "0xorderhash"}),
      provider: "squid",
    );
    final wallet = _FakeWallet(signature: "0x1234");
    final trade = await _create(mock);

    await expectLater(
      _provider(mock).createTransaction(wallet, trade),
      throwsA(predicate((e) => e.toString().contains("signature"))),
    );
  });

  test("rejects a native call that pays another amount than the quote", () async {
    for (final baseUnits in ["1999999999999999999", "2000000000000000001"]) {
      final execution = _nativeExecution()
        ..["value"] = {"display": "2", "baseUnits": baseUnits};

      await expectLater(
        _create(_mock(execution)),
        throwsA(predicate((e) => "$e".contains("amount does not match"))),
      );
    }
  });

  test("rejects an approval for an invalid spender", () async {
    for (final spender in ["0x${"0" * 40}", "0x1234", ""]) {
      final execution = _tokenExecution();
      (execution["approval"] as Map<String, dynamic>)["spender"] = spender;

      await expectLater(
        _create(_mock(execution), from: _token(_otherToken)),
        throwsA(predicate((e) => "$e".contains("invalid spender"))),
      );
    }
  });

  test("rejects a contract call when chainId does not match the source chain", () async {
    final execution = _nativeExecution();
    execution["chainId"] = 10;

    await expectLater(_create(_mock(execution)), throwsA(anything));
  });

  test("rejects an approval whose token or amount differs from the route input", () async {
    final wrongToken = _tokenExecution(token: _usdt);
    final token = _token(_otherToken);
    await expectLater(_create(_mock(wrongToken), from: token), throwsA(anything));

    final wrongAmount = _tokenExecution();
    (wrongAmount["approval"] as Map<String, dynamic>)["amount"] = {
      "display": "1",
      "baseUnits": "1000000",
    };
    await expectLater(_create(_mock(wrongAmount), from: _token(_otherToken)), throwsA(anything));
  });

  group("direct token transfer without an approval", () {
    const recipient = "e757683a51cfd002de479385c2f4c9db10a5e8d2";
    const reference = "b1c274f4ff05ed05ea11254d2e3e75d9724a5f97a71aeb63882dacdff98aef68";

    String word(String hex) => hex.padLeft(64, "0");
    String transferData({
      String selector = "a9059cbb",
      String to = recipient,
      int amount = _required,
      String suffix = reference,
    }) => "0x$selector${word(to)}${word(amount.toRadixString(16))}$suffix";

    Map<String, dynamic> execution({String? data, String to = _otherToken, String value = "0"}) => {
      ..._tokenExecution(),
      "to": to,
      "data": data ?? transferData(),
      "value": {"display": value, "baseUnits": value},
      "approval": null,
    };

    test("is sent as is, in one transaction", () async {
      // calldata of a real Squid Intents swap (Base USDC, 10.6 USDC)
      const realData =
          "0xa9059cbb000000000000000000000000e757683a51cfd002de479385c2f4c9db10a5e8d2"
          "0000000000000000000000000000000000000000000000000000000000a1be40"
          "b1c274f4ff05ed05ea11254d2e3e75d9724a5f97a71aeb63882dacdff98aef68";
      expect(realData, transferData(amount: 10600000));

      for (final data in [transferData(), transferData(suffix: "")]) {
        final chain = _FakeEvm();
        evm = chain;
        final mock = _mock(execution(data: data), provider: "squid");
        final trade = await _create(mock, from: _token(_otherToken));
        final tx = await _provider(mock).createTransaction(_FakeWallet(), trade);
        await tx!.commit();

        expect(chain.approvals, isEmpty);
        expect(chain.log, ["sign swap", "send swap"]);
        expect(chain.rawCall, (_otherToken, data, BigInt.zero));
      }
    });

    final rejected = {
      "another function": execution(data: transferData(selector: "095ea7b3")),
      "transferFrom": execution(data: transferData(selector: "23b872dd")),
      "a call to another contract": execution(to: _router),
      "another token": execution(to: _usdt),
      "a higher amount": execution(data: transferData(amount: _required + 1)),
      "a lower amount": execution(data: transferData(amount: _required - 1)),
      "native value": execution(value: "1"),
      "the zero address": execution(data: transferData(to: "0" * 40)),
      "the token contract as recipient": execution(
        data: transferData(to: _otherToken.substring(2)),
      ),
      "dirty address padding": execution(
        data: transferData().replaceFirst("a9059cbb0", "a9059cbb1"),
      ),
      "more than 32 trailing bytes": execution(data: "${transferData()}00"),
      "truncated calldata": execution(data: transferData(suffix: "").substring(0, 136)),
    };
    for (final entry in rejected.entries) {
      test("rejects ${entry.key}", () async {
        await expectLater(
          _create(_mock(entry.value, provider: "squid"), from: _token(_otherToken)),
          throwsA(predicate((e) => "$e".contains("has no approval"))),
        );
      });
    }
  });

  group("THORChain router deposit with a memo", () {
    const memo = "=:s:0x538e78C80b9f0D636CdF3e3D4f9f5Da4477CD969::gp:0";
    const vault = "efe6e355bb28a53668fd3a835f82a7b4ce3bc205";
    final zero = "0" * 40;

    String word(String hex) => hex.padLeft(64, "0");
    String number(BigInt value) => word(value.toRadixString(16));
    String depositData({
      String selector = "44bc937b",
      String to = vault,
      String? asset,
      BigInt? amount,
      String depositMemo = memo,
      int offset = 160,
    }) {
      final bytes = utf8.encode(depositMemo);
      final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, "0")).join();
      return "0x$selector${word(to)}${word(asset ?? _otherToken.substring(2))}"
          "${number(amount ?? BigInt.from(_required))}${number(BigInt.from(offset))}"
          "${number(BigInt.from(1798290000))}${number(BigInt.from(bytes.length))}"
          "${hex.padRight((hex.length + 63) ~/ 64 * 64, "0")}";
    }

    Map<String, dynamic> token({String? data, String executionMemo = memo, String? spender}) => {
      ..._tokenExecution(),
      "data": data ?? depositData(),
      "memo": executionMemo,
      "approval": {
        "spender": spender ?? _router,
        "tokenAddress": _otherToken,
        "amount": {"display": "2", "baseUnits": "$_required"},
      },
    };

    test("matches the calldata Pegaroute encodes", () {
      const encoded =
        "0x44bc937b000000000000000000000000efe6e355bb28a53668fd3a835f82a7b4ce3bc205000000"
        "000000000000000000a0b86991c6218b36c1d19d4a2e9eb0ce3606eb480000000000000000000000"
        "0000000000000000000000000000000000001e848000000000000000000000000000000000000000"
        "000000000000000000000000a0000000000000000000000000000000000000000000000000000000"
        "006b2fba5000000000000000000000000000000000000000000000000000000000000000343d3a73"
        "3a307835333865373843383062396630443633364364463365334434663966354461343437374344"
        "3936393a3a67703a30000000000000000000000000";
      expect(depositData(), encoded);
    });

    test("approves the router for the exact amount, then deposits", () async {
      final chain = _FakeEvm();
      evm = chain;
      final mock = _mock(token(), provider: "thorchain");
      final trade = await _create(mock, from: _token(_otherToken));
      final tx = await _provider(mock).createTransaction(_FakeWallet(), trade);
      await tx!.commit();

      expect(chain.approvals, [(BigInt.from(_required), _router, _otherToken)]);
      expect(chain.rawCall, (_router, depositData(), BigInt.zero));
    });

    test("deposits a native coin without an approval", () async {
      final chain = _FakeEvm();
      evm = chain;
      final amount = BigInt.parse("2000000000000000000");
      final data = depositData(asset: zero, amount: amount);
      final mock = _mock({..._nativeExecution(), "data": data, "memo": memo}, provider: "thorchain");
      final trade = await _create(mock);
      await _provider(mock).createTransaction(_FakeWallet(), trade);

      expect(chain.approvals, isEmpty);
      expect(chain.rawCall, (_router, data, amount));
    });

    final rejected = {
      "another function": token(data: depositData(selector: "1fece7b4")),
      "a different memo in the call": token(data: depositData(depositMemo: "=:s:0xdead::gp:0")),
      "a different memo in the response": token(executionMemo: "=:s:0xdead::gp:0"),
      "an empty memo": token(data: depositData(depositMemo: ""), executionMemo: ""),
      "another token": token(data: depositData(asset: _usdt.substring(2))),
      "the native asset for a token": token(data: depositData(asset: "0" * 40)),
      "a higher amount": token(data: depositData(amount: BigInt.from(_required + 1))),
      "a lower amount": token(data: depositData(amount: BigInt.from(_required - 1))),
      "the zero address as vault": token(data: depositData(to: "0" * 40)),
      "another memo offset": token(data: depositData(offset: 192)),
      "trailing data": token(data: "${depositData()}00"),
      "an approval for another spender": token(spender: _usdt),
      "a memo with unrelated calldata": token(data: "0xabcdef"),
    };
    for (final entry in rejected.entries) {
      test("rejects ${entry.key}", () async {
        await expectLater(
          _create(_mock(entry.value, provider: "thorchain"), from: _token(_otherToken)),
          throwsA(predicate((e) => "$e".contains("unsupported memo"))),
        );
      });
    }
  });

  test("excludes contract calls for hardware wallets", () async {
    await expectLater(_create(_mock(_nativeExecution()), hardwareWallet: true), throwsA(anything));

    final trade = await _create(_mock(_nativeExecution()));
    final chain = _FakeEvm();
    evm = chain;
    await expectLater(
      _provider(
        _mock(_nativeExecution()),
      ).createTransaction(_FakeWallet(isHardwareWallet: true), trade),
      throwsA(anything),
    );
  });
}
