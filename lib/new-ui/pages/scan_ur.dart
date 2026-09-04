import "package:cake_wallet/entities/qr_scanner.dart";
import "package:ur/ur_decoder.dart";

class GalleryScan {
  const GalleryScan({
    required this.isEmpty,
    required this.hasMultiple,
    required this.isIncompleteUr,
    this.completedUr,
  });

  final bool isEmpty;
  final bool hasMultiple;

  final bool isIncompleteUr;

  final String? completedUr;
}

enum ScanPopKind { ur, plain }

class ScanResolution {
  const ScanResolution({this.value, this.kind, this.addedUrPart = false});

  final String? value;
  final ScanPopKind? kind;
  final bool addedUrPart;
}

class UrScanSession {
  List<String> codes = [];
  URDecoder decoder = URDecoder();

  bool get isCollecting => codes.isNotEmpty && !decoder.isComplete();
}

GalleryScan classifyGalleryScan(Iterable<String?> rawValues) {
  final seen = <String>{};
  final urParts = <String>[];
  var others = 0;
  for (final raw in rawValues) {
    final value = raw?.trim() ?? "";
    if (value.isEmpty || !seen.add(value)) {
      continue;
    }
    if (value.startsWith("ur:")) {
      urParts.add(value);
    } else {
      others++;
    }
  }
  if (urParts.isEmpty) {
    return GalleryScan(isEmpty: others == 0, hasMultiple: others > 1, isIncompleteUr: false);
  }
  if (others > 0) {
    return const GalleryScan(isEmpty: false, hasMultiple: true, isIncompleteUr: false);
  }
  final completed = _completedUrText(urParts);
  if (completed == null) {
    return const GalleryScan(isEmpty: false, hasMultiple: false, isIncompleteUr: true);
  }
  return GalleryScan(
    isEmpty: false,
    hasMultiple: false,
    isIncompleteUr: false,
    completedUr: completed,
  );
}

ScanResolution resolveScan(UrScanSession session, Iterable<String?> rawValues) {
  final wasComplete = session.decoder.isComplete();
  var added = false;
  for (final raw in rawValues) {
    final value = raw?.trim() ?? "";
    if (value.isEmpty || !value.startsWith("ur:") || session.codes.contains(value)) {
      continue;
    }
    session.decoder.receivePart(value);
    session.codes.add(value);
    added = true;
  }
  if (!wasComplete && session.decoder.isSuccess() && session.codes.isNotEmpty) {
    return ScanResolution(
      value: _completedUrText(session.codes),
      kind: ScanPopKind.ur,
      addedUrPart: added,
    );
  }
  if (session.isCollecting) {
    return ScanResolution(addedUrPart: added);
  }
  for (final raw in rawValues) {
    final value = raw?.trim() ?? "";
    if (value.isEmpty || value.startsWith("ur:")) {
      continue;
    }
    return ScanResolution(value: value, kind: ScanPopKind.plain, addedUrPart: added);
  }
  return ScanResolution(addedUrPart: added);
}

String? _completedUrText(List<String> parts) {
  if (parts.isEmpty) {
    return null;
  }
  final decoder = URDecoder();
  for (final part in parts) {
    decoder.receivePart(part);
  }
  if (!decoder.isSuccess()) {
    return null;
  }
  if (parts.length == 1) {
    return parts.single;
  }
  return URQRToURQRData(parts).inputs.join("\n");
}
