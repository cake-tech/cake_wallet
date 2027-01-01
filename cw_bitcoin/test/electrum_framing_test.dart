import "dart:convert";
import "dart:io";

import "package:cw_bitcoin/electrum.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:flutter_test/flutter_test.dart";

/// Answers the first request with [pieces], each sent as its own TCP segment.
Future<ServerSocket> _server(List<String> Function(dynamic request) pieces) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((c) {
    c.setOption(SocketOption.tcpNoDelay, true);
    c.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((l) async {
      for (final piece in pieces(json.decode(l))) {
        c.add(latin1.encode(piece));
        await c.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }, onError: (_) {});
  });
  return server;
}

Future<ElectrumClient> _connect(ServerSocket server) async {
  final client = ElectrumClient();
  await client.connectToUri(Uri.parse("tcp://127.0.0.1:${server.port}"), useSSL: false);
  return client;
}

void main() {
  setUp(() => CakeTor.instance = CakeTorDisabled());

  test("a batch reply that arrives one element at a time is complete", () async {
    final server = await _server((r) => [
          "[",
          '{"jsonrpc":"2.0","id":"${r[0]["id"]}","result":[]}',
          ',{"jsonrpc":"2.0","id":"${r[1]["id"]}","result":[]}',
          "]\n",
        ]);
    final client = await _connect(server);

    final result = await client.getBatchHistory(["aa", "bb"], timeout: 2000);

    expect(result, {"aa": isEmpty, "bb": isEmpty});
    await client.close();
    await server.close();
  });

  test("a reply split around digits keeps them", () async {
    final server = await _server((r) => [
          '{"jsonrpc":"2.0","id":"${r["id"]}","result":"a9',
          "42",
          'c01b"}\n',
        ]);
    final client = await _connect(server);

    expect(await client.getTransactionHex(hash: "aa"), "a942c01b");
    await client.close();
    await server.close();
  });

  test("a reply that starts behind an undecodable line is complete", () async {
    final server = await _server((r) => [
          '\xff\n{"jsonrpc":"2.0","id":"${r["id"]}","result":"a9',
          '42"}\n',
        ]);
    final client = await _connect(server);

    expect(await client.getTransactionHex(hash: "aa"), "a942");
    await client.close();
    await server.close();
  });
}
