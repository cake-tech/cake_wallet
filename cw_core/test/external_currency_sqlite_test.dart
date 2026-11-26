import "dart:io";

import "package:cw_core/currency_groups.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/external_currency.dart";
import "package:cw_core/provider_asset.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

Future<void> main() async {
  final dataRoot = Directory("./test/data/external_currency");

  setUpAll(() async {
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
    dataRoot.createSync(recursive: true);
    PathProviderPlatform.instance = _FakePathProviderPlatform(dataRoot.absolute.path);
    Directory("${dataRoot.path}/cake_wallet").createSync(recursive: true);

    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initDb();
  });

  tearDownAll(() async {
    await db?.close();
    db = null;
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
  });

  test("external currencies get their ids on insert and keep them on update", () async {
    final pepe = ExternalCurrency(
      assetKey: "ETH/0x6982508145454ce325ddbe47a25d4ec3d2311933",
      title: "PEPE",
      tag: "ETH",
      fullName: "Pepe",
      contractAddress: "0x6982508145454ce325ddbe47a25d4ec3d2311933",
      iconUrl: "https://example.com/pepe.png",
    );
    final nvda = ExternalCurrency(
      assetKey: "SOL/Xsc9qvGR1efVDFGLrVsmkzv3qi45LTBjeUKSPmx9qEh",
      title: "NVDAX",
      tag: "SOL",
      groups: const {CurrencyGroups.tokenizedStock},
    );

    await ExternalCurrency.saveAll([pepe, nvda]);
    expect(pepe.id, isPositive);
    expect(nvda.id, isNot(pepe.id));

    final id = pepe.id;
    pepe.disabled = true;
    await ExternalCurrency.saveAll([pepe]);
    expect(pepe.id, id);

    final stored = await ExternalCurrency.getById(id);
    expect(stored, pepe);
    expect(stored!.serialized, "ext^$id");
    expect(stored.disabled, isTrue);
    expect(stored.fullName, "Pepe");
    expect(stored.iconPath, "https://example.com/pepe.png");
    expect(stored.apiString, "crypto.0x6982508145454ce325ddbe47a25d4ec3d2311933");
    expect(stored.decimals, 20);

    final all = await ExternalCurrency.getAll();
    expect(all.map((c) => c.title), ["PEPE", "NVDAX"]);
    expect(all.last.groups, {CurrencyGroups.tokenizedStock});
  });

  test("replacing a provider's rows leaves the others and follows renamed keys", () async {
    ProviderAsset row(int provider, String key, String ticker) =>
        ProviderAsset(provider: provider, assetKey: key, ticker: ticker, network: "net");

    await ProviderAsset.replace({
      1: [row(1, "BSC/symbol:FOO", "foo"), row(1, "ETH/native", "eth")],
      5: [row(5, "BSC/symbol:FOO", "foo")],
    });

    await ProviderAsset.replace(
      {
        1: [row(1, "BSC/0xfoo", "foo")],
      },
      renamedKeys: {"BSC/symbol:FOO": "BSC/0xfoo"},
    );

    final rows = await ProviderAsset.getAll();
    expect({for (final r in rows) (r.provider, r.assetKey)}, {(1, "BSC/0xfoo"), (5, "BSC/0xfoo")});
  });
}
