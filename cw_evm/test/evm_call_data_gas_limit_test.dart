import "dart:typed_data";

import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_addresses.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:cw_evm/clients/ethereum_client.dart";
import "package:cw_evm/evm_chain_transaction_history.dart";
import "package:cw_evm/evm_chain_transaction_priority.dart";
import "package:cw_evm/evm_chain_wallet.dart";
import "package:cw_evm/evm_erc20_balance.dart";
import "package:cw_evm/pending_evm_chain_transaction.dart";
import "package:cw_evm/usdt0/usdt0_quote.dart";
import "package:cw_evm/usdt0/usdt0_service.dart";
import "package:cw_evm/utils/rlp_decode.dart" as rlp;
import "package:flutter_test/flutter_test.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:web3dart/crypto.dart";
import "package:web3dart/json_rpc.dart";
import "package:web3dart/web3dart.dart";

const _testPrivateKey = "4c0883a69102937d6231471b5dbb6204fe5129617082792ae468d01a3f362318";
const _testRecipient = "0x0000000000000000000000000000000000000002";
const _testCallData = "0x12345678";

GasParamsHandler _gas(int units, int gasPrice) => GasParamsHandler(
  estimatedGasUnits: units,
  estimatedGasFee: units * gasPrice,
  maxFeePerGas: gasPrice,
  gasPrice: gasPrice,
);

class _FakeWalletInfo extends Fake implements WalletInfo {
  @override
  int internalId = 0;

  @override
  String id = "evm_call_data_gas_limit_test";

  @override
  String name = "evm_call_data_gas_limit_test";

  @override
  String address = "";

  @override
  WalletType type = WalletType.ethereum;

  @override
  HardwareWalletType? hardwareWalletType;

  @override
  int currentAccountIndex = 0;

  @override
  Future<Set<String>> getUsedAddresses() async => {};

  @override
  Future<Set<String>> getHiddenAddresses() async => {};

  @override
  Future<Set<String>> getManualAddresses() async => {};
}

class _FakeWalletAddresses extends Fake implements WalletAddresses {
  @override
  String address = "";

  @override
  String get primaryAddress => address;

  @override
  Future<void> init() async {}

  @override
  Future<void> updateAddressesInBox() async {}
}

class _NoopHistory extends Fake implements EVMChainTransactionHistory {
  @override
  Future<void> init() async {}

  @override
  Future<void> save() async {}
}

class _NoopEncryptionFileUtils extends Fake implements EncryptionFileUtils {
  @override
  Future<void> write({required String path, required String password, required String data}) async {}

  @override
  Future<String> read({required String path, required String password}) async => "";
}

class _SignCall {
  _SignCall({
    required this.gasLimit,
    required this.gasFee,
    required this.maxFeePerGas,
    required this.gasPrice,
    required this.value,
    required this.currency,
    required this.feeCurrency,
  });

  final int gasLimit;
  final Money gasFee;
  final int maxFeePerGas;
  final int? gasPrice;
  final Money value;
  final CryptoCurrency currency;
  final String feeCurrency;
}

class _RecordingEVMClient extends EthereumClient {
  final List<_SignCall> calls = [];
  int sentCalls = 0;

  @override
  Future<PendingEVMChainTransaction> signTransaction({
    required Credentials privateKey,
    required String toAddress,
    required Money amount,
    required Money gasFee,
    required int estimatedGasUnits,
    required int maxFeePerGas,
    required EVMChainTransactionPriority? priority,
    required CryptoCurrency currency,
    required String feeCurrency,
    String? contractAddress,
    String? data,
    int? gasPrice,
    bool useBlinkProtection = true,
  }) async {
    calls.add(
      _SignCall(
        gasLimit: estimatedGasUnits,
        gasFee: gasFee,
        maxFeePerGas: maxFeePerGas,
        gasPrice: gasPrice,
        value: amount,
        currency: currency,
        feeCurrency: feeCurrency,
      ),
    );
    final transaction = Transaction(
      from: privateKey.address,
      to: EthereumAddress.fromHex(toAddress),
      maxPriorityFeePerGas: priority != null
          ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip)
          : null,
      maxFeePerGas: EtherAmount.fromInt(EtherUnit.wei, maxFeePerGas),
      gasPrice: gasPrice != null ? EtherAmount.fromInt(EtherUnit.wei, gasPrice) : null,
      maxGas: estimatedGasUnits,
      value: EtherAmount.inWei(amount.amount),
      data: data == null ? Uint8List(0) : hexToBytes(data),
      nonce: 0,
    );
    final raw = await signTransactionRaw(transaction, privateKey, chainId: chainId);
    return PendingEVMChainTransaction(
      signedTransaction: prepareSignedTransactionForSending(raw),
      amount: amount,
      fee: gasFee,
      sendTransaction: () {
        sentCalls++;
      },
    );
  }
}

