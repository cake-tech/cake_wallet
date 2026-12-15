import "package:analyzer/analysis_rule/analysis_rule.dart";
import "package:analyzer/analysis_rule/rule_context.dart";
import "package:analyzer/analysis_rule/rule_visitor_registry.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:analyzer/error/error.dart";
import "package:cw_custom_lints/utils/widget_arguments.dart";

const roundedShapeReplacements = {
  "RoundedRectangleBorder": "RoundedBorder",
  "RoundedSuperellipseBorder": "RoundedBorder",
  "ClipRRect": "RoundedClip",
  "ClipRSuperellipse": "RoundedClip",
  "BoxDecoration": "RoundedDecoration",
};

class UseRoundedShapesRule extends AnalysisRule {
  UseRoundedShapesRule()
    : super(
        name: "use_rounded_shapes",
        description: "Rounded corners use the shared shapes in themes/core/rounded_shapes.dart.",
      );

  static const LintCode code = LintCode(
    "use_rounded_shapes",
    "Use {0} so the corners match the rest of the app.",
    correctionMessage: "It is in package:cake_wallet/themes/core/rounded_shapes.dart.",
    severity: DiagnosticSeverity.WARNING,
  );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(RuleVisitorRegistry registry, RuleContext context) {
    final visitor = _Visitor(this);
    registry.addNamedType(this, visitor);
    registry.addInstanceCreationExpression(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final AnalysisRule rule;

  @override
  void visitNamedType(NamedType node) {
    final name = node.name.lexeme;
    final replacement = roundedShapeReplacements[name];
    if (replacement == null || name == "BoxDecoration" || node.parent is GenericTypeAlias) {
      return;
    }

    rule.reportAtNode(node, arguments: [replacement]);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final borderRadius = namedArgument(node.argumentList, "borderRadius");
    if (borderRadius == null) {
      return;
    }

    final type = node.constructorName.type;
    switch (type.name.lexeme) {
      case "BoxDecoration":
        rule.reportAtNode(type, arguments: ["RoundedDecoration"]);
      case "InkWell":
        rule.reportAtNode(borderRadius, arguments: ["customBorder: RoundedBorder(...)"]);
      case "Material":
        rule.reportAtNode(borderRadius, arguments: ["shape: RoundedBorder(...)"]);
    }
  }
}
