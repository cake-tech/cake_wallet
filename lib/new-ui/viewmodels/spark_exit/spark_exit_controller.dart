import "dart:async";

import "package:cake_wallet/entities/spark_exit_quote.dart";
import "package:cake_wallet/new-ui/widgets/spark_exit/spark_exit_merge_card.dart";
import "package:flutter/foundation.dart";

class SparkExitController extends ChangeNotifier {
  SparkExitController({
    required this.feeRate,
    required Future<SparkExitQuote> Function(
      int feeRate,
      List<String>? leafIds,
      String? destination,
    )
    quoteExit,
    required Future<bool> Function() mergeLeaves,
  }) : _quoteExit = quoteExit,
       _mergeLeaves = mergeLeaves;

  static const _quoteDebounce = Duration(milliseconds: 400);

  final int Function() feeRate;

  final Future<SparkExitQuote> Function(int feeRate, List<String>? leafIds, String? destination)
  _quoteExit;
  final Future<bool> Function() _mergeLeaves;

  String? destination;

  Timer? _quoteTimer;
  var _isDisposed = false;

  int _quoteRequest = 0;

  SparkExitQuote? get quote => _quote;
  SparkExitQuote? _quote;

  List<SparkExitLeaf> get availableLeaves => _availableLeaves;
  List<SparkExitLeaf> _availableLeaves = const [];

  Set<String>? get selectedLeafIds => _selectedLeafIds;
  Set<String>? _selectedLeafIds;

  SparkExitQuote? get fullQuote => _fullQuote;
  SparkExitQuote? _fullQuote;

  SparkExitMergeStatus get mergeStatus => _mergeStatus;
  var _mergeStatus = SparkExitMergeStatus.idle;

  ({SparkExitQuote quote, int feeRate})? get beforeMerge => _beforeMerge;
  ({SparkExitQuote quote, int feeRate})? _beforeMerge;

  SparkExitQuote? get afterMerge => _afterMerge;
  SparkExitQuote? _afterMerge;

  bool get isMerging => _mergeStatus == SparkExitMergeStatus.merging;

  bool get hasNoLeavesChosen => _selectedLeafIds?.isEmpty == true;

  bool get canOfferMerge => _beforeMerge == null && _fullQuote?.canMerge == true;

  void requote({bool debounce = false}) {
    _quoteTimer?.cancel();
    _quoteRequest++;
    _quote = null;
    notifyListeners();

    if (isMerging || hasNoLeavesChosen) {
      return;
    }

    final rate = feeRate();
    if (debounce) {
      _quoteTimer = Timer(_quoteDebounce, () => _requestQuote(rate));
    } else {
      unawaited(_requestQuote(rate));
    }
  }

  Future<void> _requestQuote(int rate) async {
    final request = ++_quoteRequest;
    final selection = _selectedLeafIds;
    final quote = await _quoteExit(rate, selection?.toList(), destination);

    if (_isDisposed || request != _quoteRequest) {
      return;
    }

    _quote = quote;

    if (selection == null && !quote.isRebuild) {
      _availableLeaves = quote.leaves;
      _fullQuote = quote;

      final beforeMerge = _beforeMerge;
      if (_mergeStatus == SparkExitMergeStatus.merged &&
          _afterMerge == null &&
          beforeMerge != null &&
          rate == beforeMerge.feeRate) {
        _afterMerge = quote;
      }
    }

    notifyListeners();
  }

  void toggleLeaf(String leafId) {
    final selection = _selectedLeafIds ?? _availableLeaves.map((leaf) => leaf.id).toSet();
    final toggled = selection.contains(leafId)
        ? ({...selection}..remove(leafId))
        : {...selection, leafId};

    _selectedLeafIds = toggled.length == _availableLeaves.length ? null : toggled;
    requote(debounce: true);
  }

  Future<void> merge() async {
    final before = _fullQuote!;
    _quoteTimer?.cancel();
    _quoteRequest++;
    _mergeStatus = SparkExitMergeStatus.merging;
    _beforeMerge = (quote: before, feeRate: feeRate());
    _quote = null;
    notifyListeners();

    final merged = await _mergeLeaves();

    if (_isDisposed) {
      return;
    }

    _mergeStatus = merged ? SparkExitMergeStatus.merged : SparkExitMergeStatus.failed;
    if (merged) {
      _selectedLeafIds = null;
      _availableLeaves = const [];
    }
    notifyListeners();

    await _requestQuote(feeRate());
  }

  @override
  void dispose() {
    _isDisposed = true;
    _quoteTimer?.cancel();
    super.dispose();
  }
}
