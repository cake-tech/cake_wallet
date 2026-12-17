import "dart:io";

import "package:cw_core/db/sqlite.dart";
import "package:cw_core/root_dir.dart";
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

Future<void> _createVersion16Db({String? payjoinSessionTable}) async {
  final version16 = await databaseFactoryFfi.openDatabase(
    "${(await getAppDir()).path}/cake.db",
    options: OpenDatabaseOptions(
      version: 16,
      onCreate: (db, _) async {
        // Every version 16 database has these two, the next upgrade adds a column to both
        await db.execute("CREATE TABLE Node (id INTEGER PRIMARY KEY)");
        await db.execute("CREATE TABLE WalletInfo (walletInfoId INTEGER PRIMARY KEY)");

        if (payjoinSessionTable != null) {
          await db.execute(payjoinSessionTable);
        }
      },
    ),
  );
  await version16.close();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() {
    final root = Directory.systemTemp.createTempSync("cw_payjoin_tables_migration_");
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
  });

  tearDownAll(() => db?.close());

  test("a version 16 database gets the payjoin tables on upgrade", () async {
    await _createVersion16Db();

    await initDb();

    final tables = await db!.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'Payjoin%' ORDER BY name",
    );
    expect(tables.map((row) => row["name"]), ["PayjoinSession", "PayjoinSessionEvents"]);
  });

  test("a version 16 payjoin session table gets the new columns and index", () async {
    await _createVersion16Db(
      payjoinSessionTable: """
      CREATE TABLE PayjoinSession (
        sessionId TEXT NOT NULL PRIMARY KEY,
        walletId TEXT NOT NULL,
        sender TEXT,
        receiver TEXT,
        pjUri TEXT,
        status TEXT NOT NULL,
        inProgressSince INTEGER,
        txId TEXT,
        rawAmount TEXT,
        error TEXT,
        originalPsbt TEXT,
        usedFallback INTEGER NOT NULL DEFAULT 0,
        recipientAddress TEXT
      )
      """,
    );

    await initDb();

    final columns = await db!.rawQuery("PRAGMA table_info(PayjoinSession)");
    expect(
      columns.map((row) => row["name"]),
      containsAll(["contributedInputs", "contributedAt", "originalTxId"]),
    );
    final indexes = await db!.rawQuery("PRAGMA index_list(PayjoinSession)");
    expect(indexes.map((row) => row["name"]), contains("idx_payjoinsession_originaltxid"));
  });
}
