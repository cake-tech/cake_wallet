import "package:analyzer/analysis_rule/analysis_rule.dart";
import "package:analyzer/analysis_rule/rule_context.dart";
import "package:analyzer/analysis_rule/rule_visitor_registry.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:analyzer/dart/element/element.dart";
import "package:analyzer/error/error.dart";

class WalletIdentityInUiRule extends AnalysisRule {
  WalletIdentityInUiRule({bool Function(String path)? shouldCheck})
      : _shouldCheck = shouldCheck ?? _isRestrictedPath,
        super(
          name: "no_wallet_identity_in_ui",
          description:
              "Wallet name and id are internal identifiers. The UI shows the wallet group name.",
        );

  static const LintCode code = LintCode(
    "no_wallet_identity_in_ui",
    "Wallet name and id are internal identifiers and may only be used in allowed places.",
    correctionMessage:
        "Show the wallet group name from WalletDisplayNames, or add this path to the allowed list in WalletIdentityInUiRule.",
    severity: DiagnosticSeverity.WARNING,
  );

  static const _allowedPaths = [
    "/lib/core/",
    "/lib/entities/",
    "/lib/reactions/",
    "/lib/store/",
    "/lib/new-ui/services/",
    "/lib/di.dart",
    "/lib/main.dart",
  ];

  static bool _isRestrictedPath(String path) =>
      path.contains("/lib/") && !path.contains("/cw_") && !_allowedPaths.any(path.contains);

  final bool Function(String path) _shouldCheck;

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    if (!_shouldCheck(context.definingUnit.file.path)) return;

    final visitor = _Visitor(this);
    registry
      ..addPrefixedIdentifier(this, visitor)
      ..addPropertyAccess(this, visitor);
  }
}

const _walletClasses = {"WalletInfo", "WalletBase"};
const _identityMembers = {"name", "id"};

bool _isWalletIdentityMember(SimpleIdentifier identifier) {
  if (!_identityMembers.contains(identifier.name)) return false;

  final enclosing = identifier.element?.enclosingElement;
  if (enclosing is! InterfaceElement) return false;

  return [enclosing.thisType, ...enclosing.allSupertypes]
      .any((type) => _walletClasses.contains(type.element.name));
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final AnalysisRule rule;

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (_isWalletIdentityMember(node.identifier)) rule.reportAtNode(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (_isWalletIdentityMember(node.propertyName)) rule.reportAtNode(node);
  }
}
