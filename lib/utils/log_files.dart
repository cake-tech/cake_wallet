import "dart:io";

import "package:cake_wallet/generated/i18n.dart";
import "package:path/path.dart" as p;

const defaultLogIconPath = "assets/new-ui/error_report/log_file.svg";

Map<String, String> get logFileDisplayNames => {
      "error.txt": S.current.error_report,
      "app.log": S.current.app_logs,
      "payjoin.log": S.current.named_logs("Payjoin"),
      "lightning.log": S.current.named_logs("Lightning"),
      "sp.log": S.current.silent_payments_logs,
      "mweb.log": S.current.named_logs("MWEB"),
      "trezor.log": S.current.named_logs("Trezor"),
    };

const Map<String, String> logFileIconPaths = {
  "payjoin.log": "assets/new-ui/settings_row_icons/payjoin.svg",
  "lightning.log": "assets/new-ui/crypto_full_icons/lightning.svg",
  "sp.log": "assets/new-ui/settings_row_icons/silent-payments.svg",
  "mweb.log": "assets/new-ui/settings_row_icons/mweb.svg",
};

String logDisplayName(File file) =>
    logFileDisplayNames[p.basename(file.path)] ?? p.basename(file.path);

String logIconPath(File file) => logFileIconPaths[p.basename(file.path)] ?? defaultLogIconPath;
