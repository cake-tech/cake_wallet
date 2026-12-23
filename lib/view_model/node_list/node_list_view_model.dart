import 'dart:math';

import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/store/app_store.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/node_list.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:mobx/mobx.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cw_core/node.dart';
import 'package:cake_wallet/entities/default_settings_migration.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/view_model/node_list/node_reset.dart';

part 'node_list_view_model.g.dart';

class NodeSpeed {
  final String iconPath;
  final String darkIconPath;

  // fraction of best node ping needed to be classified as this speed.
  final double treshold;

  const NodeSpeed._(this.iconPath, this.darkIconPath, this.treshold);

  static const disconnected = NodeSpeed._("assets/new-ui/node_speed_badges/disconnected.svg",
      "assets/new-ui/node_speed_badges/disconnected-dark.svg", 0);
  static const slow = NodeSpeed._("assets/new-ui/node_speed_badges/slow.svg",
      "assets/new-ui/node_speed_badges/slow-dark.svg", 0);
  static const medium = NodeSpeed._("assets/new-ui/node_speed_badges/medium.svg",
      "assets/new-ui/node_speed_badges/medium.svg", 0.5);
  static const fast = NodeSpeed._(
      "assets/new-ui/node_speed_badges/fast.svg", "assets/new-ui/node_speed_badges/fast.svg", 0.8);

  static const all = [fast, medium, slow, disconnected];
}

class NodeListViewModel = NodeListViewModelBase with _$NodeListViewModel;

abstract class NodeListViewModelBase with Store {
  NodeListViewModelBase(this._appStore, this.isPow)
      : nodes = ObservableList<Node>(),
        _nodeSpeeds = ObservableMap<String, int>(),
        settingsStore = _appStore.settingsStore {
    bindNodes();

    reaction((_) => _appStore.wallet, (WalletBase? _wallet) {
      bindNodes();
    });

    reaction((_) {
      final wallet = _appStore.wallet;
      if (wallet != null && isEVMCompatibleChain(wallet.type)) {
        // Access selectedChainId to track changes
        return evm!.getSelectedChainId(wallet);
      }
      return null;
    }, (_) {
      bindNodes();
    });
  }

  @computed
  Node get currentNode {
    final wallet = _appStore.wallet!;
    final walletType = wallet.type;

    int? chainId;
    if (isEVMCompatibleChain(walletType)) {
      chainId = evm!.getSelectedChainId(wallet);
    }

    if (isEVMCompatibleChain(walletType) && chainId != null) {
      return settingsStore.getCurrentNode(walletType, chainId: chainId);
    }

    final node = isPow
        ? settingsStore.powNodes[powNodeWalletType(walletType)]
        : settingsStore.nodes[walletType];
    if (node == null) {
      throw NodeLookupException('No node for wallet type: $walletType');
    }
    return node;
  }

  String getAlertContent(String uri) =>
      S.current.change_current_node(uri) +
      '${uri.endsWith('.onion') || uri.contains('.onion:') ? '\n' + (CakeTor.instance!.enabled ? '' : S.current.orbot_running_alert) : ''}';

  @computed
  bool get enableAutomaticNodeSwitching => settingsStore.enableAutomaticNodeSwitching;

  @action
  void setEnableAutomaticNodeSwitching(bool value) =>
      settingsStore.enableAutomaticNodeSwitching = value;

  final ObservableList<Node> nodes;
  final SettingsStore settingsStore;
  final AppStore _appStore;
  final bool isPow;
  final ObservableMap<String, int> _nodeSpeeds;

  @computed
  List<Node> get nonCurrentNodes => nodes.where((item) => item != currentNode).toList();

  @observable
  bool isTestingNodeSpeed = false;

  final NodeResetter _resetter = NodeResetter();
  int _bindGeneration = 0;

  /// Observable mirror of the resetter's flag so the page can disable
  /// add/edit/select while a reset replaces the list underneath them.
  final Observable<bool> _isResetting = Observable(false);

  bool get isResetting => _isResetting.value;

