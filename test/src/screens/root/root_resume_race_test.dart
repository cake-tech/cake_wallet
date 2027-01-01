import "dart:async";

import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/core/node_switching_service.dart";
import "package:cake_wallet/core/trade_monitor.dart";
import "package:cake_wallet/src/screens/auth/auth_page.dart";
import "package:cake_wallet/src/screens/root/root.dart";
import "package:cake_wallet/src/screens/wallet_connect/services/bottom_sheet_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/authentication_store.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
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

class _MockSettingsStore extends Mock implements SettingsStore {}

class _MockThemeStore extends Mock implements ThemeStore {}

class _MockAuthPageState extends Mock implements AuthPageState<AuthPage> {
  // Mock.toString has fewer named arguments than Diagnosticable.toString,
  // which AuthPageState inherits through State.
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => "_MockAuthPageState";
}

void main() {
  late _MockAuthService authService;
  late List<Completer<bool>> requireAuthChecks;
  late OnAuthenticationFinished? unlockCallback;

  setUp(() {
    authService = _MockAuthService();
    requireAuthChecks = [];
    unlockCallback = null;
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

    // A successful unlock reads the TOTP setting and the theme mode;
    // no TOTP page, and a fixed theme so _reset schedules no timer.
    final settingsStore = _MockSettingsStore();
    when(() => settingsStore.useTOTP2FA).thenReturn(false);
    when(() => settingsStore.shouldRequireTOTP2FAForAccessingWallet).thenReturn(false);
    final themeStore = _MockThemeStore();
    when(() => themeStore.themeMode).thenReturn(ThemeMode.light);
    final appStore = _MockAppStore();
    when(() => appStore.settingsStore).thenReturn(settingsStore);
    when(() => appStore.themeStore).thenReturn(themeStore);

    final rootKey = GlobalKey<RootState>();
    await tester.pumpWidget(
      Root(
        key: rootKey,
        authenticationStore: AuthenticationStore()..allowed(),
        appStore: appStore,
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
          onGenerateRoute: (settings) {
            // Root passes its on-authentication-finished callback as the
            // unlock route's arguments; capture it so a test can report
            // a successful authentication.
            final arguments = settings.arguments;
            if (arguments is OnAuthenticationFinished) {
              unlockCallback = arguments;
            }
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => const Scaffold(body: Text("unlock")),
            );
          },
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
  // Root pushes the unlock route from a post-frame callback in build(),
  // so mounting the route takes several frames after the completion:
  // one pump flushes the microtask (setState), the next builds and runs
  // the post-frame pushNamed, and only the frame after that builds the
  // route's page and starts its transition. Fixed pump counts stop
  // short of that sequence -- in CI a 400ms timed pump still left the
  // previous unlock page in the tree next to the new one, and left a
  // popped page behind after a clean authentication -- so settle until
  // no frame is scheduled instead of guessing the frame count. That
  // runs the microtask, the build, the push and the whole transition,
  // and likewise finishes a reverse transition still pending from an
  // earlier pop, so exactly the routes that should exist are in the
  // tree when a test asserts.
  Future<void> pumpRouteFrames(WidgetTester tester) async {
    await tester.pumpAndSettle();
  }

  // Popping likewise needs the reverse transition to finish and the
  // overlay entry to be removed before the old unlock page leaves the
  // tree; settle for the same reason as above. If the app is
  // backgrounded and frames are suppressed, settling returns with the
  // route still closing, as in a real backgrounded app, and the settle
  // on the visible return finishes removing it.
  Future<void> popUnlockRoute(WidgetTester tester) async {
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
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

  // Becoming visible again without gaining focus: hidden -> inactive,
  // and it stays there until the window/tab is focused. From paused
  // the chain passes through hidden first.
  Future<void> becomeVisibleUnfocused(WidgetTester tester) async {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
  }

  Future<void> openUnlockRoute(WidgetTester tester) async {
    await background(tester);
    await resume(tester);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);
    expect(find.text("unlock"), findsOneWidget);
  }

  // Reports a successful authentication through Root's own callback.
  // The auth page's close() deliberately does not pop, so the unlock
  // route stays open exactly as it does while its closing animation
  // runs after _reset cleared the armed lock; the test pops it
  // manually when the close should finish.
  Future<void> authenticateSuccessfully(WidgetTester tester) async {
    final authPageState = _MockAuthPageState();
    when(
      () => authPageState.close(
        route: any(named: "route"),
        arguments: any(named: "arguments"),
      ),
    ).thenAnswer((_) async {});
    unlockCallback!(true, authPageState);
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

  testWidgets("becoming visible without focus after hidden locks when the PIN is due",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    expect(find.text("dashboard"), findsOneWidget);

    await minimize(tester);
    expect(inactiveEvents.last, isTrue);
    expect(find.text("unlock"), findsNothing);

    // The window/tab becomes visible again but does not gain focus:
    // hidden -> inactive, with no resumed until it is focused. The
    // dashboard is already on screen in that state, so the PIN check
    // must run on inactive too, not only on resumed.
    final checksBeforeVisible = requireAuthChecks.length;
    await becomeVisibleUnfocused(tester);
    expect(requireAuthChecks.length, checksBeforeVisible + 1);

    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);

    expect(find.text("unlock"), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });

  testWidgets("becoming visible without focus after hidden shows the dashboard if not due",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);

    await minimize(tester);
    await becomeVisibleUnfocused(tester);
    requireAuthChecks.last.complete(false);
    await tester.pump();
    await tester.pump();

    // No PIN due: the dashboard may stay visible unfocused, but the
    // lock stays armed until a focused resume confirms it, so a PIN
    // that becomes due in between still locks on focus gain.
    expect(find.text("dashboard"), findsOneWidget);
    expect(find.text("unlock"), findsNothing);
    expect(inactiveEvents.last, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    requireAuthChecks.last.complete(false);
    await tester.pump();
    await tester.pump();

    expect(find.text("dashboard"), findsOneWidget);
    expect(find.text("unlock"), findsNothing);
    expect(inactiveEvents.last, isFalse);
  });

  testWidgets("backgrounding while the unlock route closes after success still re-locks",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    await openUnlockRoute(tester);

    // Successful authentication clears the armed lock while the route
    // is still closing...
    await authenticateSuccessfully(tester);
    expect(inactiveEvents.last, isFalse);

    // ...and the app backgrounds in that window. It must arm again,
    // even though the unlock route is still open.
    await background(tester);
    expect(inactiveEvents.last, isTrue);

    // It returns to the foreground before the route finishes closing.
    // That resume check is dropped because of the authentication, so
    // the close itself must re-run it instead of losing a due PIN.
    await resume(tester);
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

  testWidgets("unlock closing while backgrounded after success locks on visible return",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    await openUnlockRoute(tester);
    await authenticateSuccessfully(tester);
    expect(inactiveEvents.last, isFalse);

    // Background during the closing window, and the route finishes
    // closing while still backgrounded: no check runs in the
    // background, but the armed lock survives the close.
    await background(tester);
    expect(inactiveEvents.last, isTrue);
    await popUnlockRoute(tester);
    expect(inactiveEvents.last, isTrue);

    // Returning visible without focus then locks if the PIN is due:
    // exactly one return check, and exactly one unlock page in the
    // tree afterwards -- the closing page from before the backgrounding
    // must be gone, not stacked under the new one (skipOffstage: false
    // counts pages a finder would otherwise skip under an opaque route).
    final checksBeforeReturn = requireAuthChecks.length;
    await becomeVisibleUnfocused(tester);
    expect(requireAuthChecks.length, checksBeforeReturn + 1);
    requireAuthChecks.last.complete(true);
    await pumpRouteFrames(tester);

    expect(requireAuthChecks.length, checksBeforeReturn + 1);
    expect(find.text("unlock", skipOffstage: false), findsOneWidget);
    expect(inactiveEvents.last, isTrue);
  });

  testWidgets("successful authentication and close without backgrounding does not re-lock",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    await openUnlockRoute(tester);
    await authenticateSuccessfully(tester);

    // With the "always" timeout a re-check on close would demand the
    // PIN again immediately; without a backgrounding in between there
    // must be no re-check at all.
    final checksBeforeClose = requireAuthChecks.length;
    await popUnlockRoute(tester);

    expect(requireAuthChecks.length, checksBeforeClose);
    expect(find.text("dashboard"), findsOneWidget);
    // No unlock page left in the tree at all, not even offstage under
    // the dashboard: the close finished and nothing re-locked.
    expect(find.text("unlock", skipOffstage: false), findsNothing);
    expect(inactiveEvents.last, isFalse);
  });

  testWidgets("visible-unfocused return while unlock is open still re-locks on close",
      (tester) async {
    final root = await pumpUnlockedApp(tester);
    final inactiveEvents = <bool>[];
    final subscription = root.isInactive.listen(inactiveEvents.add);
    addTearDown(subscription.cancel);

    await completeInitialCheck(tester);
    await openUnlockRoute(tester);

    // Background with the unlock route open and no authentication,
    // then become visible again without focus: the check is deferred
    // to the close, exactly as a resumed return defers it.
    await background(tester);
    await becomeVisibleUnfocused(tester);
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
}
