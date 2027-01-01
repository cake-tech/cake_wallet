import "dart:io";

import "package:cw_core/db/sqlite_debug.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/root_dir.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/foundation.dart";
import "package:path/path.dart" as p;
import "package:sqflite_common_ffi/sqflite_ffi.dart";
import "package:cw_core/db/sqlite_debug.dart";
import "package:cw_core/db/trade_migration.dart";
import "package:cw_core/root_dir.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter/foundation.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";
import "package:path/path.dart" as p;

Database? db;

Future<void> _addColumnIfNotExists(
    Database db, {
      required String table,
      required String column,
      required String definition,
    }) async {
  final result = await db.rawQuery("PRAGMA table_info($table)");
  final columnExists = result.any((row) => row["name"] == column);

  if (!columnExists) {
    await db.execute(
      "ALTER TABLE $table ADD COLUMN $column $definition;",
    );
  }
}

Future<File> sqliteDebugMarkerFile() async {
  final appDir = await getAppDir();
  final dbDebugMarker = p.join(appDir.path, ".sqlite_db_debug");
  return File(dbDebugMarker);
}

class DebugMarkerException extends CakeException {
  const DebugMarkerException() : super("Debug marker is present");
}

Future<void> initDb({String? pathOverride}) async {
  if (!kDebugMode && !kProfileMode) {
    await _initDb(pathOverride: pathOverride);
    return;
  }
  final dbDebugMarker = await sqliteDebugMarkerFile();
  try {
    if (dbDebugMarker.existsSync()) {
      throw const DebugMarkerException();
    }
    await _initDb(pathOverride: pathOverride);
  } catch (e, s) {
    await handleSqliteError(e, s);
  }
}

