import "package:analyzer_testing/analysis_rule/analysis_rule.dart";
import "package:cw_custom_lints/use_rounded_shapes/use_rounded_shapes_rule.dart";
import "package:test/test.dart";

const _fixtures = r"""
import "package:flutter/material.dart";

class RoundedRectangleBorder extends ShapeBorder {
  const RoundedRectangleBorder({BorderRadiusGeometry? borderRadius});
}

class RoundedSuperellipseBorder extends ShapeBorder {
  const RoundedSuperellipseBorder({BorderRadiusGeometry? borderRadius});
}

class ClipRRect extends StatelessWidget {
  const ClipRRect({super.key, BorderRadiusGeometry? borderRadius, Widget? child});
}

class ClipRSuperellipse extends StatelessWidget {
  const ClipRSuperellipse({super.key, BorderRadiusGeometry? borderRadius, Widget? child});
}

class Material extends StatelessWidget {
  const Material({
    super.key,
    BorderRadiusGeometry? borderRadius,
    ShapeBorder? shape,
    Widget? child,
  });
}

typedef RoundedBorder = RoundedSuperellipseBorder;

typedef RoundedClip = ClipRSuperellipse;

class RoundedDecoration extends Decoration {
  RoundedDecoration({BorderRadiusGeometry? borderRadius});
}
""";

class _RuleTest extends AnalysisRuleTest {
  @override
  bool get addFlutterPackageDep => true;

  @override
  void setUp() {
    rule = UseRoundedShapesRule();
    super.setUp();
  }
}

void main() {
  late _RuleTest t;

  setUp(() => t = _RuleTest()..setUp());
  tearDown(() => t.tearDown());

  Future<void> expectLintAt(String body, String target, String replacement) {
    final code = "$_fixtures\n$body";
    return t.assertDiagnostics(code, [
      t.lint(code.lastIndexOf(target), target.length, messageContainsAll: ["Use $replacement "]),
    ]);
  }

  test("flags RoundedRectangleBorder", () async {
    await expectLintAt(
      "ShapeBorder shape() => const RoundedRectangleBorder(borderRadius: BorderRadius.zero);",
      "RoundedRectangleBorder",
      "RoundedBorder",
    );
  });

  test("flags RoundedSuperellipseBorder", () async {
    await expectLintAt(
      "ShapeBorder shape() => const RoundedSuperellipseBorder(borderRadius: BorderRadius.zero);",
      "RoundedSuperellipseBorder",
      "RoundedBorder",
    );
  });

  test("flags ClipRRect", () async {
    await expectLintAt(
      "Widget build() => ClipRRect(borderRadius: BorderRadius.circular(8));",
      "ClipRRect",
      "RoundedClip",
    );
  });

  test("flags ClipRSuperellipse", () async {
    await expectLintAt(
      "Widget build() => ClipRSuperellipse(borderRadius: BorderRadius.circular(8));",
      "ClipRSuperellipse",
      "RoundedClip",
    );
  });

  test("flags a RoundedRectangleBorder type argument", () async {
    await expectLintAt(
      "final shapes = <RoundedRectangleBorder>[];",
      "RoundedRectangleBorder",
      "RoundedBorder",
    );
  });

  test("flags a BoxDecoration with a borderRadius", () async {
    await expectLintAt(
      "Decoration decoration() => BoxDecoration(borderRadius: BorderRadius.circular(8));",
      "BoxDecoration",
      "RoundedDecoration",
    );
  });

  test("flags an InkWell borderRadius", () async {
    await expectLintAt(
      "Widget build() => InkWell(borderRadius: BorderRadius.circular(8));",
      "borderRadius: BorderRadius.circular(8)",
      "customBorder: RoundedBorder(...)",
    );
  });

  test("flags a Material borderRadius", () async {
    await expectLintAt(
      "Widget build() => Material(borderRadius: BorderRadius.circular(8));",
      "borderRadius: BorderRadius.circular(8)",
      "shape: RoundedBorder(...)",
    );
  });

  test("allows the shared shapes and their typedefs", () async {
    await t.assertNoDiagnostics("""
$_fixtures
Widget build() => RoundedClip(
  borderRadius: BorderRadius.circular(8),
  child: Material(
    shape: RoundedBorder(borderRadius: BorderRadius.circular(8)),
    child: InkWell(customBorder: RoundedBorder(borderRadius: BorderRadius.circular(8))),
  ),
);

Decoration decoration() => RoundedDecoration(borderRadius: BorderRadius.circular(8));
""");
  });

  test("allows a BoxDecoration without a borderRadius", () async {
    await t.assertNoDiagnostics("""
$_fixtures
BoxDecoration decoration() => const BoxDecoration();
""");
  });
}
