import "package:cake_wallet/buy/dfx/dfx_payment_methods.dart";
import "package:flutter_test/flutter_test.dart";

const _eur = {"name": "EUR", "sellable": true, "cardSellable": false, "instantSellable": true};
const _chf = {"name": "CHF", "sellable": true, "cardSellable": false, "instantSellable": false};
const _xmr = {"dexName": "XMR", "sellable": true, "cardSellable": false, "instantSellable": false};
const _sol = {"dexName": "SOL", "sellable": false, "cardSellable": false, "instantSellable": false};

void main() {
  test("offers only bank transfer when selling monero for euro or swiss franc", () {
    expect(dfxSellPaymentMethods(_eur, _xmr), ["Bank"]);
    expect(dfxSellPaymentMethods(_chf, _xmr), ["Bank"]);
  });

  test("offers card and instant only when both the currency and the asset allow them", () {
    const fiat = {"cardSellable": true, "instantSellable": true};
    const asset = {"sellable": true, "cardSellable": true, "instantSellable": true};

    expect(dfxSellPaymentMethods(fiat, asset), ["Bank", "Card", "Instant"]);
    expect(dfxSellPaymentMethods(fiat, {...asset, "cardSellable": false}), ["Bank", "Instant"]);
    expect(dfxSellPaymentMethods({...fiat, "instantSellable": false}, asset), ["Bank", "Card"]);
  });

  test("offers nothing for an asset DFX does not buy", () {
    expect(dfxSellPaymentMethods(_eur, _sol), isEmpty);
    expect(dfxSellPaymentMethods(_eur, {}), isEmpty);
  });

  test("keeps bank transfer when DFX does not list the currency", () {
    expect(dfxSellPaymentMethods({}, _xmr), ["Bank"]);
  });
}
