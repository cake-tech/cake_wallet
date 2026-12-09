import 'package:cake_wallet/zcash/zcash.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:mobx/mobx.dart';

part 'zcash_autoshield_debug.g.dart';

class DevZcashAutoshieldDebug = DevZcashAutoshieldDebugBase with _$DevZcashAutoshieldDebug;

abstract class DevZcashAutoshieldDebugBase with Store {
  DevZcashAutoshieldDebugBase(this.wallet);

  final WalletBase wallet;

  @observable
  String log = '';

  @observable
  bool busy = false;

  @action
  Future<void> refresh() => _load(execute: false);

  @action
  Future<void> runAutoshield() => _load(execute: true);

  Future<void> _load({required bool execute}) async {
    if (busy) {
      return;
    }
    runInAction(() => busy = true);
    try {
      final lines = await zcash!.debugAutoShield(
        wallet,
        execute: execute,
        runAutoShield: true,
      );
      runInAction(() {
        log = lines.join('\n');
        busy = false;
      });
    } catch (e, s) {
      runInAction(() {
        log = '$e\n$s';
        busy = false;
      });
    }
  }
}