Future<void> _initDb({String? pathOverride}) async {
  if (Platform.isLinux || Platform.isWindows) {
    databaseFactory = databaseFactoryFfi;
  }

  // getAppDir is predictable on all platforms and ensures the db gets included in backups.
  final dbFileOld = File("${await getDatabasesPath()}/cake.db");
  final dbFile = File("${(await getAppDir()).path}/cake.db");

  if (Platform.isAndroid && dbFileOld.existsSync() && dbFileOld.path != dbFile.path) {
    final copied = dbFileOld.copySync(dbFile.path);
    if (copied.existsSync()) {
      dbFileOld.deleteSync();
    }
  }
  await db?.close();
  db = await openDatabase(
    dbFile.path,
    version: 19,
    onUpgrade: (db, oldVersion, newVersion) async {
      printV("migrating: $oldVersion, $newVersion");
      if (oldVersion <= 1) {
        await db.execute("""
DELETE FROM WalletInfo
WHERE walletInfoId NOT IN (
    SELECT MIN(walletInfoId)
    FROM WalletInfo
    GROUP BY id
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_walletinfo_id_unique
ON WalletInfo (id);
""");
      }
      if (oldVersion <= 2) {
        await db.execute('''
CREATE TABLE IF NOT EXISTS BalanceCardStyleSettings (
  walletInfoId INTEGER,
  accountIndex INTEGER DEFAULT -1,
  gradientIndex INTEGER DEFAULT -1,
  useSpecialDesign BOOLEAN DEFAULT FALSE,
  backgroundImagePath TEXT DEFAULT "",
  PRIMARY KEY (walletInfoId, accountIndex),
  FOREIGN KEY (walletInfoId) REFERENCES WalletInfo(walletInfoId)
);
''');
        await _addColumnIfNotExists(
          db,
          table: "WalletInfo",
          column: "receiveInfoboxDismissed",
          definition: "BOOLEAN DEFAULT FALSE",
        );

        await _addColumnIfNotExists(
          db,
          table: 'BalanceCardStyleSettings',
          column: 'cardOrder',
          definition: 'INTEGER DEFAULT 0',
        );
      }
      if (oldVersion <= 3) {
        await _addColumnIfNotExists(db,
            table: "WalletInfo", column: "showCombinedBalance", definition: "BOOLEAN DEFAULT TRUE");
        // null - primary token (eth, sol etc)
        // not null - address of fav token
        // if address doesn't correspond to a valid token, fallback to primary token
        await _addColumnIfNotExists(db,
            table: "WalletInfo", column: "favoriteTokenAddress", definition: "TEXT DEFAULT NULL");
      }

      if (oldVersion <= 4) {
        await _createBridgeTransferTable(db);
      }

      if (oldVersion <= 5) {
        await _createOldTradeTable(db);
      }
      if (oldVersion <= 6) {
        await _addColumnIfNotExists(
          db,
          table: 'Trade',
          column: 'toAddressExtraId',
          definition: 'TEXT',
        );
      }
      if (oldVersion <= 7) {
        await _createNodeTable(db);
      }
      if (oldVersion <= 8) {
        await _addColumnIfNotExists(
          db,
          table: 'BalanceCardStyleSettings',
          column: 'iconStyleIndex',
          definition: 'INTEGER DEFAULT 0',
        );
        await _addColumnIfNotExists(
          db,
          table: 'BalanceCardStyleSettings',
          column: 'isGradientOnly',
          definition: 'BOOLEAN DEFAULT FALSE',
        );
      }
      if (oldVersion <= 9) {
        await _createErc20TokenTable(db);
        await _createSplTokenTable(db);
        await _createTronTokenTable(db);
      }
      if (oldVersion <= 10) {
        await _createImportedNFTTable(db);
      }
      if (oldVersion <= 11) {
        await _addColumnIfNotExists(
          db,
          table: "WalletInfo",
          column: "showSeedBackupReminder",
          definition: "BOOLEAN DEFAULT FALSE",
        );
      }
      if (oldVersion <= 12) {
        await _createChartsTables(db);
      }

      if (oldVersion <= 13) {
        await _createWalletInfoAccountTable(db);
        await _addColumnIfNotExists(
          db,
          table: "WalletInfo",
          column: "accountDiscoveryLimit",
          definition: "INTEGER DEFAULT NULL",
        );
        await _addColumnIfNotExists(
          db,
          table: "WalletInfo",
          column: "isMultiAccountsEnabled",
          definition: "INTEGER DEFAULT NULL",
        );
        await _addColumnIfNotExists(
          db,
          table: "WalletInfo",
          column: "currentAccountIndex",
          definition: "INTEGER NOT NULL DEFAULT 0",
        );

        await _migrateBitcoinCardStylesForAccounts(db);
      }
      if(oldVersion <= 14) {
        await _addColumnIfNotExists(
          db,
          table: "BalanceCardStyleSettings",
          column: "hidden",
          definition: "BOOLEAN DEFAULT FALSE",
        );
      }
      if(oldVersion <= 15) {
        await migrateTradeTableToNewSchema(db);
      }
      if (oldVersion <= 16) {
        await _createPayjoinTables(db);
      }

      if (oldVersion <= 17) {
        await _createCoinControlTables(db);
      }

      if (oldVersion <= 18) {
        await _createBitcoinCashTokenTable(db);
      }
    },
    onCreate: (Database db, int version) async {
      await db.execute('''
CREATE TABLE WalletInfo (
	walletInfoId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
	id TEXT NOT NULL,
	name TEXT NOT NULL,
	"type" INTEGER NOT NULL,
	isRecovery INTEGER DEFAULT (0) NOT NULL,
  walletInfoDerivationInfoId INTEGER NOT NULL,
	restoreHeight INTEGER DEFAULT (0) NOT NULL,
  "timestamp" INTEGER DEFAULT (0) NOT NULL,
  dirPath TEXT NOT NULL,
  "path" TEXT NOT NULL,
  address TEXT NOT NULL,
  yatEid TEXT,
  yatLastUsedAddressRaw TEXT,
  showIntroCakePayCard INTEGER DEFAULT (1),
  addressPageType TEXT,
  network TEXT,
  hardwareWalletType INTEGER,
  parentAddress TEXT,
  hashedWalletIdentifier TEXT,
  isNonSeedWallet INTEGER DEFAULT (0) NOT NULL,
  sortOrder INTEGER DEFAULT (0) NOT NULL,
  currentAccountIndex INTEGER NOT NULL DEFAULT 0,
  receiveInfoboxDismissed BOOLEAN DEFAULT FALSE,
  showCombinedBalance BOOLEAN DEFAULT TRUE,
  favoriteTokenAddress TEXT DEFAULT NULL,
  accountDiscoveryLimit INTEGER DEFAULT NULL,
  isMultiAccountsEnabled INTEGER DEFAULT NULL,
  showSeedBackupReminder BOOLEAN DEFAULT FALSE
);
''');

      await db.execute("""
CREATE TABLE WalletInfoDerivationInfo (
	walletInfoDerivationInfoId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
	address TEXT NOT NULL,
	balance TEXT NOT NULL,
	transactionsCount INTEGER DEFAULT (0) NOT NULL,
	derivationType INTEGER NOT NULL,
	derivationPath TEXT,
	scriptType TEXT,
	description TEXT
);
""");

      await db.execute('''
CREATE TABLE WalletInfoAddress (
	walletInfoAddressId INTEGER PRIMARY KEY AUTOINCREMENT,
	walletInfoId INTEGER,
	"type" INTEGER NOT NULL,
	address TEXT NOT NULL,
	CONSTRAINT WalletInfoAddress_WalletInfo_FK FOREIGN KEY (walletInfoId) REFERENCES WalletInfo(walletInfoId)
);
''');

      await db.execute("""
CREATE TABLE WalletInfoAddressInfo (
	walletInfoAddressInfoId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
	walletInfoId INTEGER NOT NULL,
	mapKey INTEGER NOT NULL,
	mapValueAccountIndex INTEGER NOT NULL,
	mapValueAddress TEXT NOT NULL,
	mapValueLabel TEXT NOT NULL,
	CONSTRAINT WalletInfoAddressInfo_WalletInfo_FK FOREIGN KEY (walletInfoId) REFERENCES WalletInfo(walletInfoId)
);
""");

      await db.execute('''
CREATE TABLE "WalletInfoAddressMap" (
	walletInfoAddressMapId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
	walletInfoId INTEGER NOT NULL,
	addressKey TEXT NOT NULL,
	addressValue TEXT NOT NULL,
	CONSTRAINT WalletInfoAddress_WalletInfo_FK FOREIGN KEY (walletInfoId) REFERENCES WalletInfo(walletInfoId)
);
        ''');
      await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_walletinfo_id_unique
ON WalletInfo (id);
""");
      await db.execute('''
CREATE TABLE BalanceCardStyleSettings (
  walletInfoId INTEGER,
  accountIndex INTEGER DEFAULT -1,
  gradientIndex INTEGER DEFAULT -1,
  useSpecialDesign BOOLEAN DEFAULT FALSE,
  backgroundImagePath TEXT DEFAULT "",
  iconStyleIndex INTEGER DEFAULT 0,
  isGradientOnly BOOLEAN DEFAULT FALSE,
  cardOrder INTEGER DEFAULT 0,
  hidden BOOLEAN DEFAULT FALSE,
  PRIMARY KEY (walletInfoId, accountIndex),
  FOREIGN KEY (walletInfoId) REFERENCES WalletInfo(walletInfoId)
);
        ''');
      await _createBridgeTransferTable(db);
      await _createNodeTable(db);
      await createTradeTable(db);
      await _createChartsTables(db);
      await _createErc20TokenTable(db);
      await _createSplTokenTable(db);
      await _createTronTokenTable(db);
      await _createBitcoinCashTokenTable(db);
      await _createImportedNFTTable(db);
      await _createWalletInfoAccountTable(db);
      await _createPayjoinTables(db);
    await _createCoinControlTables(db);

    },
  );
}

Future<void> _createPayjoinTables(Database db) async {
  await db.execute("""
  CREATE TABLE IF NOT EXISTS PayjoinSession (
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
    recipientAddress TEXT,
    contributedInputs TEXT,
    contributedAt INTEGER,
    originalTxId TEXT
  );
  """);
  await _addColumnIfNotExists(
    db,
    table: "PayjoinSession",
    column: "contributedInputs",
    definition: "TEXT",
  );
  await _addColumnIfNotExists(
    db,
    table: "PayjoinSession",
    column: "contributedAt",
    definition: "INTEGER",
  );
  await _addColumnIfNotExists(
    db,
    table: "PayjoinSession",
    column: "originalTxId",
    definition: "TEXT",
  );
  await db.execute("""
  CREATE INDEX IF NOT EXISTS idx_payjoinsession_wallet
  ON PayjoinSession (walletId);
  """);
  await db.execute("""
  CREATE INDEX IF NOT EXISTS idx_payjoinsession_txid
  ON PayjoinSession (txId);
  """);
  await db.execute("""
  CREATE INDEX IF NOT EXISTS idx_payjoinsession_originaltxid
  ON PayjoinSession (originalTxId);
  """);
  await db.execute("""
  CREATE TABLE IF NOT EXISTS PayjoinSessionEvents (
    sessionKey TEXT NOT NULL,
    seq INTEGER NOT NULL,
    event TEXT NOT NULL,
    PRIMARY KEY (sessionKey, seq)
  );
  """);
}

Future<void> _createChartsTables(Database db) async {
  await db.execute("""
CREATE TABLE PriceData (
  fromCurrency TEXT NOT NULL,
  toCurrency TEXT NOT NULL,
  timestamp INTEGER NOT NULL,
  price TEXT NOT NULL,
  PRIMARY KEY (fromCurrency, toCurrency, timestamp)
);
""");
  await db.execute("""
CREATE TABLE ChartsAssets (
  asset TEXT PRIMARY KEY,
  isFavorite BOOLEAN DEFAULT FALSE
);
        """);
}

Future<void> _createCoinControlTables(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS FrozenCoin (
  walletInfoId INTEGER NOT NULL,
  id TEXT NOT NULL,
  frozen INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (walletInfoId, id)
);
""");
  await db.execute("""
CREATE TABLE IF NOT EXISTS CoinNote (
  walletInfoId INTEGER NOT NULL,
  id TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (walletInfoId, id)
);
""");
}

Future<void> _createOldTradeTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS Trade (
  tradeId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  id TEXT NOT NULL,
  providerRaw INTEGER NOT NULL DEFAULT 0,
  fromTitle TEXT,
  fromName TEXT,
  fromTag TEXT,
  fromFullName TEXT,
  fromDecimals INTEGER,
  fromRaw INTEGER,
  fromIconPath TEXT,
  fromFlatIconPath TEXT,
  fromChainIconPath TEXT,
  toTitle TEXT,
  toName TEXT,
  toTag TEXT,
  toFullName TEXT,
  toDecimals INTEGER,
  toRaw INTEGER,
  toIconPath TEXT,
  toFlatIconPath TEXT,
  toChainIconPath TEXT,
  stateRaw TEXT NOT NULL DEFAULT '',
  createdAt INTEGER,
  expiredAt INTEGER,
  amount TEXT NOT NULL DEFAULT '',
  receiveAmount TEXT,
  inputAddress TEXT,
  extraId TEXT,
  outputTransaction TEXT,
  refundAddress TEXT,
  walletId TEXT,
  payoutAddress TEXT,
  toAddressExtraId TEXT,
  password TEXT,
  providerId TEXT,
  providerName TEXT,
  fromWalletAddress TEXT,
  memo TEXT,
  txId TEXT,
  isRefund INTEGER DEFAULT 0,
  isSendAll INTEGER DEFAULT 0,
  router TEXT,
  needToRegisterInSwapXyz INTEGER DEFAULT 0,
  sourceTokenAddress TEXT,
  sourceTokenDecimals INTEGER,
  routerData TEXT,
  routerValue TEXT,
  routerChainId INTEGER,
  sourceTokenAmountRaw TEXT,
  requiresTokenApproval INTEGER DEFAULT 0,
  chainId INTEGER,
  fee REAL
);
""");
  await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_trade_id_unique
ON Trade (id);
""");
}


