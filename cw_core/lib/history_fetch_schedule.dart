import "package:cw_core/balance.dart";
import "package:cw_core/crypto_currency.dart";

class HistoryFetchSchedule {
  HistoryFetchSchedule({Duration firstRefreshInterval = _regularRefreshInterval})
    : _refreshInterval = firstRefreshInterval;

  static const _regularRefreshInterval = Duration(minutes: 5);

  static const _fetchesAfterBalanceChange = 4;

  static const _maxRetries = 3;

  Duration _refreshInterval;

  String? _balanceSnapshotAtLastFetch;

  DateTime? _lastFetchTime;

  int _remainingFetchesAfterBalanceChange = 0;

  int _failedFetchesInARow = 0;

  bool _isFetching = false;

  bool get isFetching => _isFetching;

  bool isFetchDue(Map<CryptoCurrency, Balance> balance) {
    if (_isFetching) {
      return false;
    }

    final isRefreshDue =
        _lastFetchTime == null || DateTime.now().difference(_lastFetchTime!) >= _refreshInterval;

    final isRetryDue = _failedFetchesInARow > 0 && _failedFetchesInARow <= _maxRetries;

    return isRefreshDue ||
        isRetryDue ||
        _remainingFetchesAfterBalanceChange > 0 ||
        _getBalanceSnapshot(balance) != _balanceSnapshotAtLastFetch;
  }

  void onFetchStarted(Map<CryptoCurrency, Balance> balance) {
    final balanceSnapshot = _getBalanceSnapshot(balance);

    if (_lastFetchTime != null) {
      _refreshInterval = _regularRefreshInterval;

      if (balanceSnapshot != _balanceSnapshotAtLastFetch) {
        _remainingFetchesAfterBalanceChange = _fetchesAfterBalanceChange;
      }
    }

    if (_remainingFetchesAfterBalanceChange > 0) {
      _remainingFetchesAfterBalanceChange--;
    }

    _balanceSnapshotAtLastFetch = balanceSnapshot;
    _lastFetchTime = DateTime.now();
    _isFetching = true;
  }

  void onFetchFinished({required bool isComplete}) {
    _failedFetchesInARow = isComplete ? 0 : _failedFetchesInARow + 1;
    _isFetching = false;
  }

  String _getBalanceSnapshot(Map<CryptoCurrency, Balance> balance) {
    final balances = balance.values.map((value) => value.available.serialized).toList()..sort();

    return balances.join(",");
  }
}
