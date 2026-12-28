import "package:cw_core/erc20_token.dart";
import "package:cw_evm/evm_chain_transaction_info.dart";
import "package:flutter_test/flutter_test.dart";

/// A transaction as it is persisted: the contract address is stored, but the
/// currency the amount is denominated in is not.
Map<String, dynamic> persisted({required String contract, String symbol = "USDC"}) => {
      "id": "0xabc",
      "height": 100,
      "amount": "1000000",
      "exponent": 6,
      "fee": "21000",
      "direction": 0,
      "date": DateTime(2026, 1, 1).millisecondsSinceEpoch,
      "isPending": false,
      "confirmations": 12,
      "tokenSymbol": symbol,
      "to": "0xto",
      "from": "0xfrom",
      "contractAddress": contract,
    };

void main() {
  group("EVMChainTransactionInfo.fromJson", () {
    test("keeps the persisted contract, symbol, and decimals", () {
      final tx = EVMChainTransactionInfo.fromJson(persisted(contract: "0xUSDC"), 1);

      expect(tx.contractAddress, "0xUSDC");
      expect(tx.tokenSymbol, "USDC");
      expect(tx.exponent, 6);
      expect(tx.amount.currency.symbol, "USDC");
      expect(tx.amount.currency.decimals, 6);
      expect(tx.amount.currency, isA<Erc20Token>());
    });

    test("decimals survive when the persisted exponent is present", () {
      final tx = EVMChainTransactionInfo.fromJson(
        persisted(contract: "0xUSDC"),
        1,
      );

      expect(tx.amount.currency.decimals, 6);
      expect(tx.amount.amount, BigInt.from(1000000));
    });

    test("the chain's native symbol is restored with an empty contract", () {
      final tx = EVMChainTransactionInfo.fromJson(persisted(contract: "", symbol: "ETH"), 1);

      expect(tx.tokenSymbol, "ETH");
      expect(tx.contractAddress, "");
      expect(tx.amount.currency.symbol, "ETH");
      expect(tx.amount.currency.decimals, 6);
    });
  });
}
