import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cake_wallet/routes.dart';
import 'package:flutter/material.dart';

enum ScreenPrivacyPageStyle {
  seed,
  keys,
  qr,
  twoFactorQr,
  backup,
  password,
  restore,
  security,
  generic,
}

ScreenPrivacyPageStyle screenPrivacyPageStyle(String? routeName) {
  switch (routeName) {
    case Routes.seed:
    case Routes.walletSeedVerificationPage:
      return ScreenPrivacyPageStyle.seed;
    case Routes.showKeys:
      return ScreenPrivacyPageStyle.keys;
    case Routes.fullscreenQR:
      return ScreenPrivacyPageStyle.qr;
    case Routes.setup_2faQRPage:
      return ScreenPrivacyPageStyle.twoFactorQr;
    case Routes.backup:
      return ScreenPrivacyPageStyle.backup;
    case Routes.editBackupPassword:
      return ScreenPrivacyPageStyle.password;
    case Routes.restoreWallet:
    case Routes.restoreWalletFromSeedKeys:
      return ScreenPrivacyPageStyle.restore;
    case Routes.securityBackupPage:
    case Routes.securityBackupDuressPin:
      return ScreenPrivacyPageStyle.security;
    default:
      return ScreenPrivacyPageStyle.generic;
  }
}

Future<Uint8List?> renderScreenPrivacyPlaceholderPng({
  required BuildContext context,
  required String routeName,
}) async {
  final view = View.of(context);
  final pixelRatio = view.devicePixelRatio;
  final physicalSize = view.physicalSize;
  if (physicalSize.isEmpty || pixelRatio <= 0) {
    return null;
  }
  final logicalSize = physicalSize / pixelRatio;
  final padding = MediaQuery.paddingOf(context);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(pixelRatio);
  canvas.saveLayer(
    Offset.zero & logicalSize,
    Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
  );
  ScreenPrivacyPlaceholderPainter(
    colorScheme: Theme.of(context).colorScheme,
    routeName: routeName,
    safeTop: padding.top,
    safeBottom: padding.bottom,
  ).paint(canvas, logicalSize);
  canvas.restore();

  final picture = recorder.endRecording();
  ui.Image? image;
  try {
    image = await picture.toImage(physicalSize.width.round(), physicalSize.height.round());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } finally {
    image?.dispose();
    picture.dispose();
  }
}

class ScreenPrivacyPlaceholderPainter {
  const ScreenPrivacyPlaceholderPainter({
    required this.colorScheme,
    required this.routeName,
    required this.safeTop,
    required this.safeBottom,
  });

  final ColorScheme colorScheme;
  final String routeName;
  final double safeTop;
  final double safeBottom;

  Paint get _barPaint => Paint()..color = colorScheme.onSurface.withValues(alpha: 0.20);

  Paint get _mutedBarPaint => Paint()..color = colorScheme.onSurfaceVariant.withValues(alpha: 0.22);

  Color get _cardColor => colorScheme.surfaceContainer;

  Color get _cardHighColor => colorScheme.surfaceContainerHighest;

