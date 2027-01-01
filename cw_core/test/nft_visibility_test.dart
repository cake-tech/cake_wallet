import "dart:io";

import "package:cw_core/db/sqlite.dart";
import "package:cw_core/imported_nft.dart";
import "package:cw_core/nft_visibility.dart";
import "package:flutter_test/flutter_test.dart";
import "package:path_provider_platform_interface/path_provider_platform_interface.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

// Faking the documents dir keeps getAppDir() off the platform channel, so the
// test runs with a plain `flutter test` on any host and in CI.
class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;
}

Future<void> main() async {
  final dataRoot = Directory("./test/data/nft_visibility");

  Future<void> decide(String walletName, String chain, String identifier, {required bool hidden}) =>
      NFTVisibility(walletName: walletName, chain: chain, identifier: identifier, hidden: hidden)
          .save();

  Future<Map<String, bool>> decisionsFor(String walletName) async => {
        for (final row in await NFTVisibility.getAllForWallet(walletName))
          "${row.chain}/${row.identifier}": row.hidden,
      };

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

  setUp(() async {
    await db!.delete(NFTVisibility.tableName);
  });

  tearDownAll(() {
    if (dataRoot.existsSync()) {
      dataRoot.deleteSync(recursive: true);
    }
  });

  test("the last decision for an NFT replaces the earlier one on that chain only", () async {
    await decide("Main", "eth", "0xcontract:1", hidden: true);
    await decide("Main", "polygon", "0xcontract:1", hidden: true);
    await decide("Main", "eth", "0xcontract:1", hidden: false);

    expect(await decisionsFor("Main"), {"eth/0xcontract:1": false, "polygon/0xcontract:1": true});
    expect((await NFTVisibility.getAllForWallet("Main", "eth")).single.hidden, isFalse);
  });

  test("renaming a solana wallet leaves a same-named evm wallet's decisions alone", () async {
    await decide("Sol", ImportedNFT.solanaChain, "SolMint", hidden: true);
    await decide("Vault", ImportedNFT.solanaChain, "Orphan", hidden: true);
    await decide("Vault", "eth", "0xcontract:1", hidden: true);

    await NFTVisibility.renameWallet("Sol", "Vault", chains: const [ImportedNFT.solanaChain]);

    expect(await decisionsFor("Sol"), isEmpty);
    expect(await decisionsFor("Vault"), {"solana/SolMint": true, "eth/0xcontract:1": true});
  });

  test("deleting a solana wallet leaves a same-named evm wallet's decisions alone", () async {
    await decide("Vault", ImportedNFT.solanaChain, "SolMint", hidden: true);
    await decide("Vault", "eth", "0xcontract:1", hidden: true);
    await decide("Sidekick", ImportedNFT.solanaChain, "OtherMint", hidden: true);

    await NFTVisibility.deleteAllForWallet("Vault", chains: const [ImportedNFT.solanaChain]);

    expect(await decisionsFor("Vault"), {"eth/0xcontract:1": true});
    expect(await decisionsFor("Sidekick"), {"solana/OtherMint": true});
  });

  test("a database from before the table existed gets it on upgrade", () async {
    await db!.execute("DROP TABLE ${NFTVisibility.tableName}");
    await db!.setVersion(16);

    await initDb();
    await decide("Main", "eth", "0xcontract:1", hidden: true);

    expect(await decisionsFor("Main"), {"eth/0xcontract:1": true});
  });
}
