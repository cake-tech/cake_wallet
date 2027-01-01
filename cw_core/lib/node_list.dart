import 'package:flutter/services.dart';
import "package:sqflite/sqflite.dart";
import "package:yaml/yaml.dart";
import 'package:cw_core/db/sqlite.dart';
import 'package:cw_core/node.dart';
import 'package:cw_core/wallet_type.dart';

Future<List<Node>> loadDefaultNodes(WalletType type) async {
  String path;
  switch (type) {
    case WalletType.monero:
      path = 'assets/node_list.yml';
      break;
    case WalletType.bitcoin:
      path = 'assets/bitcoin_electrum_server_list.yml';
      break;
    case WalletType.litecoin:
      path = 'assets/litecoin_electrum_server_list.yml';
      break;
    case WalletType.haven:
      path = 'assets/haven_node_list.yml';
      break;
    // TODO: (refactoring) each wallet would have its path, so `wallet.nodePath` would be decided based on chain id in Evm wallet
    case WalletType.ethereum:
      path = 'assets/ethereum_server_list.yml';
      break;
    case WalletType.nano:
      path = 'assets/nano_node_list.yml';
      break;
    case WalletType.bitcoinCash:
      path = 'assets/bitcoin_cash_electrum_server_list.yml';
      break;
    case WalletType.polygon:
      path = 'assets/polygon_node_list.yml';
      break;
    case WalletType.solana:
      path = 'assets/solana_node_list.yml';
      break;
    case WalletType.tron:
      path = 'assets/tron_node_list.yml';
      break;
    case WalletType.wownero:
      path = 'assets/wownero_node_list.yml';
      break;
    case WalletType.zano:
      path = 'assets/zano_node_list.yml';
      break;
    case WalletType.decred:
      path = 'assets/decred_node_list.yml';
      break;
    case WalletType.dogecoin:
      path = 'assets/dogecoin_electrum_server_list.yml';
      break;
    case WalletType.base:
      path = 'assets/base_node_list.yml';
      break;
    case WalletType.arbitrum:
      path = 'assets/arbitrum_node_list.yml';
      break;
    case WalletType.zcash:
      path = 'assets/zcash_node_list.yml';
      break;
    case WalletType.bsc:
      path = 'assets/bsc_node_list.yml';
      break;
    case WalletType.robinhood:
      path = "assets/robinhood_node_list.yml";
      break;
    case WalletType.banano:
    case WalletType.none:
      path = '';
      break;
  }

  final nodesRaw = await rootBundle.loadString(path);
  final loadedNodes = loadYaml(nodesRaw) as YamlList;
  final nodes = <Node>[];

  for (final raw in loadedNodes) {
    if (raw is Map) {
      final map = Map.from(raw);
      map["isBuiltin"] = 1;
      map["isOfficial"] = ((map["isOfficial"] as bool? ?? false) ? 1 : 0);
      map["isDefault"] = ((map["isDefault"] as bool? ?? false) ? 1 : 0);

      final node = Node.fromMap(Map<String, Object>.from(map));
      node.type = type;
      nodes.add(node);
    }
  }

  return nodes;
}

Future<List<Node>> loadDefaultNanoPowNodes() async {
  final powNodesRaw = await rootBundle.loadString('assets/nano_pow_node_list.yml');
  final loadedPowNodes = loadYaml(powNodesRaw) as YamlList;
  final nodes = <Node>[];

  for (final raw in loadedPowNodes) {
    if (raw is Map) {
      final map = Map.from(raw);
      map["isBuiltin"] = 1;
      map["isOfficial"] = ((map["isOfficial"] as bool? ?? false) ? 1 : 0);
      map["isDefault"] = ((map["isDefault"] as bool? ?? false) ? 1 : 0);
      final node = Node.fromMap(Map<String, Object>.from(map));
      node.isPow = true;
      node.type = WalletType.nano;
      nodes.add(node);
    }
  }

  return nodes;
}

Future<List<Node>> loadAllDefaultNodes() async {
  final moneroNodes = await loadDefaultNodes(WalletType.monero);
  final bitcoinElectrumServerList = await loadDefaultNodes(WalletType.bitcoin);
  final litecoinElectrumServerList = await loadDefaultNodes(WalletType.litecoin);
  final bitcoinCashElectrumServerList = await loadDefaultNodes(WalletType.bitcoinCash);
  final havenNodes = await loadDefaultNodes(WalletType.haven);
  final ethereumNodes = await loadDefaultNodes(WalletType.ethereum);
  final nanoNodes = await loadDefaultNodes(WalletType.nano);
  final polygonNodes = await loadDefaultNodes(WalletType.polygon);
  final solanaNodes = await loadDefaultNodes(WalletType.solana);
  final tronNodes = await loadDefaultNodes(WalletType.tron);
  final decredNodes = await loadDefaultNodes(WalletType.decred);
  final zanoNodes = await loadDefaultNodes(WalletType.zano);
  final dogecoinElectrumServerList = await loadDefaultNodes(WalletType.dogecoin);
  final baseNodes = await loadDefaultNodes(WalletType.base);
  final arbitrumNodes = await loadDefaultNodes(WalletType.arbitrum);
  final zcashNodes = await loadDefaultNodes(WalletType.zcash);
  final bscNodes = await loadDefaultNodes(WalletType.bsc);
  final robinhoodNodes = await loadDefaultNodes(WalletType.robinhood);

  return moneroNodes +
      bitcoinElectrumServerList +
      litecoinElectrumServerList +
      havenNodes +
      ethereumNodes +
      bitcoinCashElectrumServerList +
      nanoNodes +
      polygonNodes +
      solanaNodes +
      tronNodes +
      zanoNodes +
      decredNodes +
      dogecoinElectrumServerList +
      baseNodes +
      arbitrumNodes +
      zcashNodes +
      bscNodes +
      robinhoodNodes;
}

