import "package:cake_wallet/nano/nano.dart";
import "package:cake_wallet/utils/payment_request.dart";
import "package:cw_core/erc20_token.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  group("PaymentRequest", () {
    group("Ethereum URIs", () {
      test("extract address and raw token amount from EIP681 Uri with contract", () {
        final uri = Uri.parse(
          "ethereum:0x2791Bca1f2de4661ED88A30C99A7a9449Aa84174@1/transfer?address=0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41&uint256=2000000000000000000",
        );
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.address, "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41");
        expect(paymentRequest.amount, "");
        expect(paymentRequest.rawTokenAmount, "2000000000000000000");
      });

      test("extract address and amount from EIP681 Uri", () {
        final uri = Uri.parse(
          "ethereum:0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41@1?value=2000000000000000000",
        );
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.address, "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41");
        expect(paymentRequest.amount, "2");
      });

      test("extract address and amount from Cake Style Uri", () {
        final uri = Uri.parse("ethereum:0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41@1?amount=2.00");
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.address, "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41");
        expect(paymentRequest.amount, "2.00");
      });

      test("extract address from EIP681 Uri with contract", () {
        final uri = Uri.parse(
          "ethereum:0x2791Bca1f2de4661ED88A30C99A7a9449Aa84174@1/transfer?address=0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41",
        );
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.address, "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41");
        expect(paymentRequest.amount, "");
      });

      test("extract address and raw token amount from EIP681 Uri with contract and no chainId", () {
        final uri = Uri.parse(
          "ethereum:0x1234567890abcdef1234567890abcdef12345678/transfer?address=0xabcdef1234567890abcdef1234567890abcdef12&uint256=1000000000000000000",
        );
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.address, "0xabcdef1234567890abcdef1234567890abcdef12");
        expect(paymentRequest.amount, "");
        expect(paymentRequest.rawTokenAmount, "1000000000000000000");
      });

      test("extract address from minimal EIP681 Uri", () {
        final uri = Uri.parse("ethereum:0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41");
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.address, "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41");
        expect(paymentRequest.amount, "");
      });
    });

    group("Scientific notation amounts", () {
      const btcAddress = "bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq";
      const ethAddress = "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41";

      test("expands a scientific notation amount exactly", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=2.218E-5"));

        expect(paymentRequest.address, btcAddress);
        expect(paymentRequest.amount, "0.00002218");
      });

      test("expands a comma decimal separator in the mantissa", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=2,218e-5"));

        expect(paymentRequest.amount, "0.00002218");
      });

      test("expands positive exponents and drops trailing zeros", () {
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=1.5e2")).amount,
          "150",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=1.000E2")).amount,
          "100",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=2.2180E-5")).amount,
          "0.00002218",
        );
      });

      test("keeps sub-satoshi amounts exact instead of truncating them", () {
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=1E-8")).amount,
          "0.00000001",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=1e-9")).amount,
          "0.000000001",
        );
      });

      test("a zero mantissa is zero whatever the exponent says", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=0e999999"));

        expect(paymentRequest.amount, "0");
      });

      test("leaves negative and out-of-range amounts verbatim for the validator", () {
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=-1.5e2")).amount,
          "-1.5e2",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=1e101")).amount,
          "1e101",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=1e100000")).amount,
          "1e100000",
        );
        final longMantissa = "${"1" * 119}e2";
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=$longMantissa")).amount,
          longMantissa,
        );
      });

      // Regression: in flavors built with --nano the raw conversion
      // heuristic runs for every scheme, and a verbatim out-of-range
      // amount such as "1e100000" parses as Infinity there, where
      // toInt() throws. Non-finite and negative amounts must be left
      // verbatim for the validator, never converted or thrown on.
      test("leaves non-finite and negative amounts verbatim instead of throwing", () {
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=Infinity")).amount,
          "Infinity",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=-Infinity")).amount,
          "-Infinity",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=NaN")).amount,
          "NaN",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=-1e100000")).amount,
          "-1e100000",
        );
        // Even for a nano address, where the raw conversion would
        // otherwise run, these stay verbatim.
        expect(
          PaymentRequest.fromUri(Uri.parse("nano:nano_example?amount=1e100000")).amount,
          "1e100000",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("nano:nano_example?amount=Infinity")).amount,
          "Infinity",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("nano:nano_example?amount=1e101")).amount,
          "1e101",
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("nano:nano_example?amount=-1.5")).amount,
          "-1.5",
        );
      });

      test("leaves a plain decimal amount unchanged", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("bitcoin:$btcAddress?amount=0.00002218"));

        expect(paymentRequest.amount, "0.00002218");
      });

      test("expands the amount param of an ethereum URI", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?amount=2.5e-1"));

        expect(paymentRequest.address, ethAddress);
        expect(paymentRequest.amount, "0.25");
      });

      // Regression: an ERC-681 value is denominated in wei, so 1.5e-1 is
      // 0.15 wei and must be rejected, never expanded into 0.15 ETH.
      test("rejects a sub-wei ERC-681 value instead of expanding it as ETH", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=1.5e-1"));

        expect(paymentRequest.address, ethAddress);
        expect(paymentRequest.amount, "");
      });

      test("rejects an out-of-range ERC-681 value and keeps the address", () {
        final paymentRequest =
            PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=1e999"));

        expect(paymentRequest.address, ethAddress);
        expect(paymentRequest.amount, "");
      });

      // A rejected amount must be distinguishable from no amount at all,
      // so applying the request clears a previously typed amount instead
      // of pairing it with the new address.
      test("marks a rejected ERC-681 amount as amountRejected", () {
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=1.5e-1")).amountRejected,
          isTrue,
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=1e999")).amountRejected,
          isTrue,
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=-5")).amountRejected,
          isTrue,
        );
        final tokenRequest = PaymentRequest.fromUri(Uri.parse(
          "ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer"
          "?address=$ethAddress&uint256=1.5e-1",
        ));
        expect(tokenRequest.amount, "");
        expect(tokenRequest.amountRejected, isTrue);
        // A uint256 that is not a number at all survives normalization as
        // a non-empty raw token amount but resolves to no amount, so it
        // is rejected too and must clear a previously typed amount.
        final unparseableTokenRequest = PaymentRequest.fromUri(Uri.parse(
          "ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer"
          "?address=$ethAddress&uint256=abc",
        ));
        expect(unparseableTokenRequest.amount, "");
        expect(unparseableTokenRequest.amountRejected, isTrue);
      });

      test("does not mark an amount-less or valid ERC-681 URI as amountRejected", () {
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1")).amountRejected,
          isFalse,
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=")).amountRejected,
          isFalse,
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=2000000000000000000"))
              .amountRejected,
          isFalse,
        );
        expect(
          PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=0")).amountRejected,
          isFalse,
        );
        // A parseable raw token amount is usable even though amount is empty.
        expect(
          PaymentRequest.fromUri(Uri.parse(
            "ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer"
            "?address=$ethAddress&uint256=1000000",
          )).amountRejected,
          isFalse,
        );
        // A usable amount param alongside a rejected uint256 still applies.
        final mixed = PaymentRequest.fromUri(Uri.parse(
          "ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer"
          "?address=$ethAddress&uint256=1.5e-1&amount=2.5",
        ));
        expect(mixed.amount, "2.5");
        expect(mixed.amountRejected, isFalse);
      });

      test("copyWith a replacement amount clears amountRejected", () {
        final rejected =
            PaymentRequest.fromUri(Uri.parse("ethereum:$ethAddress@1?value=1.5e-1"));

        expect(rejected.copyWith(amount: "1").amountRejected, isFalse);
        expect(rejected.copyWith(amount: "").amountRejected, isTrue);
        expect(rejected.copyWith(note: "hi").amountRejected, isTrue);
      });

      test("expands a nano amount before the raw conversion heuristic", () {
        // The generated nano.dart initializes these globals in flavors built
        // with --nano (e.g. cakewallet in CI) and leaves them null otherwise,
        // so null them out to pin the expansion itself, independent of the
        // flavor under test. In production the Nano branch then reads the
        // expanded integer as raw and converts it to 1 NANO.
        final previousNano = nano;
        final previousNanoUtil = nanoUtil;
        nano = null;
        nanoUtil = null;
        try {
          final paymentRequest =
              PaymentRequest.fromUri(Uri.parse("nano:nano_example?amount=1e30"));

          expect(paymentRequest.amount, "1${"0" * 30}");
        } finally {
          nano = previousNano;
          nanoUtil = previousNanoUtil;
        }
      });
    });

    group("resolveTokenAmount", () {
      final usdt = Erc20Token(
        name: "Tether",
        symbol: "USDT",
        contractAddress: "0xdAC17F958D2ee523a2206206994597C13D831ec7",
        decimal: 6,
      );
      final dai = Erc20Token(
        name: "Dai",
        symbol: "DAI",
        contractAddress: "0x6B175474E89094C44Da98b954EedeAC495271d0F",
        decimal: 18,
      );

      test("converts the raw uint256 using the token decimals", () {
        final uri = Uri.parse(
          "ethereum:0xdAC17F958D2ee523a2206206994597C13D831ec7@1/transfer?address=0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41&uint256=1000000",
        );
        final paymentRequest = PaymentRequest.fromUri(uri);

        expect(paymentRequest.resolveTokenAmount(usdt), "1");
      });

      test("converts an 18 decimal raw amount unchanged", () {
        final paymentRequest =
            PaymentRequest("addr", "", "", "ethereum", null, rawTokenAmount: "1500000000000000000");

        expect(paymentRequest.resolveTokenAmount(dai), "1.5");
      });

      test("falls back to the legacy 18 decimal reading for implausibly large amounts", () {
        final paymentRequest = PaymentRequest(
          "addr",
          "",
          "",
          "ethereum",
          null,
          rawTokenAmount: "50000000000000000000",
        );

        expect(paymentRequest.resolveTokenAmount(usdt), "50");
      });

      test("prefers the decimal amount over the raw token amount", () {
        final paymentRequest =
            PaymentRequest("addr", "2.5", "", "ethereum", null, rawTokenAmount: "1000000");

        expect(paymentRequest.resolveTokenAmount(usdt), "2.5");
      });

      test("returns null when there is no amount at all", () {
        final paymentRequest = PaymentRequest("addr", "", "", "ethereum", null);

        expect(paymentRequest.resolveTokenAmount(usdt), null);
      });
    });
  });
}
