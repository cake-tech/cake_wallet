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

  String? get completedValue {
    if (codes.isEmpty || !decoder.isSuccess()) {
      return null;
    }
    return _completedUrText(codes);
  }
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
  // Keep returning a finished payload so the scan page can pop it after a
  // dialog or help sheet made the route non-current on the completing frame.
  final completed = session.completedValue;
  if (completed != null) {
    return ScanResolution(
      value: completed,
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
