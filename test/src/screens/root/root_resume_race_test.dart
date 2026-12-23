import "dart:async";

import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/core/node_switching_service.dart";
import "package:cake_wallet/core/trade_monitor.dart";
import "package:cake_wallet/src/screens/root/root.dart";
import "package:cake_wallet/src/screens/wallet_connect/services/bottom_sheet_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/authentication_store.dart";
import "package:cake_wallet/view_model/link_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:trezor_connect/trezor_connect.dart";

class _MockAuthService extends Mock implements AuthService {}

class _MockAppStore extends Mock implements AppStore {}

class _MockLinkViewModel extends Mock implements LinkViewModel {}

class _MockTradeMonitor extends Mock implements TradeMonitor {}

class _MockNodeSwitchingService extends Mock implements NodeSwitchingService {}

class _MockTrezorConnect extends Mock implements TrezorConnect {}

void main() {
  late _MockAuthService authService;
  late List<Completer<bool>> requireAuthChecks;

  setUp(() {
    authService = _MockAuthService();
    requireAuthChecks = [];
    when(() => authService.requireAuth()).thenAnswer((_) {
      final completer = Completer<bool>();
      requireAuthChecks.add(completer);
      return completer.future;
    });
  });

  Future<RootState> pumpUnlockedApp(WidgetTester tester) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    final nodeSwitchingService = _MockNodeSwitchingService();
    when(nodeSwitchingService.performHealthCheck).thenAnswer((_) async {});

    final rootKey = GlobalKey<RootState>();
    await tester.pumpWidget(
      Root(
        key: rootKey,
        authenticationStore: AuthenticationStore()..allowed(),
        appStore: _MockAppStore(),
        navigatorKey: navigatorKey,
        authService: authService,
        linkViewModel: _MockLinkViewModel(),
        tradeMonitor: _MockTradeMonitor(),
        nodeSwitchingService: nodeSwitchingService,
        trezorConnect: _MockTrezorConnect(),
        quickActionsStream: const Stream.empty(),
        bottomSheetService: BottomSheetServiceImpl(),
        child: MaterialApp(
          navigatorKey: navigatorKey,
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text("unlock")),
          ),
          home: const Scaffold(body: Text("dashboard")),
        ),
      ),
    );
    await tester.pump();

    final root = rootKey.currentState!;
    addTearDown(() => WidgetsBinding.instance.removeObserver(root));
    return root;
  }

  Future<void> background(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  Future<void> resume(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  // Notification shade / system dialog / focus change: the app never
  // reaches hidden or paused, it only goes inactive and back.
  Future<void> shadeCycle(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  // Completing a check only queues its result handler as a microtask, and
  // Root pushes the unlock route from a post-frame callback in build().
  // So mounting the route takes three frames after the completion: one
  // pump flushes the microtask (setState), the next builds and runs the
  // post-frame pushNamed, and only the frame after that builds the
  // route's page. A final timed pump finishes the 300ms route
  // transition so exactly one unlock page is in the tree. Two plain
  // pumps stop one frame short and find no unlock text at all.
  Future<void> pumpRouteFrames(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  // Popping likewise needs the reverse transition to finish before the
  // old unlock page leaves the tree and the deferred re-check it
  // triggers can be observed without the old page still matching.
  Future<void> popUnlockRoute(WidgetTester tester) async {
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
  }

  // The initial check's result is applied from a post-frame callback,
  // which does not schedule a frame by itself; schedule one explicitly
  // so _requestAuth is really cleared before the test proceeds.
  Future<void> completeInitialCheck(WidgetTester tester) async {
    requireAuthChecks.single.complete(false);
    await tester.pump();
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();
  }

  // Desktop minimize / hidden tab: inactive -> hidden, never paused,
  // and back through inactive to resumed.
  Future<void> minimize(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  Future<void> restore(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  testWidgets("a stale 'no PIN due' result cannot release a newer lock", (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    // Initial check: no PIN due, dashboard visible.
    await completeInitialCheck(tester);
    expect(find.text("dashboard"), findsOneWidget);

    // First resume starts a slow check that will answer "no PIN due"...
    await background(tester);
    await resume(tester);
    final staleCheck = requireAuthChecks.last;

    // ...but the app backgrounds and resumes again before it answers, and
    // the newer check requires the PIN.
    await background(tester);
    await resume(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);

    // The stale answer arrives last and must be ignored: the unlock route
    // stays up and the app stays inactive.
    staleCheck.complete(false);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });

  testWidgets("a PIN-due resume while the unlock route is open is not lost on close",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);

    // Background/resume with the PIN due: the unlock route opens.
    await background(tester);
    await resume(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);

    // Background/resume again while the unlock route is still open. Its
    // "PIN due" result cannot be applied under the open route...
    await background(tester);
    await resume(tester);
    final checksBeforeClose = requireAuthChecks.length;
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);

    // ...but if the route then closes without a successful authentication,
    // the deferred check is re-run instead of the due PIN being lost.
    await popUnlockRoute(tester);
    expect(requireAuthChecks.length, checksBeforeClose + 1);

    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });

  testWidgets("a fresh 'no PIN due' result on resume releases the dashboard", (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);

    await background(tester);
    expect(inactiveEvents.last, isTrue);

    await resume(tester);
    requireAuthChecks.last.complete(false);
    await tester.pump();
    await tester.pump();

    expect(find.text("dashboard"), findsOneWidget);
    expect(find.text("unlock"), findsNothing);
    expect(inactiveEvents.last, isFalse);
  });

  testWidgets("a PIN-due inactive/resumed cycle without hidden or paused does not lock",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    expect(find.text("dashboard"), findsOneWidget);

    // Pulling the notification shade (or a system dialog / focus change)
    // is inactive -> resumed with no hidden/paused in between. Even when the
    // check says the PIN is due, as it always does with the "always"
    // timeout, returning must not lock the app.
    await shadeCycle(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);

    expect(find.text("dashboard"), findsOneWidget);
    expect(find.text("unlock"), findsNothing);
    expect(inactiveEvents, isNot(contains(true)));

    // A real backgrounding afterwards still locks on resume.
    await background(tester);
    await resume(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);

    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });

  testWidgets("a shade cycle while the unlock route is open still re-locks on close",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);

    // Background/resume with the PIN due: the unlock route opens.
    await background(tester);
    await resume(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);

    // A shade cycle while the route is open defers its check; closing
    // the route without a successful authentication re-runs it and the
    // due PIN re-locks instead of being lost.
    await shadeCycle(tester);
    final checksBeforeClose = requireAuthChecks.length;
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);

    await popUnlockRoute(tester);
    expect(requireAuthChecks.length, checksBeforeClose + 1);

    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });

  testWidgets("a PIN-due hidden/resumed cycle without paused locks (desktop minimize)",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    expect(find.text("dashboard"), findsOneWidget);

    // Minimizing a desktop window (or hiding a web tab) is
    // inactive -> hidden and never reaches paused, which is
    // iOS/Android only. Hidden is real backgrounding, so it arms the
    // lock even though no unlock route opens while hidden.
    await minimize(tester);
    expect(inactiveEvents.last, isTrue);
    expect(find.text("unlock"), findsNothing);

    // Restoring the window with the PIN due locks, exactly as a
    // paused/resumed cycle does on mobile.
    await restore(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);

    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });
}