Future<void> createTradeTable(Database db) async {
  await db.execute("""
CREATE TABLE Trade (
    tradeId TEXT PRIMARY KEY NOT NULL,
    provider INTEGER, 
    state TEXT,
    accountIndex INTEGER,
    depositAmount TEXT,
    payoutAmount TEXT,
    fundingAddress TEXT,
    refundAddress TEXT,
    payoutAddress TEXT,
    createdAt INTEGER,
    expiredAt INTEGER,
    extraId TEXT,
    outputTransaction TEXT,
    walletId TEXT,
    toAddressExtraId TEXT,
    password TEXT,
    providerId TEXT,
    providerName TEXT,
    memo TEXT,
    txId TEXT,
    isRefund INTEGER,
    chainId INTEGER,
    fromWalletAddress TEXT
);
""");
}

Future<void> _createWalletInfoAccountTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS WalletInfoAccount (
  walletInfoId INTEGER NOT NULL,
  accountIndex INTEGER NOT NULL,
  label TEXT NOT NULL,
  PRIMARY KEY (walletInfoId, accountIndex),
  CONSTRAINT WalletInfoAccount_WalletInfo_FK FOREIGN KEY (walletInfoId) REFERENCES WalletInfo(walletInfoId)
);
""");

  await db.execute("""
