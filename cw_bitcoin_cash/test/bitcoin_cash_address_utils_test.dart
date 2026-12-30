import "package:cw_bitcoin_cash/cw_bitcoin_cash.dart";
import "package:flutter_test/flutter_test.dart";

// The vectors of the CashTokens specification:
// https://github.com/cashtokens/cashtokens#cashaddress-token-support
void main() {
  test("a P2PKH address has a token-aware form", () {
    expect(
      AddressUtils.toTokenAddress("bitcoincash:qr6m7j9njldwwzlg9v7v53unlr4jkmx6eylep8ekg2"),
      "bitcoincash:zr6m7j9njldwwzlg9v7v53unlr4jkmx6eycnjehshe",
    );
  });

  group("a token recipient", () {
    for (final address in [
      "bitcoincash:zr6m7j9njldwwzlg9v7v53unlr4jkmx6eycnjehshe",
      "zr6m7j9njldwwzlg9v7v53unlr4jkmx6eycnjehshe",
      "bitcoincash:rpawqn2h74a4t50phuza84kdp3794pq3cct3k50p0y",
      "bitcoincash:rvqqqqqqqqqqqqqqqqqqqqqqzg69v7ysqqqqqqqqqqqqqqqqqqqqqn9alsp2y",
    ]) {
      test("can be $address", () {
        expect(AddressUtils.parseTokenAddress(address).addressProgram, isNotEmpty);
      });
    }

    for (final address in [
      // No support for tokens
      "bitcoincash:qr6m7j9njldwwzlg9v7v53unlr4jkmx6eylep8ekg2",
      "bitcoincash:ppawqn2h74a4t50phuza84kdp3794pq3ccvm92p8sh",
      // Wrong checksum
      "bitcoincash:zr6m7j9njldwwzlg9v7v53unlr4jkmx6eycnjehshf",
      // Another network
      "bchtest:zr6m7j9njldwwzlg9v7v53unlr4jkmx6eycnjehshe",
      "1BpEi6DfDAUFd7GtittLSdBeYJvcoaVggu",
      "",
    ]) {
      test("can't be '$address'", () {
        expect(() => AddressUtils.parseTokenAddress(address),
            throwsA(isA<BitcoinCashTokenAddressException>()));
      });
    }
  });
}
