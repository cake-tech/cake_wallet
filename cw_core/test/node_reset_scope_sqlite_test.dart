import "package:cw_core/node.dart";
import "package:cw_core/node_list.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

import "coin_control/sqlite_test_harness.dart";

Node _node(String uri,
        {int id = 0,
        WalletType type = WalletType.monero,
        bool isPow = false,
        bool isDefault = false}) =>
    Node(id: id, uri: uri, type: type, isPow: isPow, isDefault: isDefault);

/// A node whose row cannot be inserted, to prove the reset transaction
/// rolls back instead of leaving a half-replaced list.
class _UninsertableNode extends Node {
  _UninsertableNode() : super(uri: 'broken.example.com:18081', type: WalletType.monero);

  @override
  Map<String, dynamic> toMap() => {...super.toMap(), 'noSuchColumn': 1};
}

void main() {
  useSqliteDatabase('node_reset_scope');

  setUp(() async {
    await Node.deleteAll();
    await Node.deleteAllPow();
  });

  test('replaces only the given scope and writes back assigned ids', () async {
    final custom = _node('custom.example.com:18081');
    await custom.save();
    final otherScope = _node('btc.example.com:50002', type: WalletType.bitcoin);
    await otherScope.save();
    final pow = _node('pow.example.com', type: WalletType.nano, isPow: true);
    await pow.save();

    final merged = [
      _node('default.example.com:18081', isDefault: true),
      _node('custom.example.com:18081', id: custom.id),
    ];
    await resetScopeToDefault(type: WalletType.monero, isPow: false, merged: merged);

    final moneroNodes = await Node.getAllForWalletType(WalletType.monero);
    expect(moneroNodes.map((node) => node.uriRaw),
        containsAll(['default.example.com:18081', 'custom.example.com:18081']));
    expect(moneroNodes, hasLength(2));
    // The matched node kept its id; the new default got one assigned.
    expect(merged[1].id, custom.id);
    expect(merged[0].id, isNonZero);
    expect(moneroNodes.map((node) => node.id), contains(merged[0].id));

    // Other scopes are untouched.
    expect((await Node.getAllForWalletType(WalletType.bitcoin)).single.id, otherScope.id);
    expect((await Node.getAllForWalletTypePow(WalletType.nano)).single.id, pow.id);
  });

  test('a failing insert rolls the whole scope back', () async {
    final existing = _node('custom.example.com:18081');
    await existing.save();

    final merged = [
      _node('default.example.com:18081', isDefault: true),
      _UninsertableNode(),
    ];
    await expectLater(
      resetScopeToDefault(type: WalletType.monero, isPow: false, merged: merged),
      throwsA(anything),
    );

    final moneroNodes = await Node.getAllForWalletType(WalletType.monero);
    expect(moneroNodes.single.id, existing.id);
    expect(moneroNodes.single.uriRaw, 'custom.example.com:18081');
  });

  test('empty merged list is rejected without deleting anything', () async {
    final existing = _node('custom.example.com:18081');
    await existing.save();

    await expectLater(
      resetScopeToDefault(type: WalletType.monero, isPow: false, merged: []),
      throwsStateError,
    );
    expect((await Node.getAllForWalletType(WalletType.monero)).single.id, existing.id);
  });
}
