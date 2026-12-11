import 'dart:convert';

import 'package:cake_wallet/ask_cake/ask_cake_router.dart';
import 'package:cake_wallet/ask_cake/ask_cake_router_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('route strings with to=<address> never leak raw crypto addresses into logs', () {
    const btc = 'bc1qxy2kgdygjrsqtzq2n0yrf2493p83kkfjhx0wlh';
    const eth = '0x742d35Cc6634C0532925a3b844Bc454e4438f44e';
    const xmr =
        '48edfHu7V9Z84YzzMa6fUueoELZ9ZRXq9VetWzYGzKt52XU5xvqgzYnDK9URnRoJMk1j8nLwEVsaSWJ4fhdUyZijBGUicoD';
    const ln = 'lnbc20u1p3xnhl2pp5jptserfk';

    for (final addr in [btc, eth, xmr, ln]) {
      final route = 'send_payment to=$addr amount=0.5';
      final masked = askCakeMaskAddresses(route);
      expect(masked, 'send_payment to=[address] amount=0.5');
      expect(masked, isNot(contains(addr)));
    }
  });

  test('AskCakeRouterStore file manifest metadata is internally consistent', () {
    expect(AskCakeRouterStore.files, hasLength(3));
    for (final f in AskCakeRouterStore.files) {
      expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(f.bytes, greaterThan(0));
    }
    expect(AskCakeRouterStore.downloadBytes, greaterThan(128 * 1024 * 1024));
  });

  test('CoreMlAskCakeRouter.parse handles valid JSON, whitespace, and malformed output safely', () {
    expect(CoreMlAskCakeRouter.parse('{"tool":"wallet_overview"}'), {'tool': 'wallet_overview'});
    expect(
      CoreMlAskCakeRouter.parse('  {"tool":"send_payment","recipient":"Bob","amount":"0.5"} \n'),
      {'tool': 'send_payment', 'recipient': 'Bob', 'amount': '0.5'},
    );
    final bad = CoreMlAskCakeRouter.parse('{"tool":');
    expect(bad['tool'], 'general_question');
    expect(bad['_bad'], '{"tool":');
    final noTool = CoreMlAskCakeRouter.parse(jsonEncode({'foo': 'bar'}));
    expect(noTool['tool'], 'general_question');
  });
}
