import "dart:io";

import "package:cake_wallet/entities/default_settings_migration.dart";
import "package:cw_core/db/sqlite.dart";
import "package:cw_core/node.dart";
import "package:cw_core/node_list.dart";
import "package:cw_core/wallet_type.dart";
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
  TestWidgetsFlutterBinding.ensureInitialized();

  final dataRoot = Directory("./test/data/bitcoin_cash_node_list");

  setUpAll(() async {
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
    dataRoot.createSync(recursive: true);
    Directory("${dataRoot.path}/cake_wallet").createSync(recursive: true);

    PathProviderPlatform.instance = _FakePathProviderPlatform(dataRoot.absolute.path);

    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initDb();
  });

  setUp(Node.deleteAll);

  tearDownAll(() {
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
  });

  Future<List<Node>> savedNodes() => Node.getAllForWalletType(WalletType.bitcoinCash);

  group("Bitcoin Cash server list", () {
    test("has one default and no address twice", () async {
      final nodes = await loadDefaultNodes(WalletType.bitcoinCash);

      expect(nodes.map((node) => node.uriRaw).toSet().length, nodes.length);
      expect(nodes.where((node) => node.isDefault).map((node) => node.uriRaw), [
        cakeWalletBitcoinCashDefaultNodeUri,
      ]);
    });

    test("uses TLS for every server that auto switching can pick", () async {
      final nodes = await loadDefaultNodes(WalletType.bitcoinCash);
      final switchable = nodes.where((node) => node.isEnabledForAutoSwitching);

      expect(switchable, isNotEmpty);
      expect(switchable.every((node) => node.useSSL ?? false), isTrue);
      // An onion service only answers through Tor
      expect(switchable.any((node) => node.uriRaw.contains(".onion")), isFalse);
    });
  });

  group("An existing install", () {
    test("gets the new servers on the next start and keeps the ones it has", () async {
      final defaults = await loadDefaultNodes(WalletType.bitcoinCash);
      final ownServer = Node(uri: "my.server:50002", type: WalletType.bitcoinCash, useSSL: true);
      await ownServer.save();
      // The two servers that the list had before, the wallet refers to them by id
      final idByUri = {for (final node in defaults.take(2)) node.uriRaw: await node.save()};

      await validateBuiltinNodes();

      final nodes = await savedNodes();
      expect(nodes.length, defaults.length + 1);
      expect(nodes.map((node) => node.uriRaw).toSet(), {
        ownServer.uriRaw,
        ...defaults.map((node) => node.uriRaw),
      });
      for (final entry in idByUri.entries) {
        expect(nodes.firstWhere((node) => node.uriRaw == entry.key).id, entry.value);
      }
    });

    test("does not change when it starts again", () async {
      await validateBuiltinNodes();
      final before = (await savedNodes()).map((node) => node.id).toList();

      await validateBuiltinNodes();

      expect((await savedNodes()).map((node) => node.id).toList(), before);
    });
  });
}
