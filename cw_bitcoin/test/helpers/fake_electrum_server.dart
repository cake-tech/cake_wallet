import "dart:convert";
import "dart:io";

/// Answers every request with [result]; batches go unanswered or, with [dropOnBatch], cut the line.
class FakeElectrumServer {
  FakeElectrumServer._(this._server);

  final ServerSocket _server;
  final clients = <Socket>[];
  int subscribes = 0;
  int batches = 0;

  /// [closeDelay]: after the client closes its side, wait this long before closing ours.
  static Future<FakeElectrumServer> start({
    int port = 0,
    bool dropOnBatch = false,
    Duration closeDelay = Duration.zero,
    String Function(String method)? result,
  }) async {
    final fake = FakeElectrumServer._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, port),
    );
    fake._server.listen((c) {
      fake.clients.add(c);
      c.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen(
        (line) {
          final request = json.decode(line);
          if (request is! Map) {
            fake.batches++;
            if (dropOnBatch) {
              c.destroy();
            }
            return;
          }
          final method = request["method"] as String;
          if (method == "blockchain.scripthash.subscribe") {
            fake.subscribes++;
          }
          final answer = result?.call(method) ?? "null";
          c.write('{"jsonrpc":"2.0","result":$answer,"id":${json.encode(request["id"])}}\n');
        },
        onDone: () => Future.delayed(closeDelay, () => c.destroy()),
        onError: (_) {},
      );
    });
    return fake;
  }

  int get port => _server.port;

  Uri get uri => Uri.parse("tcp://127.0.0.1:$port");

  Future<void> close() => _server.close();
}

Future<int> refusedPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}
