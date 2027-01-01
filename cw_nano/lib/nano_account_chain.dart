import 'dart:async';

import 'package:cw_nano/nano_pow.dart';

/// Runs the tasks that build blocks of one account one at a time, so the blocks of a task all
/// start from the same frontier and balance, however long their proof of work takes.
class NanoAccountChain {
  Future<void> _tail = Future<void>.value();
  int _generation = 0;
  final Object _zoneKey = Object();

  /// Changes on every [cancelQueued].
  int get generation => _generation;

  /// Runs [task] once every earlier task has finished. A call made from inside a task runs
  /// directly. A task still queued when [cancelQueued] is called fails with [NanoPowCancelled]
  /// and never runs.
  Future<T> run<T>(Future<T> Function() task) {
    if (identical(Zone.current[_zoneKey], this)) {
      return task();
    }
    final generation = _generation;
    final result = _tail.then((_) {
      if (generation != _generation) {
        throw const NanoPowCancelled();
      }
      return runZoned(task, zoneValues: {_zoneKey: this});
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void cancelQueued() {
    _generation++;
  }
}