  Color get _lineColor => colorScheme.outlineVariant.withValues(alpha: 0.5);

  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colorScheme.surface);
    switch (screenPrivacyPageStyle(routeName)) {
      case ScreenPrivacyPageStyle.seed:
        _paintSeed(canvas, size);
      case ScreenPrivacyPageStyle.keys:
        _paintKeys(canvas, size);
      case ScreenPrivacyPageStyle.qr:
        _paintQr(canvas, size);
      case ScreenPrivacyPageStyle.twoFactorQr:
        _paintTwoFactorQr(canvas, size);
      case ScreenPrivacyPageStyle.backup:
        _paintBackup(canvas, size);
      case ScreenPrivacyPageStyle.password:
        _paintPassword(canvas, size);
      case ScreenPrivacyPageStyle.restore:
        _paintRestore(canvas, size);
      case ScreenPrivacyPageStyle.security:
        _paintSecurity(canvas, size);
      case ScreenPrivacyPageStyle.generic:
        _paintGeneric(canvas, size);
    }
  }

  void _paintSeed(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final left = 16.0;
    final right = size.width - 16;
    final warning = Rect.fromLTWH(left, safeTop + 64, right - left, 64);
    _warningBox(canvas, warning);

    final labelY = warning.bottom + 32;
    _bar(canvas, size.width / 2 - 80, labelY, 160, 14);

    final gridTop = labelY + 34;
    final gridBottom = size.height - safeBottom - 20 - 50 - 20;
    _seedGrid(canvas, Rect.fromLTRB(left, gridTop, right, gridBottom));
    _bottomButtons(canvas, size, height: 50);
  }

  void _paintKeys(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final left = 14.0;
    final right = size.width - 14;
    final warning = Rect.fromLTWH(left, safeTop + 64, right - left, 48);
    _warningBox(canvas, warning);

    final tabsTop = warning.bottom + 24;
    _bar(canvas, 24, tabsTop, 64, 14);
    _bar(canvas, 108, tabsTop, 82, 14, color: _mutedBarPaint.color);
    _bar(canvas, 210, tabsTop, 72, 14, color: _mutedBarPaint.color);
    _bar(canvas, 24, tabsTop + 18, 64, 3, color: colorScheme.primary);
    canvas.drawRect(Rect.fromLTWH(0, tabsTop + 28, size.width, 1), Paint()..color = _lineColor);

    final gridTop = tabsTop + 48;
    final gridBottom = size.height - safeBottom - 20 - 50 - 20;
    _seedGrid(canvas, Rect.fromLTRB(16, gridTop, size.width - 16, gridBottom));
    _bottomButtons(canvas, size, height: 50);
  }

  void _paintQr(Canvas canvas, Size size) {
    final gradientRect = Offset.zero & size;
    canvas.drawRect(
      gradientRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[colorScheme.primary.withValues(alpha: 0.18), colorScheme.surface],
        ).createShader(gradientRect),
    );
    _topBar(canvas, size);

    final availableTop = safeTop + 72;
    final availableBottom = size.height - safeBottom - 68;
    final side = math.min(
      math.min(size.width - 48, availableBottom - availableTop),
      size.height * 0.5,
    );
    final qrRect = Rect.fromLTWH(
      (size.width - side) / 2,
      availableTop + (availableBottom - availableTop - side) / 2,
      side,
      side,
    );
    _qrBox(canvas, qrRect);
    _bar(canvas, size.width / 2 - 60, qrRect.bottom + 20, 120, 12, color: _mutedBarPaint.color);
  }

  void _paintTwoFactorQr(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final headingY = safeTop + 72;
    _bar(canvas, size.width / 2 - 95, headingY, 190, 16);
    _bar(canvas, size.width / 2 - 110, headingY + 28, 220, 10, color: _mutedBarPaint.color);

    final side = math.min(size.width - 96, size.height * 0.30);
    final qrRect = Rect.fromLTWH((size.width - side) / 2, headingY + 60, side, side);
    _qrBox(canvas, qrRect);

    final secretTop = qrRect.bottom + 28;
    final secretWidth = size.width - 48 - 58;
    final secretRect = Rect.fromLTWH(24, secretTop, secretWidth, 54);
    _roundedRect(canvas, secretRect, 12, _cardColor, borderColor: _lineColor);
    _bar(canvas, 40, secretTop + 16, 92, 9, color: _mutedBarPaint.color);
    _bar(canvas, 40, secretTop + 32, secretWidth * 0.62, 12);
    _roundedRect(
      canvas,
      Rect.fromLTWH(secretRect.right + 10, secretTop, 48, 54),
      12,
      colorScheme.primary,
    );
    _bar(
      canvas,
      secretRect.right + 24,
      secretTop + 22,
      20,
      10,
      color: colorScheme.onPrimary.withValues(alpha: 0.7),
    );

    final rowsTop = secretRect.bottom + 22;
    for (int index = 0; index < 2; index++) {
      final rowTop = rowsTop + index * 54;
      if (rowTop + 44 > size.height - safeBottom - 86) {
        break;
      }
      _bar(canvas, 24, rowTop + 6, 120, 10, color: _mutedBarPaint.color);
      _bar(canvas, 24, rowTop + 24, size.width * (index == 0 ? 0.62 : 0.48), 11);
    }

    _fullWidthButton(canvas, size, height: 50, primary: true);
  }

  void _paintBackup(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final headingY = safeTop + 88;
    _bar(canvas, size.width / 2 - size.width * 0.26, headingY, size.width * 0.52, 18);
    _bar(
      canvas,
      size.width / 2 - size.width * 0.18,
      headingY + 30,
      size.width * 0.36,
      11,
      color: _mutedBarPaint.color,
    );

    final fieldTop = headingY + 78;
    final fieldRect = Rect.fromLTWH(24, fieldTop, size.width - 48, 64);
    _roundedRect(canvas, fieldRect, 14, _cardColor, borderColor: _lineColor);
    _bar(canvas, fieldRect.left + 18, fieldTop + 22, fieldRect.width * 0.52, 16);
    _bar(canvas, size.width / 2 - 70, fieldRect.bottom + 18, 140, 10, color: _mutedBarPaint.color);

    final bottomTop = size.height - safeBottom - 20 - 50 - 12 - 50;
    _button(canvas, Rect.fromLTWH(16, bottomTop, size.width - 32, 50), primary: false);
    _button(canvas, Rect.fromLTWH(16, bottomTop + 62, size.width - 32, 50), primary: true);
  }

  void _paintPassword(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final fieldTop = safeTop + 104;
    final fieldRect = Rect.fromLTWH(24, fieldTop, size.width - 48, 58);
    _roundedRect(
      canvas,
      fieldRect,
      12,
      _cardColor,
      borderColor: colorScheme.primary.withValues(alpha: 0.7),
      borderWidth: 2,
    );
    _bar(canvas, fieldRect.left + 18, fieldTop + 22, fieldRect.width * 0.55, 14);
    _bar(canvas, size.width / 2 - 80, fieldRect.bottom + 18, 160, 10, color: _mutedBarPaint.color);
    _fullWidthButton(canvas, size, height: 50, primary: true);
  }

  void _paintRestore(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final headingTop = safeTop + 84;
    _bar(canvas, 20, headingTop, size.width * 0.48, 18);
    _bar(canvas, 20, headingTop + 30, size.width * 0.72, 10, color: _mutedBarPaint.color);

    final fieldTop = headingTop + 64;
    final fieldHeight = 56.0;
    final fieldWidth = size.width - 40;
    for (int index = 0; index < 3; index++) {
      final top = fieldTop + index * (fieldHeight + 12);
      if (top + fieldHeight > size.height - safeBottom - 120) {
        break;
      }
      final rect = Rect.fromLTWH(20, top, fieldWidth, fieldHeight);
      _roundedRect(
        canvas,
        rect,
        12,
        _cardColor,
        borderColor: index == 0 ? colorScheme.primary.withValues(alpha: 0.7) : _lineColor,
        borderWidth: index == 0 ? 2 : 1,
      );
      _bar(
        canvas,
        rect.left + 16,
        rect.top + 22,
        fieldWidth * (index == 1 ? 0.58 : 0.42),
        12,
        color: index == 0 ? _barPaint.color : _mutedBarPaint.color,
      );
    }

    final checkTop = size.height - safeBottom - 20 - 50 - 34;
    _roundedRect(
      canvas,
      Rect.fromLTWH(20, checkTop, 18, 18),
      4,
      _cardColor,
      borderColor: _lineColor,
    );
    _bar(canvas, 48, checkTop + 4, 150, 10, color: _mutedBarPaint.color);

    _fullWidthButton(canvas, size, height: 50, primary: true);
  }

  void _paintSecurity(Canvas canvas, Size size) {
    _topBar(canvas, size, showTitle: false);
    final headerRect = Rect.fromLTWH(18, safeTop + 76, size.width - 36, 126);
    _roundedRect(canvas, headerRect, 16, _cardColor);
    final centerX = size.width / 2;
    _roundedRect(
      canvas,
      Rect.fromLTWH(centerX - 18, headerRect.top + 12, 36, 36),
      10,
      colorScheme.primary.withValues(alpha: 0.28),
    );
    _bar(canvas, centerX - 50, headerRect.top + 60, 100, 14);
    _bar(canvas, centerX - 100, headerRect.top + 86, 200, 9, color: _mutedBarPaint.color);
    _bar(canvas, centerX - 72, headerRect.top + 102, 144, 9, color: _mutedBarPaint.color);

    final rowsTop = headerRect.bottom + 18;
    final rowsAvailable = size.height - safeBottom - 20 - rowsTop;
    final rowCount = (rowsAvailable / 62).floor().clamp(2, 6);
    final groupRect = Rect.fromLTWH(18, rowsTop, size.width - 36, rowCount * 62.0);
    _roundedRect(canvas, groupRect, 16, _cardColor);

    for (int index = 0; index < rowCount; index++) {
      final rowTop = groupRect.top + index * 62;
      if (index > 0) {
        canvas.drawRect(
          Rect.fromLTWH(groupRect.left + 16, rowTop, groupRect.width - 32, 1),
          Paint()..color = _lineColor,
        );
      }
      final isSelector = index == 2 || index == 3;
      _bar(
        canvas,
        groupRect.left + 18,
        rowTop + 25,
        groupRect.width * (0.34 + (index % 3) * 0.09),
        12,
      );
      if (isSelector) {
        _bar(canvas, groupRect.right - 92, rowTop + 26, 52, 10, color: _mutedBarPaint.color);
        _chevron(canvas, Offset(groupRect.right - 26, rowTop + 31));
      } else {
        final enabled = index == 0;
        final switchRect = Rect.fromLTWH(groupRect.right - 64, rowTop + 18, 44, 26);
        _roundedRect(
          canvas,
          switchRect,
          13,
          enabled ? colorScheme.primary : colorScheme.surfaceContainerHighest,
        );
        canvas.drawCircle(
          Offset(switchRect.left + (enabled ? 31 : 13), switchRect.center.dy),
          9,
          Paint()..color = enabled ? colorScheme.onPrimary : colorScheme.onSurfaceVariant,
        );
      }
    }
  }

  void _paintGeneric(Canvas canvas, Size size) {
    _topBar(canvas, size);
    final top = safeTop + 84;
    for (int index = 0; index < 3; index++) {
      final cardTop = top + index * 104;
      if (cardTop + 88 > size.height - safeBottom - 24) {
        break;
      }
      final rect = Rect.fromLTWH(20, cardTop, size.width - 40, 88);
      _roundedRect(canvas, rect, 16, _cardColor);
      _roundedRect(
        canvas,
        Rect.fromLTWH(rect.left + 16, rect.top + 18, 36, 36),
        10,
        colorScheme.primary.withValues(alpha: 0.25),
      );
      _bar(canvas, rect.left + 66, rect.top + 22, rect.width * 0.46, 12);
      _bar(
        canvas,
        rect.left + 66,
        rect.top + 44,
        rect.width * 0.62,
        10,
        color: _mutedBarPaint.color,
      );
    }
  }

  void _topBar(Canvas canvas, Size size, {bool showTitle = true}) {
    final y = safeTop + 22;
    final backPaint = Paint()
      ..color = colorScheme.onSurface.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final back = Path()
      ..moveTo(30, y - 8)
      ..lineTo(22, y)
      ..lineTo(30, y + 8);
    canvas.drawPath(back, backPaint);
    if (showTitle) {
      _bar(canvas, size.width / 2 - 72, y - 8, 144, 16);
    }
  }

  void _warningBox(Canvas canvas, Rect rect) {
    _roundedRect(canvas, rect, 12, _cardHighColor, borderColor: _lineColor);
    final centerY = rect.center.dy;
    canvas.drawCircle(
      Offset(rect.left + 22, centerY),
      9,
      Paint()..color = colorScheme.primary.withValues(alpha: 0.65),
    );
    final textWidth = rect.width - 56;
    _bar(canvas, rect.left + 42, centerY - 10, textWidth * 0.82, 9, color: _mutedBarPaint.color);
    _bar(canvas, rect.left + 42, centerY + 4, textWidth * 0.58, 9, color: _mutedBarPaint.color);
  }

  void _seedGrid(Canvas canvas, Rect area) {
    if (area.width <= 0 || area.height <= 0) {
      return;
    }
    const columns = 3;
    const rows = 4;
    const gap = 10.0;
    final tileWidth = (area.width - gap * (columns - 1)) / columns;
    final tileHeight = math.max((area.height - gap * (rows - 1)) / rows, 28.0);
    for (int row = 0; row < rows; row++) {
      for (int col = 0; col < columns; col++) {
        final index = row * columns + col;
        final rect = Rect.fromLTWH(
          area.left + col * (tileWidth + gap),
          area.top + row * (tileHeight + gap),
          tileWidth,
          tileHeight,
        );
        if (rect.bottom > area.bottom + 1) {
          continue;
        }
        _roundedRect(canvas, rect, 12, _cardColor, borderColor: _lineColor);
        final centerY = rect.center.dy;
        canvas.drawCircle(
          Offset(rect.left + 14, centerY),
          5.5,
          Paint()..color = colorScheme.onSurfaceVariant.withValues(alpha: 0.28),
        );
        final wordWidth = math.max(tileWidth - 38, 12.0) * (0.55 + ((index * 37) % 25) / 100.0);
        _bar(canvas, rect.left + 26, centerY - 5, wordWidth, 10);
      }
    }
  }

  void _qrBox(Canvas canvas, Rect rect) {
    _roundedRect(
      canvas,
      rect,
      16,
      colorScheme.surface,
      borderColor: colorScheme.primary,
      borderWidth: 3,
    );
    final inner = rect.deflate(16);
    _drawQrPattern(canvas, inner);
  }

  void _drawQrPattern(Canvas canvas, Rect area) {
    if (area.width <= 0 || area.height <= 0) {
      return;
    }
    const modules = 25;
    final cell = area.width / modules;
    final fill = Paint()..color = colorScheme.onSurface.withValues(alpha: 0.9);

    bool inFinder(int row, int col, int originRow, int originCol) {
      if (row < originRow || row >= originRow + 7 || col < originCol || col >= originCol + 7) {
        return false;
      }
      final localRow = row - originRow;
      final localCol = col - originCol;
      return localRow == 0 ||
          localRow == 6 ||
          localCol == 0 ||
          localCol == 6 ||
          (localRow >= 2 && localRow <= 4 && localCol >= 2 && localCol <= 4);
    }

    bool nearFinder(int row, int col, int originRow, int originCol) {
      return row >= originRow - 1 &&
          row <= originRow + 7 &&
          col >= originCol - 1 &&
          col <= originCol + 7;
    }

    for (int row = 0; row < modules; row++) {
      for (int col = 0; col < modules; col++) {
        final bool filled;
        if (inFinder(row, col, 0, 0) ||
            inFinder(row, col, 0, modules - 7) ||
            inFinder(row, col, modules - 7, 0)) {
          filled = true;
        } else if (nearFinder(row, col, 0, 0) ||
            nearFinder(row, col, 0, modules - 7) ||
            nearFinder(row, col, modules - 7, 0)) {
          filled = false;
        } else {
          filled = ((row * 7 + col * 13 + row * col) % 5) < 2;
        }
        if (!filled) {
          continue;
        }
        canvas.drawRect(
          Rect.fromLTWH(
            area.left + col * cell + cell * 0.06,
            area.top + row * cell + cell * 0.06,
            cell * 0.88,
            cell * 0.88,
          ),
          fill,
        );
      }
    }
  }

  void _bottomButtons(Canvas canvas, Size size, {required double height}) {
    final top = size.height - safeBottom - 20 - height;
    const margin = 16.0;
    const gap = 12.0;
    final width = (size.width - margin * 2 - gap) / 2;
    _button(canvas, Rect.fromLTWH(margin, top, width, height), primary: false);
    _button(canvas, Rect.fromLTWH(margin + width + gap, top, width, height), primary: true);
  }

  void _fullWidthButton(Canvas canvas, Size size, {required double height, required bool primary}) {
    final top = size.height - safeBottom - 20 - height;
    _button(canvas, Rect.fromLTWH(16, top, size.width - 32, height), primary: primary);
  }

  void _button(Canvas canvas, Rect rect, {required bool primary}) {
    _roundedRect(
      canvas,
      rect,
      14,
      primary ? colorScheme.primary : _cardColor,
      borderColor: primary ? null : _lineColor,
    );
    _bar(
      canvas,
      rect.center.dx - rect.width * 0.18,
      rect.center.dy - 5,
      rect.width * 0.36,
      10,
      color: primary
          ? colorScheme.onPrimary.withValues(alpha: 0.75)
          : colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
    );
  }

  void _chevron(Canvas canvas, Offset center) {
    final paint = Paint()
      ..color = colorScheme.onSurfaceVariant.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(center.dx - 3, center.dy - 5)
      ..lineTo(center.dx + 2, center.dy)
      ..lineTo(center.dx - 3, center.dy + 5);
    canvas.drawPath(path, paint);
  }

  void _roundedRect(
    Canvas canvas,
    Rect rect,
    double radius,
    Color color, {
    Color? borderColor,
    double borderWidth = 1,
  }) {
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(rrect, Paint()..color = color);
    if (borderColor != null) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = borderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth,
      );
    }
  }

  void _bar(Canvas canvas, double left, double top, double width, double height, {Color? color}) {
    if (width <= 0 || height <= 0) {
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(left, top, width, height), Radius.circular(height / 2)),
      color == null ? _barPaint : (Paint()..color = color),
    );
  }
}
