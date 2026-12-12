import "package:cw_core/coin_control/frozen_coins_store.dart";
import "package:cw_monero/api/coins_info.dart";

class MoneroFrozenCoinsStore extends FrozenCoinsStore {
  MoneroFrozenCoinsStore({
    Future<void> Function(int index) freeze = freezeCoin,
    Future<void> Function(int index) thaw = thawCoin,
  })  : _freeze = freeze,
        _thaw = thaw;

  // these are function pointers so they can be mocked in unit tests
  final Future<void> Function(int index) _freeze;
  final Future<void> Function(int index) _thaw;

  Map<String, bool> _frozen = {};
  Map<String, int> _indexes = {};

  Map<String, bool>? _nextFrozen;
  Map<String, int>? _nextIndexes;
  Map<String, bool>? _changedDuringRefresh;

  void beginRefresh() {
    _nextFrozen = {};
    _nextIndexes = {};
    _changedDuringRefresh = {};
  }

  void record({required String id, required int index, required bool frozen}) {
    _nextFrozen![id] = frozen;
    _nextIndexes![id] = index;
  }

  void endRefresh() {
    final nextFrozen = _nextFrozen!;
    for (final change in _changedDuringRefresh!.entries) {
      if (nextFrozen.containsKey(change.key)) {
        nextFrozen[change.key] = change.value;
      }
    }
    _frozen = nextFrozen;
    _indexes = _nextIndexes!;
    _nextFrozen = null;
    _nextIndexes = null;
    _changedDuringRefresh = null;
  }

  @override
  Future<Set<String>> frozenIds(int walletInfoId) async =>
      _frozen.entries.where((entry) => entry.value).map((entry) => entry.key).toSet();

  @override
  Future<void> setFrozen(int walletInfoId, String id, bool frozen) async {
    final index = _indexes[id];
    if (index == null) {
      throw StateError("MoneroFrozenCoinsStore: no coin index for $id");
    }

    await (frozen ? _freeze(index) : _thaw(index));

    _frozen[id] = frozen;
    _changedDuringRefresh?[id] = frozen;
  }

  @override
  Future<void> deleteWallet(int walletInfoId) async {
    _frozen = {};
    _indexes = {};
    _nextFrozen = null;
    _nextIndexes = null;
    _changedDuringRefresh = null;
  }
}
