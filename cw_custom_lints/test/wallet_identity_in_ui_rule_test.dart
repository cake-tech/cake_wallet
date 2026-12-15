import "package:analyzer_testing/analysis_rule/analysis_rule.dart";
import "package:cw_custom_lints/wallet_identity_in_ui/wallet_identity_in_ui_rule.dart";
import "package:test/test.dart";

class _RuleTest extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = WalletIdentityInUiRule(shouldCheck: (_) => true);
    super.setUp();
  }
}

const _stubs = r"""
class WalletInfo {
  String id = "";
  String name = "";
  String? groupId;
}

abstract class WalletBase {
  WalletBase(this.walletInfo);

  final WalletInfo walletInfo;

  String get id;
  String get name;
}

abstract class MoneroWallet extends WalletBase {
  MoneroWallet(super.walletInfo);
}

class Contact {
  String name = "";
}
""";

void main() {
  late _RuleTest t;

  setUp(() => t = _RuleTest()..setUp());
  tearDown(() => t.tearDown());

  test("flags WalletInfo.name", () async {
    const code = "${_stubs}String label(WalletInfo info) => info.name;\n";
    await t.assertDiagnostics(code, [t.lint(code.indexOf("info.name"), "info.name".length)]);
  });

  test("flags WalletInfo.id", () async {
    const code = "${_stubs}String key(WalletInfo info) => info.id;\n";
    await t.assertDiagnostics(code, [t.lint(code.indexOf("info.id"), "info.id".length)]);
  });

  test("flags WalletBase.name through a property chain", () async {
    const code = "${_stubs}String label(List<WalletBase> wallets) => wallets.first.name;\n";
    await t.assertDiagnostics(
      code,
      [t.lint(code.indexOf("wallets.first.name"), "wallets.first.name".length)],
    );
  });

  test("flags a subclass of WalletBase", () async {
    const code = "${_stubs}String label(MoneroWallet wallet) => wallet.name;\n";
    await t.assertDiagnostics(code, [t.lint(code.indexOf("wallet.name"), "wallet.name".length)]);
  });

  test("flags walletInfo.name reached through a wallet", () async {
    const code = "${_stubs}String label(WalletBase wallet) => wallet.walletInfo.name;\n";
    await t.assertDiagnostics(
      code,
      [t.lint(code.indexOf("wallet.walletInfo.name"), "wallet.walletInfo.name".length)],
    );
  });

  test("allows other wallet fields", () async {
    await t.assertNoDiagnostics("${_stubs}String? group(WalletInfo info) => info.groupId;\n");
  });

  test("allows name on unrelated classes", () async {
    await t.assertNoDiagnostics("${_stubs}String label(Contact contact) => contact.name;\n");
  });
}