class _TestEVMWallet extends EVMChainWallet {
  _TestEVMWallet({required super.client})
    : super(
        walletInfo: _FakeWalletInfo(),
        derivationInfo: DerivationInfo(
          derivationType: DerivationType.bip39,
          derivationPath: "m/44'/60'/0'/0",
        ),
        nativeCurrency: CryptoCurrency.eth,
        privateKey: _testPrivateKey,
        password: "",
        encryptionFileUtils: _NoopEncryptionFileUtils(),
        initialChainId: 1,
      );

  GasParamsHandler estimate = _gas(21000, 1);
  Exception? estimateError;
  int estimateCalls = 0;

  @override
  Future<void> initErc20Tokens() async {}

  @override
  EVMChainTransactionHistory setUpTransactionHistory(
    WalletInfo walletInfo,
    String password,
    EncryptionFileUtils encryptionFileUtils,
  ) => _NoopHistory();

  @override
  Future<void> save() async {}

  @override
  Future<GasParamsHandler> calculateActualEstimatedFeeForCreateTransaction({
    required Money amount,
    required String? contractAddress,
    required String receivingAddressHex,
    required TransactionPriority? priority,
    Uint8List? data,
  }) {
    estimateCalls++;
    if (estimateError != null) {
      return Future.error(estimateError!);
    }
    return Future.value(estimate);
  }
}

class _FakePendingTransaction extends Fake implements PendingTransaction {
  @override
  Future<void> commit() async {}
}

class _NoopRpcService extends RpcService {
  _NoopRpcService() : super("http://127.0.0.1:8545");

  @override
  Future<RPCResponse> call(String function, [List<dynamic>? params]) =>
      Future.error(UnimplementedError("No RPC expected"));
}

class _USDT0CaptureWallet extends _TestEVMWallet {
  _USDT0CaptureWallet() : super(client: _RecordingEVMClient());

  int? fallbackGasLimit;
  String? capturedTo;
  String? capturedSourceTokenAddress;
  BigInt? capturedSourceTokenAmount;

  @override
  Web3Client? getWeb3Client() => Web3Client.custom(_NoopRpcService());

  @override
  Future<PendingTransaction> createCallDataTransaction(
    String to,
    String dataHex,
    Money valueWei,
    EVMChainTransactionPriority? priority,
    String? sourceTokenAddress,
    BigInt? sourceTokenAmount, {
    bool useBlinkProtection = true,
    int? fallbackGasLimit,
  }) async {
    capturedTo = to;
    capturedSourceTokenAddress = sourceTokenAddress;
    capturedSourceTokenAmount = sourceTokenAmount;
    this.fallbackGasLimit = fallbackGasLimit;
    return _FakePendingTransaction();
  }
}

Future<_TestEVMWallet> _wallet({
  required _RecordingEVMClient client,
  int balanceWei = 1000000000000000000,
}) async {
  final wallet = _TestEVMWallet(client: client);
  wallet.walletAddresses = _FakeWalletAddresses();
  await wallet.init();
  wallet.balance[CryptoCurrency.eth] = EVMChainERC20Balance(
    Money.fromInt(balanceWei, CryptoCurrency.eth),
  );
  return wallet;
}