  Future<void> speedTestNodes() async {
    if (isResetting) {
      return;
    }
    try {
      isTestingNodeSpeed = true;
      _nodeSpeeds.clear();
      final nodes = this.nodes.toList();
      await Future.wait(nodes.map((node) async {
        final sw = Stopwatch()..start();
        final res =
            await node.requestNode().timeout(const Duration(seconds: 10), onTimeout: () => false);
        sw.stop();
        if (res) {
          _nodeSpeeds[node.uriRaw] = sw.elapsedMilliseconds;
        }
      }));
    } finally {
      isTestingNodeSpeed = false;
    }
  }

  NodeSpeed? nodeSpeedFor(Node node) {
    final bestSpeed = _bestNodeSpeed;
    final currentSpeed = _nodeSpeeds[node.uriRaw];
    if (bestSpeed == null) {
      return null;
    }
    if (currentSpeed == null) {
      return NodeSpeed.disconnected;
    }
    for (final speed in NodeSpeed.all) {
      if (currentSpeed < (bestSpeed / speed.treshold)) return speed;
    }

    return null;
  }

  int? get _bestNodeSpeed {
    try {
      printV(_nodeSpeeds);
      return _nodeSpeeds.values.reduce(min);
    } catch (e) {}
    return null;
  }

  /// The scope a reset would apply to right now, derived synchronously from
  /// the visible wallet and chain, or null when there is no resettable
  /// list (Banano/none regular nodes, unknown EVM chain, no wallet).
  NodeResetScope? get _resetScope {
    final wallet = _appStore.wallet;
    if (wallet == null) {
      return null;
    }
    final walletType = wallet.type;
    final isEvmWallet = !isPow && isEVMCompatibleChain(walletType);
    WalletType? evmNodeWalletType;
    if (isEvmWallet) {
      final chainId = evm!.getSelectedChainId(wallet);
      evmNodeWalletType = chainId == null ? null : evm!.getWalletTypeByChainId(chainId);
    }
    return resolveNodeResetScope(
      walletType: walletType,
      isPow: isPow,
      isTestnet: wallet.isTestnet,
      isEvmWallet: isEvmWallet,
      evmNodeWalletType: evmNodeWalletType,
    );
  }

  /// Whether the reset button should be shown at all. Without a scope the
  /// button could only fail, so the page hides it instead.
  bool get canResetNodes {
    try {
      return _resetScope != null;
    } catch (_) {
      return false;
    }
  }

  NodeResetScope _currentScope() {
    final scope = _resetScope;
    if (scope == null) {
      throw BadChainIdException(
          'Cannot reset nodes for ${_appStore.wallet?.type} (isPow: $isPow)');
    }
    return scope;
  }

  /// Human-readable name of the scope a reset would apply to, for the
  /// confirmation dialog.
  String get resetScopeLabel {
    final scope = _currentScope();
    final name = walletTypeToDisplayName(scope.type);
    return scope.isPow ? '$name proof-of-work' : name;
  }

  /// Resets only the visible node list (current network, or proof-of-work
  /// nodes) to the built-in defaults. Custom nodes in that scope are
  /// removed; other networks are untouched.
  Future<void> reset() async {
    if (isResetting) {
      return;
    }
    // Snapshot the scope synchronously, before any await, so switching
    // chain or wallet while defaults load cannot retarget the reset.
    final scope = _currentScope();
    final current = isPow ? settingsStore.powNodes[scope.type] : settingsStore.nodes[scope.type];

    runInAction(() => _isResetting.value = true);
    try {
      await _performReset(scope, current);
    } finally {
      runInAction(() => _isResetting.value = false);
    }
  }

