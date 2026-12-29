import "dart:async";
import "dart:io";

import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_core/node.dart";
import "package:cw_core/sync_status.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_core/utils/tor/disabled.dart";
import "package:cw_core/utils/tor/socks.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart";
import "package:shared_preferences/shared_preferences.dart";

import "helpers/fake_electrum_server.dart";
import "helpers/fakes.dart";
import "helpers/fixtures.dart";

const _addressCount = 3;

Future<FakeElectrumServer> _startNode({int port = 0, bool dropOnBatch = false}) =>
    FakeElectrumServer.start(
      port: port,
      dropOnBatch: dropOnBatch,
      // A block height gets a sync past its first step, and a balance lets it finish.
      result: (method) => switch (method) {
        "blockchain.headers.subscribe" => '{"height":800000}',
        "blockchain.scripthash.get_balance" => '{"confirmed":0,"unconfirmed":0}',
        _ => "null",
      },
    );

/// Accepts connections and never answers, so a TLS handshake to it never finishes.
Future<ServerSocket> _silentServer(List<Socket> accepted) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((c) {
    accepted.add(c);
    c.listen((_) {}, onError: (_) {});
  });
  return server;
}

/// SOCKS5 stand-in for Tor that sends every CONNECT to 127.0.0.1:[targetPort].
Future<ServerSocket> _fakeTor(int targetPort, {required void Function() onConnect}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((c) {
    var stage = 0;
    Socket? upstream;
    c.listen(
      (data) async {
        if (stage == 0) {
          stage = 1;
          c.add([0x05, 0x00]);
        } else if (stage == 1) {
          stage = 2;
          onConnect();
          c.add([0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
          upstream = await Socket.connect(InternetAddress.loopbackIPv4, targetPort);
          upstream!.listen(c.add, onDone: () => c.destroy(), onError: (_) {});
        } else {
          upstream?.add(data);
        }
      },
      onError: (_) {},
      onDone: () => upstream?.destroy(),
    );
  });
  return server;
}

Node _node(int port, {bool useSSL = false}) =>
    Node(uri: "127.0.0.1:$port", type: WalletType.bitcoin, useSSL: useSSL);

ElectrumWallet _wallet() {
  final walletInfo = testWalletInfo("connection_test");
  return testElectrumWallet(walletInfo: walletInfo)
    ..walletAddresses = TestBitcoinAddresses(
      walletInfo,
      masterHd: testMaster,
      records: testRecords(testP2wpkhAddresses("m/84'/0'/0'/0", _addressCount)),
    );
}

Future<void> _waitFor(bool Function() done, Duration max) async {
  final end = DateTime.now().add(max);
  while (!done() && DateTime.now().isBefore(end)) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
}

bool _connectedTo(ElectrumWallet wallet, int port) =>
    wallet.syncStatus is ConnectedSyncStatus &&
    wallet.electrumClient.isConnected &&
    wallet.electrumClient.uri?.port == port;

void main() {
  setUpAll(openTestDatabase);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CakeTor.instance = CakeTorDisabled();
  });

  test("a node that refuses the connection ends in Lost connection, not Connecting", () async {
    final wallet = _wallet();

    await wallet.connectToNode(node: _node(await refusedPort()));

    expect(wallet.syncStatus, isA<LostConnectionSyncStatus>());
    await wallet.close();
  });

  test(
    "after a failed connect, the wallet retries and connects once the node is back",
    () async {
      final port = await refusedPort();
      final wallet = _wallet();
      await wallet.connectToNode(node: _node(port));

      final node = await _startNode(port: port);
      await _waitFor(() => _connectedTo(wallet, port), const Duration(seconds: 15));

      expect(_connectedTo(wallet, port), isTrue);
      await wallet.close();
      await node.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    "selecting another node while a connect hangs connects to it right away",
    () async {
      final accepted = <Socket>[];
      final stalled = await _silentServer(accepted);
      final good = await _startNode();
      final wallet = _wallet();

      unawaited(wallet.connectToNode(node: _node(stalled.port, useSSL: true)));
      await _waitFor(() => accepted.isNotEmpty, const Duration(seconds: 3));
      expect(wallet.syncStatus, isA<ConnectingSyncStatus>());

      await wallet.connectToNode(node: _node(good.port));
      await _waitFor(() => _connectedTo(wallet, good.port), const Duration(seconds: 8));

      expect(_connectedTo(wallet, good.port), isTrue);
      await wallet.close();
      await good.close();
      await stalled.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    "selecting the same node again while connecting does not start a second connect",
    () async {
      final accepted = <Socket>[];
      final stalled = await _silentServer(accepted);
      final wallet = _wallet();
      final node = _node(stalled.port, useSSL: true);

      unawaited(wallet.connectToNode(node: node));
      await _waitFor(() => accepted.isNotEmpty, const Duration(seconds: 3));
      unawaited(wallet.connectToNode(node: node));
      await Future.delayed(const Duration(seconds: 1));

      expect(accepted, hasLength(1));
      await wallet.close();
      await stalled.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    "turning Tor on while connecting reconnects through Tor",
    () async {
      final accepted = <Socket>[];
      final silent = await _silentServer(accepted);
      final good = await _startNode();
      var torConnects = 0;
      final tor = await _fakeTor(good.port, onConnect: () => torConnects++);
      final wallet = _wallet();
      final node = _node(silent.port);

      // Plain TCP to a server that never answers: the wallet stays on Connecting.
      await wallet.connectToNode(node: node);
      expect(wallet.syncStatus, isA<ConnectingSyncStatus>());

      CakeTor.instance = CakeTorSocks(tor.port);
      await wallet.connectToNode(node: node);

      expect(torConnects, 1);
      await _waitFor(() => wallet.syncStatus is ConnectedSyncStatus, const Duration(seconds: 8));
      expect(wallet.syncStatus, isA<ConnectedSyncStatus>());
      await wallet.close();
      await tor.close();
      await good.close();
      await silent.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test("app resume with an unreachable node does not start a sync", () async {
    final wallet = _wallet();
    await wallet.connectToNode(node: _node(await refusedPort()));
    final statuses = <SyncStatus>[];
    final dispose = reaction((_) => wallet.syncStatus, statuses.add);

    await wallet.checkSocketHealth();

    dispose();
    expect(statuses.whereType<SyncronizingSyncStatus>(), isEmpty);
    expect(wallet.syncStatus, isA<LostConnectionSyncStatus>());
    await wallet.close();
  });

  test(
    "app resume on an unresponsive session re-subscribes the addresses",
    () async {
      final node = await _startNode();
      final wallet = _wallet();
      await wallet.connectToNode(node: _node(node.port));
      await _waitFor(() => _connectedTo(wallet, node.port), const Duration(seconds: 8));
      await wallet.subscribeForUpdates();
      await Future.delayed(const Duration(milliseconds: 300));
      final firstSession = node.subscribes;
      expect(firstSession, greaterThanOrEqualTo(_addressCount));

      // The fake answers server.version with null, which the health check treats as a dead
      // session: it reconnects and starts a sync.
      unawaited(wallet.checkSocketHealth());
      await _waitFor(() => node.subscribes == 2 * firstSession, const Duration(seconds: 8));

      expect(node.subscribes, 2 * firstSession);
      await wallet.close();
      await node.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    "a closed wallet does not reconnect on its own",
    () async {
      final port = await refusedPort();
      final wallet = _wallet();
      await wallet.connectToNode(node: _node(port)); // fails, so a retry is scheduled
      await wallet.close();

      final node = await _startNode(port: port);
      await Future.delayed(const Duration(seconds: 7)); // past the 5 s retry

      expect(wallet.electrumClient.isConnected, isFalse);
      await node.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    "closing a wallet while it syncs does not reconnect it",
    () async {
      final node = await _startNode();
      final wallet = _wallet();
      await wallet.connectToNode(node: _node(node.port));
      await _waitFor(() => _connectedTo(wallet, node.port), const Duration(seconds: 8));

      unawaited(wallet.startSync());
      await Future.delayed(const Duration(milliseconds: 200));
      await wallet.close();
      // close() drops the client callback, so the in-flight sync can leave
      // status at Synchronizing. The closed wallet still must not reconnect.
      await _waitFor(
        () => !wallet.electrumClient.isConnected,
        const Duration(seconds: 20),
      );
      expect(wallet.electrumClient.isConnected, isFalse);
      await Future.delayed(const Duration(seconds: 7)); // past the 5 s retry

      expect(wallet.electrumClient.isConnected, isFalse);
      await node.close();
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test(
    "switching between two working nodes subscribes the addresses on the new node",
    () async {
      final a = await _startNode();
      final b = await _startNode();
      final wallet = _wallet();

      await wallet.connectToNode(node: _node(a.port));
      await _waitFor(() => _connectedTo(wallet, a.port), const Duration(seconds: 8));
      await wallet.subscribeForUpdates(); // what startSync does once connected
      await Future.delayed(const Duration(milliseconds: 300));
      expect(a.subscribes, greaterThanOrEqualTo(_addressCount));

      await wallet.connectToNode(node: _node(b.port));
      await _waitFor(() => _connectedTo(wallet, b.port), const Duration(seconds: 8));
      await wallet.subscribeForUpdates();
      await Future.delayed(const Duration(milliseconds: 300));

      expect(b.subscribes, a.subscribes);
      await wallet.close();
      await a.close();
      await b.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    "a node that drops the connection on the batch check is reconnected, not shown as synced",
    () async {
      final node = await _startNode(dropOnBatch: true);
      final wallet = _wallet();
      final syncedWhileDisconnected = <bool>[];
      // The app starts a sync on every Connected status (on_wallet_sync_status_change.dart).
      final dispose = reaction((_) => wallet.syncStatus, (status) {
        if (status is ConnectedSyncStatus) {
          unawaited(wallet.startSync());
        }
        if (status is SyncedSyncStatus) {
          syncedWhileDisconnected.add(!wallet.electrumClient.isConnected);
        }
      });

      await wallet.connectToNode(node: _node(node.port));
      await _waitFor(
        () => wallet.syncStatus is SyncedSyncStatus && wallet.electrumClient.isConnected,
        const Duration(seconds: 30),
      );

      dispose();
      expect(syncedWhileDisconnected, [false]);
      expect(node.batches, 1);
      await wallet.close();
      await node.close();
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