Future<PendingEVMChainTransaction> _call(
  _TestEVMWallet wallet, {
  BigInt? valueWei,
}) async => await wallet.createCallDataTransaction(
  _testRecipient,
  _testCallData,
  Money(valueWei ?? BigInt.zero, CryptoCurrency.eth),
  EVMChainTransactionPriority.medium,
  null,
  null,
) as PendingEVMChainTransaction;

Future<PendingEVMChainTransaction> _callWithFallback(
  _TestEVMWallet wallet, {
  required int fallbackGasLimit,
  BigInt? valueWei,
}) async => await wallet.createCallDataTransaction(
  _testRecipient,
  _testCallData,
  Money(valueWei ?? BigInt.zero, CryptoCurrency.eth),
  EVMChainTransactionPriority.medium,
  null,
  null,
  fallbackGasLimit: fallbackGasLimit,
) as PendingEVMChainTransaction;

BigInt _signedGasLimit(PendingTransaction pending) {
  final bytes = hexToBytes(pending.hex);
  final isEip1559 = bytes.isNotEmpty && bytes.first == 0x02;
  final fields = rlp.decode(Uint8List.fromList(isEip1559 ? bytes.sublist(1) : bytes));
  final gasField = fields[isEip1559 ? 4 : 2] as List<int>;
  return BigInt.parse(bytesToHex(gasField), radix: 16);
}

Matcher _notEnough() => throwsA(
  isA<TransactionGenerationException>().having(
    (e) => e.message,
    "message",
    contains("Not enough"),
  ),
);

