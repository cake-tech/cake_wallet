import "package:cake_wallet/entities/confidential_mode.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  test("a saved mode is read back by its name", () {
    for (final mode in ConfidentialMode.values) {
      expect(ConfidentialMode.deserialize(mode.name), mode);
    }
  });

  test("a missing or unknown mode is standard", () {
    expect(ConfidentialMode.deserialize(null), ConfidentialMode.standard);
    expect(ConfidentialMode.deserialize("removed-mode"), ConfidentialMode.standard);
  });
}
