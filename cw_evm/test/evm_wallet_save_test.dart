import "dart:convert";
import "dart:io";

import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";
import "package:cw_evm/clients/evm_chain_client.dart";
import "package:cw_evm/evm_chain_wallet.dart";
import "package:cw_evm/evm_erc20_balance.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:web3dart/web3dart.dart";

const _walletName = "save_test";

// Keeps the wallet files and the database in a temporary directory.
class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _RecordingFileUtils extends EncryptionFileUtils {
  final Map<String, String> writes = {};

  @override
  Future<void> write({
    required String path,
    required String password,
    required String data,
  }) async {
    writes[path.split("/").last] = data;
  }

  @override
  Future<String> read({required String path, required String password}) async => "";
}

class _FakeClient extends EVMChainClient {
  _FakeClient() : super(chainId: 1);

  int nativeBalance = 100;
  int tokenBalance = 5;
  bool isOffline = false;

  @override
  Future<Map<CryptoCurrency, EVMChainERC20Balance>> fetchBalances(
    EthereumAddress address, {
    required CryptoCurrency nativeCurrency,
    required List<Erc20Token> tokens,
  }) async {
    if (isOffline) {
      throw const SocketException("offline");
    }

    return {
      nativeCurrency: EVMChainERC20Balance(Money.fromInt(nativeBalance, nativeCurrency)),
      for (final token in tokens) token: EVMChainERC20Balance(Money.fromInt(tokenBalance, token)),
    };
  }
}

void main() {
  late Directory root;
  late _RecordingFileUtils files;
  late _FakeClient client;
  late EVMChainWallet wallet;

  setUpAll(() async {
    root = Directory.systemTemp.createTempSync("evm_wallet_save_test");
    // On Linux getAppDir() only uses the documents directory if it has a cake_wallet folder.
    Directory("${root.path}/cake_wallet").createSync();
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    SharedPreferences.setMockInitialValues({});

    await initDb();
  });

  tearDownAll(() async {
    await db?.close();
    root.deleteSync(recursive: true);
  });

  setUp(() async {
    files = _RecordingFileUtils();
    client = _FakeClient();
    wallet = EVMChainWallet(
      walletInfo: WalletInfo.external(
        id: _walletName,
        name: _walletName,
        type: WalletType.ethereum,
        isRecovery: false,
        restoreHeight: 0,
        date: DateTime(2026),
        dirPath: "",
        path: "",
        address: "",
      ),
      derivationInfo: DerivationInfo(),
      client: client,
      nativeCurrency: CryptoCurrency.eth,
      privateKey: "1".padLeft(64, "0"),
      password: "",
      encryptionFileUtils: files,
    );

    await wallet.init();
    await wallet.updateBalance();
    files.writes.clear();
  });

  test("an unchanged balance does not rewrite the wallet files", () async {
    await wallet.updateBalance();

    expect(files.writes, isEmpty);
  });

  test("a failed balance request does not rewrite the wallet files", () async {
    client.isOffline = true;

    await wallet.updateBalance();

    expect(files.writes, isEmpty);
    expect(wallet.balance[CryptoCurrency.eth]!.available.amount, BigInt.from(100));
  });

  test("a changed native balance is saved", () async {
    client.nativeBalance = 200;

    await wallet.updateBalance();

    final walletFile = json.decode(files.writes[_walletName]!) as Map<String, dynamic>;
    expect(walletFile["balance"], '{"balanceInWei":"200"}');
  });

  test("a changed token balance is updated without rewriting the wallet files", () async {
    client.tokenBalance = 7;

    await wallet.updateBalance();

    final tokens = wallet.balance.keys.whereType<Erc20Token>();
    expect(tokens, isNotEmpty);
    expect(
      tokens.map((token) => wallet.balance[token]!.available.amount),
      everyElement(BigInt.from(7)),
    );
    expect(files.writes, isEmpty);
  });
}
