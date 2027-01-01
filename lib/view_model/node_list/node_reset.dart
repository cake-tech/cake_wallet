import 'package:cw_core/node.dart';
import 'package:cw_core/node_list.dart';
import 'package:cw_core/wallet_type.dart';

/// The node list a reset applies to: one wallet type, either its regular
/// nodes or its proof-of-work nodes. The caller snapshots this synchronously
/// from what is on screen before any `await`, so a reset can never silently
/// retarget to a chain the user switched to while defaults were loading.
class NodeResetScope {
  const NodeResetScope({required this.type, required this.isPow, this.isTestnet = false});

  final WalletType type;
  final bool isPow;
  final bool isTestnet;

  @override
  bool operator ==(Object other) =>
      other is NodeResetScope &&
      other.type == type &&
      other.isPow == isPow &&
      other.isTestnet == isTestnet;

  @override
  int get hashCode => Object.hash(type, isPow, isTestnet);
}

/// Resolves the reset scope for the visible wallet, or null when there is
/// nothing resettable to show a reset button for.
///
/// Proof-of-work resolves first: Banano has no regular built-in node list
/// (and no current-node preference), but it shares the Nano proof-of-work
/// list, so a Banano PoW page must still reset that list instead of being
/// rejected as Banano. An EVM wallet whose chain is unknown likewise has
/// no scope until the chain resolves.
NodeResetScope? resolveNodeResetScope({
  required WalletType walletType,
  required bool isPow,
  bool isTestnet = false,
  bool isEvmWallet = false,
  WalletType? evmNodeWalletType,
}) {
  if (isPow) {
    return const NodeResetScope(type: WalletType.nano, isPow: true);
  }
  if (walletType == WalletType.banano || walletType == WalletType.none) {
    return null;
  }
  if (isEvmWallet) {
    return evmNodeWalletType == null
        ? null
        : NodeResetScope(type: evmNodeWalletType, isPow: false);
  }
  return NodeResetScope(
    type: walletType,
    isPow: false,
    isTestnet: walletType == WalletType.bitcoin && isTestnet,
  );
}

/// Runs a scoped node reset: preload and strictly validate the built-in
/// defaults, merge them with the stored nodes (keeping only id and SOCKS
/// proxy of matching nodes), then replace the scope in one transaction and
/// select the default node. Nothing is mutated before validation passes and
/// the scope is re-checked right before the transaction.
///
/// All side effects are injected so the ordering and abort behavior can be
/// tested without a wallet, the database, or shared preferences.
class NodeResetter {
  bool _isResetting = false;

  bool get isResetting => _isResetting;

  /// Returns the node selected as current, or null when a reset is already
  /// running and this call was ignored.
  ///
  /// [testnetNodeUri], when given, is the built-in testnet node that must be
  /// present after the reset and selected as current; a mainnet default is
  /// never selected for a testnet wallet.
  Future<Node?> reset({
    required NodeResetScope scope,
    required Node? current,
    required bool Function() scopeStillCurrent,
    required Future<List<Node>> Function() loadDefaults,
    required Future<List<Node>> Function() loadExisting,
    required Future<void> Function(List<Node> merged) replaceScope,
    required Future<void> Function(Node selected) setCurrent,
    String? testnetNodeUri,
  }) async {
    if (_isResetting) {
      return null;
    }
    _isResetting = true;
    try {
      final defaults = await loadDefaults();
      validateResetDefaults(defaults);

      if (testnetNodeUri != null &&
          !defaults.any((node) => node.uriRaw == testnetNodeUri && !node.isPow)) {
        defaults.add(Node(uri: testnetNodeUri, type: scope.type, useSSL: false));
      }

      final existing = await loadExisting();
      final merged = mergeResetDefaults(defaults: defaults, existing: existing);

      final selected = testnetNodeUri != null
          ? merged.firstWhere((node) => node.uriRaw == testnetNodeUri && !node.isPow)
          : merged.firstWhere((node) => node.isDefault);

      // If the current node goes through a SOCKS proxy (e.g. an .onion node)
      // and the selected default has none, inherit it before the node becomes
      // current, so no request goes out without the proxy after the reset.
      if ((selected.socksProxyAddress ?? '').isEmpty &&
          (current?.socksProxyAddress ?? '').isNotEmpty) {
        selected.socksProxyAddress = current!.socksProxyAddress;
      }

      if (!scopeStillCurrent()) {
        throw StateError('Node reset aborted: the selected network changed');
      }

      await replaceScope(merged);
      await setCurrent(selected);
      return selected;
    } finally {
      _isResetting = false;
    }
  }
}