  Future<void> _performReset(NodeResetScope scope, Node? current) async {
    final Node? selected;
    try {
      selected = await _resetter.reset(
        scope: scope,
        current: current,
        scopeStillCurrent: () {
          try {
            return _currentScope() == scope;
          } catch (_) {
            return false;
          }
        },
        loadDefaults: () => scope.isPow ? loadDefaultNanoPowNodes() : loadDefaultNodes(scope.type),
        loadExisting: () => scope.isPow
            ? Node.getAllForWalletTypePow(scope.type)
            : Node.getAllForWalletType(scope.type),
        replaceScope: (merged) => resetScopeToDefault(
          type: scope.type,
          isPow: scope.isPow,
          merged: merged,
          // The testnet node shares the bitcoin scope; a mainnet reset must
          // not delete it (a testnet reset re-adds and selects it instead).
          preserveUris: scope.type == WalletType.bitcoin && !scope.isTestnet
              ? const [publicBitcoinTestnetElectrumUri]
              : const [],
        ),
        setCurrent: (node) async {
          try {
            await settingsStore.setCurrentNode(node, scope.type, isPow: scope.isPow);
          } catch (_) {
            // The database already holds the reset list; keep the in-memory
            // selection pointing at a node that exists there, then surface
            // the failure. The orphaned preference is repaired on next start
            // by checkCurrentNodes.
            if (scope.isPow) {
              settingsStore.powNodes[scope.type] = node;
            } else {
              settingsStore.nodes[scope.type] = node;
            }
            rethrow;
          }
        },
        testnetNodeUri: scope.isTestnet ? publicBitcoinTestnetElectrumUri : null,
      );
    } catch (_) {
      // The scope may already have been replaced in the database (e.g.
      // selecting the default failed afterwards); reload the in-memory
      // list so the page never keeps showing deleted nodes, then surface
      // the original failure.
      try {
        await bindNodes();
      } catch (_) {}
      rethrow;
    }

    if (selected != null) {
      await bindNodes();
    }
  }

  @action
  Future<void> delete(Node node) async {
    if (isResetting) {
      return;
    }
    await node.delete();
  }

  @action
  Future<void> setAsCurrent(Node node) async {
    if (isResetting) {
      return;
    }
    final wallet = _appStore.wallet!;
    final walletType = wallet.type;

    if (isEVMCompatibleChain(walletType)) {
      final chainId = evm!.getSelectedChainId(wallet);
      if (chainId != null) {
        final nodeWalletType = evm!.getWalletTypeByChainId(chainId);
        if (nodeWalletType != null) {
          settingsStore.nodes[nodeWalletType] = node;
          return;
        }
      }
      throw BadChainIdException('Cannot set node for EVM wallet: chainId or wallet type not found');
    }

    // For non-EVM wallets, use the wallet type directly; proof-of-work
    // selection is canonicalized (Banano shares Nano's).
    if (isPow) {
      settingsStore.powNodes[powNodeWalletType(walletType)] = node;
    } else {
      settingsStore.nodes[walletType] = node;
    }
  }

  @action
  Future<void> bindNodes() async {
    final generation = ++_bindGeneration;
    final wallet = _appStore.wallet!;
    final walletType = wallet.type;

    // We filter nodes by the wallet type corresponding to current chainId for EVM wallets
    final List<Node> fetched;
    if (isEVMCompatibleChain(walletType)) {
      final chainId = evm!.getSelectedChainId(wallet);
      final nodeWalletType = chainId == null ? null : evm!.getWalletTypeByChainId(chainId);
      if (nodeWalletType == null) {
        // If chainId is null or wallet type not found, show no nodes
        fetched = [];
      } else {
        fetched = await Node.getAllForWalletType(nodeWalletType);
      }
    } else {
      // For non-EVM wallets, use the wallet type directly; proof-of-work
      // nodes are stored under the canonical type (Banano shares Nano's),
      // so reloading with the wallet type would show an empty Banano list.
      fetched = isPow
          ? await Node.getAllForWalletTypePow(powNodeWalletType(walletType))
          : await Node.getAllForWalletType(walletType);
    }

    // A newer bind (wallet or chain switch, reset) supersedes this one;
    // replace the list in one go so it is never seen empty or duplicated.
    if (generation == _bindGeneration) {
      nodes
        ..clear()
        ..addAll(fetched);
    }
  }
}
