import "package:cw_nano/nano_pow.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  test("work values of mainnet blocks", () {
    // previous block hash, work, value (BLAKE2b-64 of the work's bytes, little-endian, and the root)
    const blocks = [
      [
        "4270F4FB3A820FE81827065F967A9589DF5CA860443F812D21ECE964AC359E05",
        "7202df8a7c380578",
        "ffffffd79dae6c80",
      ],
      [
        "6E5404423E7DDD30A0287312EC79DFF5B2841EADCD5082B9A035BCD5DB4301B6",
        "f9cd475c7c684bc5",
        "ffffffc970f79684",
      ],
    ];
    for (final block in blocks) {
      expect(NanoPow.value(block[0], block[1]), block[2]);
      expect(NanoPow.isValid(block[0], block[1], NanoPow.receiveThreshold), isTrue);
    }
  });

  test("work values match BLAKE2b for arbitrary nonces", () {
    // Computed with Python's hashlib.blake2b(nonce_le + root, digest_size=8).
    const vectors = [
      [
        "2ec745b165496e54913868adfb1c50671a6bb91ec1bcdd05256ddf7ebeda40de",
        "3cd6730308c7e6b0",
        "67608ac527548a21",
      ],
      [
        "247bcbc74746dbf046e70bb76287394dc955b271cdd883b9f532828011dc5d1a",
        "b5b11107eb7844b4",
        "8c1e29d12e7f14f8",
      ],
      [
        "365a0a8caac417fb61cd3312e3fabb92273fd11102b50dec5e1ad8c6e5f0a742",
        "18bcc61f03a0bd46",
        "5498bb84bb130aa6",
      ],
      [
        "50591ad352d7ab4c8f1fb5aa754b05a6afad6a9d6ebbb08c9c4e72f6ae558608",
        "0eb9412d18c2c515",
        "acb2b65065e36e22",
      ],
    ];
    for (final v in vectors) {
      expect(NanoPow.value(v[0], v[1]), v[2]);
    }
  });

  test("thresholds compare as unsigned 64-bit numbers", () {
    const root = "4270F4FB3A820FE81827065F967A9589DF5CA860443F812D21ECE964AC359E05";
    // value ffffffd79dae6c80: above the receive threshold, below the send threshold
    expect(NanoPow.isValid(root, "7202df8a7c380578", NanoPow.receiveThreshold), isTrue);
    expect(NanoPow.isValid(root, "7202df8a7c380578", NanoPow.sendThreshold), isFalse);
    // value 67608ac527548a21 has the top bit clear
    expect(
      NanoPow.isValid(
        "2ec745b165496e54913868adfb1c50671a6bb91ec1bcdd05256ddf7ebeda40de",
        "3cd6730308c7e6b0",
        "8000000000000000",
      ),
      isFalse,
    );
  });

  test("computes work that reaches the threshold", () async {
    const root = "991CF190094C00F0B68E2E5F75F6BEE95A2E0BD93CEAA4A6734DB9F19B728948";
    const threshold = "ffff000000000000"; // low, so the test is quick
    final work = await NanoPow.compute(root, threshold, workers: 2);
    expect(work, matches(RegExp(r"^[0-9a-f]{16}$")));
    expect(NanoPow.isValid(root, work, threshold), isTrue);
  });

  test("stops when cancelled", () async {
    const root = "991CF190094C00F0B68E2E5F75F6BEE95A2E0BD93CEAA4A6734DB9F19B728948";
    // A threshold no nonce is expected to reach in the test's lifetime.
    final cancel = Future<void>.delayed(const Duration(milliseconds: 200));
    await expectLater(
      NanoPow.compute(root, "ffffffffffffffff", workers: 2, cancel: cancel),
      throwsA(isA<NanoPowCancelled>()),
    );
  });

  test("rejects malformed input", () {
    expect(() => NanoPow.value("00", "0000000000000000"), throwsArgumentError);
    expect(() => NanoPow.value("00" * 32, "123"), throwsArgumentError);
  });
}
