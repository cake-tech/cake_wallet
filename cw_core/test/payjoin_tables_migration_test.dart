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

void main() {
  setUpAll(() {
    final root = Directory.systemTemp.createTempSync("cw_payjoin_tables_migration_");
    PathProviderPlatform.instance = _FakePathProviderPlatform(root.path);
    Directory("${root.path}/cake_wallet").createSync(recursive: true);
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDownAll(() => db?.close());

  test("a version 16 database gets the payjoin tables on upgrade", () async {
    final dbPath = "${(await getAppDir()).path}/cake.db";
    final version16 = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(version: 16, onCreate: (_, _) {}),
    );
    await version16.close();

    await initDb();

    final tables = await db!.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE 'Payjoin%' ORDER BY name",
    );
    expect(tables.map((row) => row["name"]), ["PayjoinSession", "PayjoinSessionEvents"]);
  });
}
