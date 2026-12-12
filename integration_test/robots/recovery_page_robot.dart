import "package:cake_wallet/new-ui/pages/recovery.dart";

import "../core/base_robot.dart";

class RecoveryPageRobot extends BaseRobot {
  RecoveryPageRobot(super.tester);

  @override
  Future<void> isDisplayed() async {
    await isSpecificPage<RecoveryPage>();
  }

  Future<void> openManualBackup() async {
    await tapByKey("manual");
  }
}