CREATE INDEX IF NOT EXISTS idx_walletinfoaccount_walletinfoid
ON WalletInfoAccount(walletInfoId);
""");
}


Future<void> _migrateBitcoinCardStylesForAccounts(Database db) async {
  const bitcoinWallets = 'SELECT walletInfoId FROM WalletInfo WHERE "type" = ?';
  final btc = WalletType.bitcoin.index;

  // Lightning: 0 -> -2 (first, so accountIndex 0 is free for the Bitcoin card)
  await db.rawUpdate(
    "UPDATE OR REPLACE BalanceCardStyleSettings SET accountIndex = -2 "
        "WHERE accountIndex = 0 AND walletInfoId IN ($bitcoinWallets)",
    [btc],
  );

  // Bitcoin: -1 -> 0 (primary account, first in order)
  await db.rawUpdate(
    "UPDATE OR REPLACE BalanceCardStyleSettings SET accountIndex = 0, cardOrder = 0 "
        "WHERE accountIndex = -1 AND walletInfoId IN ($bitcoinWallets)",
    [btc],
  );
}

Future<Map<String, dynamic>> dumpDb() async {
  try {
    return await _dumpDb();
  } catch (e) {
    return {
      "error": e.toString(),
      "stackTrace": StackTrace.current.toString(),
    };
  }
}

Future<List<String>> _getTableNames(Database db) async {
  final tableNames = await db.rawQuery('SELECT name FROM sqlite_master WHERE type = "table"');
  return tableNames.map((e) => e["name"].toString()).toList();
}

Future<Map<String, dynamic>> _dumpDb() async {
  final tableNames = await _getTableNames(db!);
  final ret = <String, dynamic>{};
  for (final tableName in tableNames) {
    ret[tableName] = await db!.query(tableName);
  }
  return ret;
}

Future<Map<String, dynamic>> dumpCustomDb(String path) async {
  final db = await openDatabase(path);
  final tableNames = await _getTableNames(db);
  final ret = <String, dynamic>{};
  for (final tableName in tableNames) {
    ret[tableName] = await db.query(tableName);
  }
  return ret;
}

Future<void> _createBridgeTransferTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS BridgeTransfer (
  id TEXT NOT NULL PRIMARY KEY,
  wallet_id TEXT NOT NULL,
  source_chain_id INTEGER NOT NULL,
  destination_chain_id INTEGER NOT NULL,
  token_symbol TEXT NOT NULL,
  token_contract TEXT NOT NULL,
  amount TEXT NOT NULL,
  recipient_address TEXT NOT NULL,
  source_tx_hash TEXT NOT NULL,
  status TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER,
  confirmed_at INTEGER,
  amount_raw TEXT,
  error_message TEXT,
  status_message TEXT
);
""");
  await db.execute("""
CREATE INDEX IF NOT EXISTS idx_bridgetransfer_wallet_id
ON BridgeTransfer(wallet_id);
""");
}

