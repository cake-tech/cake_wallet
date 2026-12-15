import "package:cake_wallet/generated/i18n.dart";

/// How long a Spark exit waits on Bitcoin timelocks, in words.
class SparkExitWait {
  /// Bitcoin averages a block every ten minutes.
  static String describe(int blocks) {
    final hours = (blocks * 10 / 60).round();

    if (hours < 2) {
      return S.current.spark_exit_time_about_hour;
    }

    if (hours < 48) {
      return S.current.spark_exit_time_about_hours("$hours");
    }

    return S.current.spark_exit_time_about_days("${(hours / 24).round()}");
  }
}
