import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cake_wallet/view_model/node_list/node_reset.dart';
import 'package:cw_core/node.dart';
import 'package:cw_core/node_list.dart' show powNodeWalletType;
import 'package:cw_core/wallet_type.dart';
import 'package:flutter_test/flutter_test.dart';

Node _node(String uri,
        {int id = 0,
        WalletType type = WalletType.polygon,
        bool isDefault = false,
        String? socksProxyAddress}) =>
    Node(
        id: id,
        uri: uri,
        type: type,
        isDefault: isDefault,
        socksProxyAddress: socksProxyAddress);

void main() {
  group('NodeResetter', () {
    test('chain change during preload aborts without mutating anything', () async {
      final resetter = NodeResetter();
      final preload = Completer<List<Node>>();
      var scopeIsCurrent = true;
      var replaceCalls = 0;
      var setCurrentCalls = 0;

      final future = resetter.reset(
        scope: const NodeResetScope(type: WalletType.polygon, isPow: false),
        current: _node('custom.example.com'),
        scopeStillCurrent: () => scopeIsCurrent,
        loadDefaults: () => preload.future,
        loadExisting: () async => [_node('custom.example.com', id: 1)],
        replaceScope: (_) async => replaceCalls++,
        setCurrent: (_) async => setCurrentCalls++,
      );

      // The user switches from Polygon to Ethereum while defaults load.
      scopeIsCurrent = false;
      preload.complete([_node('polygon-rpc.example.com', isDefault: true)]);

      await expectLater(future, throwsStateError);
      expect(replaceCalls, 0);
      expect(setCurrentCalls, 0);
      expect(resetter.isResetting, isFalse);
    });

    test('double reset runs only once', () async {
      final resetter = NodeResetter();
      final preload = Completer<List<Node>>();
      var loadCalls = 0;
      var replaceCalls = 0;

      Future<Node?> run() => resetter.reset(
            scope: const NodeResetScope(type: WalletType.polygon, isPow: false),
            current: null,
            scopeStillCurrent: () => true,
            loadDefaults: () {
              loadCalls++;
              return preload.future;
            },
            loadExisting: () async => [],
            replaceScope: (_) async => replaceCalls++,
            setCurrent: (_) async {},
          );

      final first = run();
      final second = run();
      preload.complete([_node('polygon-rpc.example.com', isDefault: true)]);

      expect(await second, isNull);
      expect((await first)?.uriRaw, 'polygon-rpc.example.com');
      expect(loadCalls, 1);
      expect(replaceCalls, 1);
    });

    test('invalid defaults abort before any mutation', () async {
      final resetter = NodeResetter();
      var replaceCalls = 0;

      await expectLater(
        resetter.reset(
          scope: const NodeResetScope(type: WalletType.polygon, isPow: false),
          current: null,
          scopeStillCurrent: () => true,
          // No default node in the built-in list.
          loadDefaults: () async => [_node('polygon-rpc.example.com')],
          loadExisting: () async => [],
          replaceScope: (_) async => replaceCalls++,
          setCurrent: (_) async {},
        ),
        throwsStateError,
      );
      expect(replaceCalls, 0);
    });

    test('testnet wallet selects the testnet node, never the mainnet default', () async {
      final resetter = NodeResetter();
      List<Node>? replaced;
      Node? selected;

      final result = await resetter.reset(
        scope: const NodeResetScope(type: WalletType.bitcoin, isPow: false, isTestnet: true),
        current: _node('my-testnet.example.com:50002', type: WalletType.bitcoin),
        scopeStillCurrent: () => true,
        loadDefaults: () async => [
          _node('electrum.cakewallet.com:50002', type: WalletType.bitcoin, isDefault: true),
        ],
        loadExisting: () async => [],
        replaceScope: (merged) async => replaced = merged,
        setCurrent: (node) async => selected = node,
        testnetNodeUri: 'electrs.cakewallet.com:50002',
      );

      expect(result?.uriRaw, 'electrs.cakewallet.com:50002');
      expect(selected?.uriRaw, 'electrs.cakewallet.com:50002');
      expect(replaced!.map((node) => node.uriRaw), contains('electrs.cakewallet.com:50002'));
    });

    test('selected default inherits the current node proxy when it has none', () async {
      final resetter = NodeResetter();
      Node? selected;

      await resetter.reset(
        scope: const NodeResetScope(type: WalletType.monero, isPow: false),
        current: _node('abc123.onion:18081',
            type: WalletType.monero, socksProxyAddress: '127.0.0.1:9050'),
        scopeStillCurrent: () => true,
        loadDefaults: () async =>
            [_node('node.example.com:18081', type: WalletType.monero, isDefault: true)],
        loadExisting: () async => [],
        replaceScope: (_) async {},
        setCurrent: (node) async => selected = node,
      );

      expect(selected?.socksProxyAddress, '127.0.0.1:9050');
    });
  });

  group('resolveNodeResetScope', () {
    test('Banano proof-of-work resolves to the Nano PoW scope', () {
      final scope = resolveNodeResetScope(walletType: WalletType.banano, isPow: true);
      expect(scope, const NodeResetScope(type: WalletType.nano, isPow: true));
    });

    test('Banano and none regular nodes have no resettable scope', () {
      expect(resolveNodeResetScope(walletType: WalletType.banano, isPow: false), isNull);
      expect(resolveNodeResetScope(walletType: WalletType.none, isPow: false), isNull);
    });

    test('unknown EVM chain has no scope, known chain uses its node type', () {
      expect(
        resolveNodeResetScope(
            walletType: WalletType.ethereum, isPow: false, isEvmWallet: true),
        isNull,
      );
      expect(
        resolveNodeResetScope(
            walletType: WalletType.ethereum,
            isPow: false,
            isEvmWallet: true,
            evmNodeWalletType: WalletType.polygon),
        const NodeResetScope(type: WalletType.polygon, isPow: false),
      );
    });

    test('Banano proof-of-work canonicalizes to Nano for list and selection', () {
      // Stored PoW nodes, the preference and powNodes all live under Nano;
      // a Banano page must read/write that same key, not banano.
      expect(powNodeWalletType(WalletType.banano), WalletType.nano);
      expect(powNodeWalletType(WalletType.nano), WalletType.nano);
      expect(powNodeWalletType(WalletType.monero), WalletType.monero);
    });

    test('testnet flag only applies to Bitcoin regular nodes', () {
      expect(
        resolveNodeResetScope(walletType: WalletType.bitcoin, isPow: false, isTestnet: true),
        const NodeResetScope(type: WalletType.bitcoin, isPow: false, isTestnet: true),
      );
      expect(
        resolveNodeResetScope(walletType: WalletType.monero, isPow: false, isTestnet: true),
        const NodeResetScope(type: WalletType.monero, isPow: false),
      );
    });
  });

  test('reset dialog strings exist in every locale', () {
    final arbFiles = Directory('res/values')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.arb'))
        .toList();
    expect(arbFiles, isNotEmpty);
    for (final file in arbFiles) {
      final strings = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(strings, contains('node_reset_scope_message'), reason: file.path);
      expect(strings, contains('node_reset_failed'), reason: file.path);
      expect(strings['node_reset_scope_message'], contains(r'${network}'), reason: file.path);
    }
  });
}