Future<void> _createErc20TokenTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS Erc20Token (
  Erc20TokenId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  walletName TEXT NOT NULL,
  chainId INTEGER NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  symbol TEXT NOT NULL DEFAULT '',
  contractAddress TEXT NOT NULL,
  decimal INTEGER NOT NULL DEFAULT 0,
  enabled INTEGER NOT NULL DEFAULT 1,
  iconPath TEXT,
  tag TEXT,
  isPotentialScam INTEGER NOT NULL DEFAULT 0
);
""");
  await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_erc20token_wallet_chain_contract
ON Erc20Token (walletName, chainId, contractAddress);
""");
}

Future<void> _createSplTokenTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS SPLToken (
  SPLTokenId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  walletName TEXT NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  symbol TEXT NOT NULL DEFAULT '',
  mintAddress TEXT NOT NULL,
  decimal INTEGER NOT NULL DEFAULT 0,
  mint TEXT NOT NULL DEFAULT '',
  enabled INTEGER NOT NULL DEFAULT 1,
  iconPath TEXT,
  tag TEXT,
  isPotentialScam INTEGER NOT NULL DEFAULT 0
);
""");
  await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_spltoken_wallet_mint
ON SPLToken (walletName, mintAddress);
""");
}

Future<void> _createImportedNFTTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS ImportedNFT (
  ImportedNFTId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  walletName TEXT NOT NULL,
  chain TEXT NOT NULL,
  identifier TEXT NOT NULL,
  name TEXT,
  symbol TEXT,
  description TEXT,
  imageUrl TEXT,
  isOwned INTEGER
);
""");
  await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_importednft_wallet_chain_identifier
ON ImportedNFT (walletName, chain, identifier);
""");
}