// Global reset of every non-PoW node list. This is only used by the
// settings migration; the user-facing reset is scoped, see
// [resetScopeToDefault].
Future<void> resetToDefault() async {
  final nodes = await loadAllDefaultNodes();

  final currentNodes = await Node.getAll();

  // after reset, nodes should retain the id to correspond with the ones in shared prefs.
  // alternative would be nuking the shared prefs on reset
  for (final node in nodes) {
    try {
      final curr = currentNodes.firstWhere(
        (item) => item.uri == node.uri && item.typeRaw == node.typeRaw,
      );
      node.id = curr.id;
    } catch (e) {}
  }

  await Node.deleteAll();
  for (final node in nodes) {
    await node.save();
  }
}

Future<Node> getDefaultNodeFromFiles(WalletType type, {bool isPow = false}) async {
  final nodes = isPow ? await loadDefaultNanoPowNodes() : await loadDefaultNodes(type);
  try {
    return nodes.firstWhere((item) => item.isDefault);
  } catch (e) {
    // ideally the yamls would always have a default, but this is better than nothing
    return nodes.first;
  }
}

/// The wallet type proof-of-work nodes are stored and selected under.
/// Banano shares the Nano proof-of-work list: its nodes are stored with
/// type nano, the current-node preference is the Nano one, and the
/// in-memory selection lives under [WalletType.nano]. Every PoW lookup,
/// selection and list reload must canonicalize through here, or a Banano
/// page reads an empty list and a stale selection the reset never updates.
WalletType powNodeWalletType(WalletType type) =>
    type == WalletType.banano ? WalletType.nano : type;

String _resetNodeKey(Node node) =>
    '${node.typeRaw}|${node.isPow}|${node.uriRaw}|${node.path ?? ''}';

/// Validates a built-in node list before a scoped reset replaces the stored
/// list with it. Throws [StateError] without mutating anything when the list
/// is empty, contains duplicates, or does not have exactly one default.
void validateResetDefaults(List<Node> defaults) {
  if (defaults.isEmpty) {
    throw StateError('Cannot reset nodes: built-in node list is empty');
  }
  final seen = <String>{};
  for (final node in defaults) {
    if (!seen.add(_resetNodeKey(node))) {
      throw StateError('Cannot reset nodes: duplicate built-in node ${node.uriRaw}');
    }
  }
  final defaultCount = defaults.where((node) => node.isDefault).length;
  if (defaultCount != 1) {
    throw StateError(
        'Cannot reset nodes: expected exactly one default node, found $defaultCount');
  }
}

/// Merges [defaults] with the currently stored [existing] nodes for a scoped
/// reset. A default that matches a stored node on
/// (typeRaw, isPow, uriRaw, path) keeps that node's id, so the stored
/// current-node preference keeps pointing at it, and keeps its SOCKS proxy.
/// Saved usernames/passwords are deliberately not carried over; the reset
/// dialog tells the user they will be cleared.
List<Node> mergeResetDefaults({required List<Node> defaults, required List<Node> existing}) {
  for (final node in defaults) {
    final match = existing.where((item) => _resetNodeKey(item) == _resetNodeKey(node)).firstOrNull;
    if (match != null) {
      node.id = match.id;
      node.socksProxyAddress = match.socksProxyAddress;
    }
    node.login = null;
    node.password = null;
  }
  return defaults;
}

/// Replaces every stored node of one scope ([type] + [isPow]) with [merged]
/// in a single transaction, so a failure mid-way leaves the previous list
/// untouched. Nodes of other scopes are not affected. The ids assigned by
/// the database are written back to the [merged] nodes.
///
/// Stored nodes whose uri is in [preserveUris] survive the replacement
/// (unless [merged] contains that uri, in which case the merged node wins):
/// the Bitcoin testnet node shares the bitcoin scope, so a mainnet reset
/// must not delete it.
Future<void> resetScopeToDefault(
    {required WalletType type,
    required bool isPow,
    required List<Node> merged,
    List<String> preserveUris = const []}) async {
  if (merged.isEmpty) {
    throw StateError('Cannot reset nodes: no default nodes for $type (isPow: $isPow)');
  }
  final mergedUris = merged.map((node) => node.uriRaw).toSet();
  final preserved = preserveUris.where((uri) => !mergedUris.contains(uri)).toList();
  await db!.transaction((txn) async {
    final where = StringBuffer('typeRaw = ? AND isPow = ?');
    final whereArgs = <Object?>[serializeToInt(type), isPow ? 1 : 0];
    if (preserved.isNotEmpty) {
      where.write(' AND uri NOT IN (${List.filled(preserved.length, '?').join(', ')})');
      whereArgs.addAll(preserved);
    }
    await txn.delete(Node.tableName, where: where.toString(), whereArgs: whereArgs);
    // Insert nodes with a preserved id first: an id-less insert lets SQLite
    // pick the next rowid, which can be exactly a preserved id that has not
    // been reinserted yet, and the later insert would then replace (lose)
    // the id-less node. Abort on any remaining conflict instead of silently
    // replacing a row.
    final ordered = [
      ...merged.where((node) => node.id != 0),
      ...merged.where((node) => node.id == 0),
    ];
    for (final node in ordered) {
      final map = node.toMap();
      if (map[Node.selfIdColumn] == 0) {
        map[Node.selfIdColumn] = null;
      }
      node.id =
          await txn.insert(Node.tableName, map, conflictAlgorithm: ConflictAlgorithm.abort);
    }
  });
}