Matcher _estimateFailure() => throwsA(
  isA<TransactionGenerationException>().having(
    (e) => e.message,
    "message",
    contains("estimate gas"),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test("gas limit adds 25% rounded up", () async {
    for (final entry in {
      503333: 629167,
      400000: 500000,
      400001: 500002,
    }.entries) {
      final client = _RecordingEVMClient();
      final wallet = await _wallet(client: client);
      wallet.estimate = _gas(entry.key, 1000000000);

      final pending = await _call(wallet);
      expect(_signedGasLimit(pending), BigInt.from(entry.value), reason: "estimate ${entry.key}");
      expect(client.calls.single.gasLimit, entry.value);
    }
  });

  test("signed raw transaction carries the margined gas limit", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimate = _gas(503333, 1000000000);

    final pending = await _call(wallet);
    final bytes = hexToBytes(pending.hex);
    expect(bytes.first, 0x02);
    final fields = rlp.decode(Uint8List.fromList(bytes.sublist(1)));
    final gasField = fields[4] as List<int>;
    expect(BigInt.parse(bytesToHex(gasField), radix: 16), BigInt.from(629167));
  });

  test("fee uses the margined gas limit and the same gas price", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimate = _gas(503333, 1000000000);

    final pending = await _call(wallet);
    expect(pending.fee.amount, BigInt.from(629167 * 1000000000));
    expect(client.calls.single.gasFee.amount, BigInt.from(629167 * 1000000000));
    expect(client.calls.single.maxFeePerGas, 1000000000);
    expect(client.calls.single.gasPrice, 1000000000);
  });

  test("native balance check uses the margined fee", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client, balanceWei: 401000);
    wallet.estimate = _gas(4000, 100);

    await expectLater(_call(wallet, valueWei: BigInt.from(1000)), _notEnough());
    expect(client.calls, isEmpty);

    final enoughClient = _RecordingEVMClient();
    final enoughWallet = await _wallet(client: enoughClient, balanceWei: 501000);
    enoughWallet.estimate = _gas(4000, 100);
    final pending = await _call(enoughWallet, valueWei: BigInt.from(1000));
    expect(pending.fee.amount, BigInt.from(500000));
    expect(_signedGasLimit(pending), BigInt.from(5000));
  });

  test("zero estimate is refused before signing", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimate = _gas(0, 100);

    await expectLater(_call(wallet), _estimateFailure());
    expect(client.calls, isEmpty);
    expect(client.sentCalls, 0);
  });

  test("estimation exception is refused before signing", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimateError = Exception("node estimate failed");

    await expectLater(_call(wallet), _estimateFailure());
    expect(client.calls, isEmpty);
    expect(client.sentCalls, 0);
  });

  test("value above balance with a failed estimate still gets the balance error", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client, balanceWei: 1000);
    wallet.estimateError = Exception("node estimate failed");

    await expectLater(_call(wallet, valueWei: BigInt.from(2000)), _notEnough());
    expect(client.calls, isEmpty);
  });

  test("token balance failure wins over a failed gas estimate", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    final token = Erc20Token(
      name: "Test Token",
      symbol: "TKN",
      contractAddress: "0x1111111111111111111111111111111111111111",
      decimal: 18,
      tag: "ETH",
    );
    wallet.balance[token] = EVMChainERC20Balance(Money.fromInt(1, token));
    wallet.estimateError = Exception("node estimate failed");

    await expectLater(
      wallet.createCallDataTransaction(
        _testRecipient,
        _testCallData,
        Money.zero(CryptoCurrency.eth),
        EVMChainTransactionPriority.medium,
        token.contractAddress,
        BigInt.from(100),
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          "message",
          contains("Insufficient"),
        ),
      ),
    );
    expect(client.calls, isEmpty);
  });

  test("USDT0 fallback keeps 300,000 and zero fee for a zero estimate", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimate = _gas(0, 100);

    final pending = await _callWithFallback(wallet, fallbackGasLimit: 300000);
    expect(_signedGasLimit(pending), BigInt.from(300000));
    expect(pending.fee.amount, BigInt.zero);
    expect(client.calls.single.gasLimit, 300000);
    expect(client.calls.single.maxFeePerGas, 100);
    expect(client.calls.single.gasPrice, 100);
  });

  test("USDT0 fallback keeps 300,000 and zero params after an estimation exception", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimateError = Exception("node estimate failed");

    final pending = await _callWithFallback(wallet, fallbackGasLimit: 300000);
    expect(_signedGasLimit(pending), BigInt.from(300000));
    expect(pending.fee.amount, BigInt.zero);
    expect(client.calls.single.gasLimit, 300000);
    expect(client.calls.single.maxFeePerGas, 0);
    expect(client.calls.single.gasPrice, 0);
  });

  test("USDT0 gets the 25% margin when the estimate works", () async {
    final client = _RecordingEVMClient();
    final wallet = await _wallet(client: client);
    wallet.estimate = _gas(4000, 100);

    final pending = await _callWithFallback(wallet, fallbackGasLimit: 300000);
    expect(_signedGasLimit(pending), BigInt.from(5000));
    expect(pending.fee.amount, BigInt.from(500000));
    expect(client.calls.single.gasLimit, 5000);
    expect(client.calls.single.maxFeePerGas, 100);
    expect(client.calls.single.gasPrice, 100);
  });

  test("USDT0Service passes the 300,000 fallback", () async {
    final wallet = _USDT0CaptureWallet();
    wallet.walletAddresses = _FakeWalletAddresses();
    await wallet.init();
    final token = Erc20Token(
      name: "USDT0",
      symbol: "USDT0",
      contractAddress: "0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9",
      decimal: 6,
      tag: "ARB",
    );

    await USDT0Service.executeCrossChainTransfer(
      wallet: wallet,
      sourceChainId: 42161,
      destinationChainId: 137,
      amount: BigInt.from(1000000),
      recipientAddress: _testRecipient,
      quote: USDT0Quote(nativeFee: BigInt.from(1000), lzTokenFee: BigInt.zero),
      token: token,
      priority: EVMChainTransactionPriority.medium,
    );

    expect(wallet.fallbackGasLimit, 300000);
    expect(wallet.capturedTo, "0x14E4A1B13bf7F943c8ff7C51fb60FA964A298D92");
    expect(wallet.capturedSourceTokenAddress, token.contractAddress);
    expect(wallet.capturedSourceTokenAmount, BigInt.from(1000000));
  });
}
