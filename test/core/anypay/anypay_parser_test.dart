import "package:cake_wallet/core/anypay/anypay_models.dart";
import "package:cake_wallet/core/anypay/anypay_parser.dart";
import "package:cake_wallet/utils/payment_request.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  const recipient = "0xCfc1650da7C961FD82998e7e30ca5f699D0aBf41";
  const usdtEthContract = "0xdAC17F958D2ee523a2206206994597C13D831ec7";

  group("chain binding", () {
    test("explicit ethereum chain binds explicitly", () {
      final request = AnyPayParser.fromRaw(
        "ethereum:$recipient@8453?value=1e18",
      );

      expect(request.chainBinding, isA<ExplicitEvmChain>());
      expect((request.chainBinding as ExplicitEvmChain).chainId, 8453);
    });

    test("ethereum without a chain id stays chainless", () {
      final request = AnyPayParser.fromRaw(
        "ethereum:$usdtEthContract/transfer?address=$recipient&uint256=1000000",
      );

      expect(request.chainBinding, isA<ChainlessEvm>());
      expect(request.hasContract, true);
    });

    test("non evm schemes bind no evm chain", () {
      final request = AnyPayParser.fromRaw(
        "bitcoin:bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq",
      );

      expect(request.chainBinding, isA<NoEvmBinding>());
    });

    test("raw evm addresses bind no evm chain", () {
      final request = AnyPayParser.fromRaw(recipient);

      expect(request.chainBinding, isA<NoEvmBinding>());
      expect(request.detection.isValid, true);
    });

    test("an evm chain scheme binds its chain explicitly", () {
      final request = AnyPayParser.fromRaw("polygon:$recipient");

      expect((request.chainBinding as ExplicitEvmChain).chainId, 137);
    });

    test("a wallet-suffixed ethereum scheme is read as ethereum", () {
      final request = AnyPayParser.fromRaw("ethereum-wallet:$recipient@137?value=1e18");

      expect(request.rawInput, "ethereum:$recipient@137?value=1e18");
      expect((request.chainBinding as ExplicitEvmChain).chainId, 137);
      expect(request.detection.detectedWalletType, WalletType.polygon);
    });

    test("a wallet-suffixed evm chain scheme binds its chain explicitly", () {
      final request = AnyPayParser.fromRaw("polygon-wallet:$recipient");

      expect(request.rawInput, "polygon:$recipient");
      expect((request.chainBinding as ExplicitEvmChain).chainId, 137);
    });

    test("input without a wallet-suffixed scheme is kept as given", () {
      const input = "Ethereum:$recipient@1?value=1e18";

      expect(AnyPayParser.fromRaw(input).rawInput, input);
    });

    test("a wallet-suffixed scheme changes only the scheme of the input", () {
      final request = AnyPayParser.fromRaw("Ethereum-Wallet:$recipient?message=coffee for two");

      expect(request.rawInput, "ethereum:$recipient?message=coffee for two");
    });

    test("a wallet link that carries keys is read as empty input", () {
      final walletLinks = [
        "monero-wallet:?seed=abandon%20ability&height=1",
        "nano-wallet:?hexSeed=4c0883a6",
        "monero-wallet:467iotZU5tvG26k2xdZWkJ7gwATFVhfbuV3yDoWx5jHoPwxEi4f5BuJQwkP6GpCb1sZvUVB7nbSk"
            "gEuW8NKrh9KKRRga5qz?spend_key=ab&view_key=cd&height=12345",
        "ethereum-wallet:$recipient@137?value=1e18&private_key=0x4c0883a6",
      ];

      for (final walletLink in walletLinks) {
        final request = AnyPayParser.fromRaw(walletLink);

        expect(request.rawInput, isEmpty, reason: walletLink);
        expect(request.address, isEmpty, reason: walletLink);
        expect(request.amount, isEmpty, reason: walletLink);
        expect(request.detection.isValid, false, reason: walletLink);
      }
    });

    test("a payment link with a bare scheme stays a payment when it carries a seed", () {
      const link = "ethereum:$recipient@137?seed=x";
      final request = AnyPayParser.fromRaw(link);

      expect(request.rawInput, link);
      expect(request.address, recipient);
      expect(request.detection.chainId, 137);
    });

    test("a wallet link whose parameters can't be decoded doesn't throw", () {
      expect(() => AnyPayParser.fromRaw("monero-wallet:x?seed=%FF"), returnsNormally);
    });
  });

  group("payment request reconstruction", () {
    test("an explicit chain request keeps its chain and raw amount", () {
      final original = PaymentRequest.fromUri(
        Uri.parse("ethereum:$usdtEthContract@8453/transfer?address=$recipient&uint256=3000000"),
      );

      final request = AnyPayParser.fromPaymentRequest(original);

      expect(request.rawInput.contains("@8453"), true);
      expect(request.paymentRequest.rawTokenAmount, "3000000");
      expect((request.chainBinding as ExplicitEvmChain).chainId, 8453);
    });

    test("a chainless request rebuilds with a placeholder but keeps the chainless binding", () {
      final original = PaymentRequest.fromUri(
        Uri.parse("ethereum:$usdtEthContract/transfer?address=$recipient&uint256=1000000"),
      );

      final request = AnyPayParser.fromPaymentRequest(original);

      expect(request.rawInput.contains("@1/"), true);
      expect(request.chainBinding, isA<ChainlessEvm>());
      expect(request.detection.isValid, true);
    });

    test("a tron token request keeps its contract on the payment request", () {
      final original = PaymentRequest.fromUri(
        Uri.parse("tron:TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t?token=TTokenContract111111111111111111"),
      );

      final request = AnyPayParser.fromPaymentRequest(original);

      expect(request.contractAddress, "TTokenContract111111111111111111");
      expect(request.chainBinding, isA<NoEvmBinding>());
    });

    test("a non evm request rebuilds scheme address and amount", () {
      final original = PaymentRequest("someaddress", "1.25", "", "monero", null);

      final request = AnyPayParser.fromPaymentRequest(original);

      expect(request.rawInput, "monero:someaddress?amount=1.25");
    });

    test("a lightning request passes the invoice through untouched", () {
      final original = PaymentRequest("lnbc1invoice", "", "", "lightning", null);

      final request = AnyPayParser.fromPaymentRequest(original);

      expect(request.rawInput, "lnbc1invoice");
    });
  });
}