Future<void> _createTronTokenTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS TronToken (
  TronTokenId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  walletName TEXT NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  symbol TEXT NOT NULL DEFAULT '',
  contractAddress TEXT NOT NULL,
  decimal INTEGER NOT NULL DEFAULT 0,
  enabled INTEGER NOT NULL DEFAULT 1,
  iconPath TEXT,
  tag TEXT,
  isPotentialScam INTEGER NOT NULL DEFAULT 0
);
""");
  await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_trontoken_wallet_contract
ON TronToken (walletName, contractAddress);
""");
}

Future<void> _createBitcoinCashTokenTable(Database db) async {
  await db.execute("""
CREATE TABLE IF NOT EXISTS BitcoinCashToken (
  BitcoinCashTokenId INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
  walletName TEXT NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  symbol TEXT NOT NULL DEFAULT '',
  category TEXT NOT NULL,
  decimal INTEGER NOT NULL DEFAULT 0,
  enabled INTEGER NOT NULL DEFAULT 1,
  iconPath TEXT,
  tag TEXT,
  isPotentialScam INTEGER NOT NULL DEFAULT 0
);
""");
  await db.execute("""
CREATE UNIQUE INDEX IF NOT EXISTS idx_bitcoincashtoken_wallet_category
ON BitcoinCashToken (walletName, category);
""");
}

Future<void> _createNodeTable(Database db) async {
  await db.execute("""
CREATE TABLE Node (
NodeId INTEGER PRIMARY KEY,
uri TEXT NOT NULL,
path TEXT,
login TEXT,
label TEXT,
password TEXT,
isPow INTEGER NOT NULL,
useSSL INTEGER,
typeRaw INTEGER NOT NULL,
trusted INTEGER NOT NULL,
socksProxyAddress TEXT,
isEnabledForAutoSwitching BOOLEAN DEFAULT FALSE,
isOfficial BOOLEAN DEFAULT FALSE,
isBuiltin BOOLEAN DEFAULT FALSE,
isDefault BOOLEAN DEFAULT FALSE
);
        """);
}
