import "package:flutter/widgets.dart";

typedef RoundedBorder = RoundedSuperellipseBorder;

typedef RoundedClip = ClipRSuperellipse;

class RoundedDecoration extends ShapeDecoration {
  RoundedDecoration({
    super.color,
    super.image,
    BoxBorder? border,
    BorderRadiusGeometry? borderRadius,
    List<BoxShadow>? boxShadow,
    super.gradient,
  }) : assert(border == null || border.isUniform, "Rounded corners need a uniform border"),
       super(
         shape: RoundedBorder(side: border?.top ?? BorderSide.none, borderRadius: borderRadius),
         shadows: boxShadow,
       );
}
