import "package:cw_core/node.dart";
import "package:cw_core/node_list.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

Node _node(
  String uri, {
  int id = 0,
  WalletType type = WalletType.monero,
  bool isPow = false,
  bool isDefault = false,
  String path = '',
  String? login,
  String? password,
  String? socksProxyAddress,
}) =>
    Node(
      id: id,
      uri: uri,
      type: type,
      isPow: isPow,
      isDefault: isDefault,
      path: path,
      login: login,
      password: password,
      socksProxyAddress: socksProxyAddress,
    );

void main() {
  group('mergeResetDefaults', () {
    test('matching node keeps only id and SOCKS proxy, credentials are cleared', () {
      final defaults = [
        _node('node.example.com:18081', isDefault: true),
        _node('other.example.com:18081'),
      ];
      final existing = [
        _node('node.example.com:18081',
            id: 7, login: 'user', password: 'secret', socksProxyAddress: '127.0.0.1:9050'),
        _node('custom.example.com:18081', id: 8, login: 'user', password: 'secret'),
      ];

      final merged = mergeResetDefaults(defaults: defaults, existing: existing);

      expect(merged, hasLength(2));
      expect(merged[0].id, 7);
      expect(merged[0].socksProxyAddress, '127.0.0.1:9050');
      expect(merged[0].login, isNull);
      expect(merged[0].password, isNull);
      // Unmatched default starts fresh; the custom node is gone.
      expect(merged[1].id, 0);
      expect(merged.map((node) => node.uriRaw), isNot(contains('custom.example.com:18081')));
    });

    test('same uri with different path, isPow or type does not inherit', () {
      final defaults = [
        _node('rpc.example.com', type: WalletType.ethereum, path: '/v2', isDefault: true),
        _node('rpc.example.com', type: WalletType.nano, isPow: true),
      ];
      final existing = [
        _node('rpc.example.com',
            id: 3, type: WalletType.ethereum, path: '/v1', socksProxyAddress: '127.0.0.1:9050'),
        _node('rpc.example.com',
            id: 4, type: WalletType.nano, isPow: false, socksProxyAddress: '127.0.0.1:9050'),
        _node('rpc.example.com',
            id: 5, type: WalletType.polygon, path: '/v2', socksProxyAddress: '127.0.0.1:9050'),
      ];

      final merged = mergeResetDefaults(defaults: defaults, existing: existing);

      expect(merged[0].id, 0);
      expect(merged[0].socksProxyAddress, isNull);
      expect(merged[1].id, 0);
      expect(merged[1].socksProxyAddress, isNull);
    });
  });

  group('validateResetDefaults', () {
    test('accepts a list with exactly one default', () {
      expect(
        () => validateResetDefaults([_node('a:1', isDefault: true), _node('b:1')]),
        returnsNormally,
      );
    });

    test('rejects empty list, duplicates, and zero or two defaults', () {
      expect(() => validateResetDefaults([]), throwsStateError);
      expect(
        () => validateResetDefaults([_node('a:1', isDefault: true), _node('a:1')]),
        throwsStateError,
      );
      expect(() => validateResetDefaults([_node('a:1'), _node('b:1')]), throwsStateError);
      expect(
        () => validateResetDefaults([_node('a:1', isDefault: true), _node('b:1', isDefault: true)]),
        throwsStateError,
      );
    });
  });
}
