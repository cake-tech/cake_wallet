import "package:analysis_server_plugin/edit/dart/correction_producer.dart";
import "package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer_plugin/utilities/change_builder/change_builder_core.dart";
import "package:analyzer_plugin/utilities/fixes/fixes.dart";
import "package:analyzer_plugin/utilities/range_factory.dart";
import "package:cw_custom_lints/use_rounded_shapes/use_rounded_shapes_rule.dart";

class ReplaceWithRoundedShape extends ResolvedCorrectionProducer {
  ReplaceWithRoundedShape({required super.context});

  static const _importString = "package:cake_wallet/themes/core/rounded_shapes.dart";

  static const _fixKind = FixKind(
    "dart.fix.replaceWithRoundedShape",
    DartFixKindPriority.standard,
    "Replace with the shared rounded shape",
  );

  @override
  CorrectionApplicability get applicability => CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => _fixKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final type = node.thisOrAncestorOfType<NamedType>();
    final replacement = roundedShapeReplacements[type?.name.lexeme];
    if (type == null || replacement == null || _isConstDecoration(type, replacement)) {
      return;
    }

    final root = type.root;
    final hasImport =
        root is CompilationUnit &&
        root.directives.whereType<ImportDirective>().any(
          (directive) => directive.uri.stringValue == _importString,
        );

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(range.startEnd(type, type.name), replacement);

      if (!hasImport) {
        builder.importLibrary(Uri.parse(_importString));
      }
    });
  }

  bool _isConstDecoration(NamedType type, String replacement) =>
      replacement == "RoundedDecoration" &&
      (type.thisOrAncestorOfType<InstanceCreationExpression>()?.inConstantContext ?? false);
}
