import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:cake_wallet/.secrets.g.dart' as secrets;
import "package:cake_wallet/evm/evm.dart";
import 'package:cake_wallet/entities/preferences_key.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import "package:cake_wallet/src/screens/wallet_connect/decoders/wc_decoded_request.dart";
import 'package:cake_wallet/src/screens/wallet_connect/services/chain_service/eth/evm_chain_service.dart';
import "package:cake_wallet/src/screens/wallet_connect/services/chain_service/tron/tron_chain_id.dart";
import "package:cake_wallet/src/screens/wallet_connect/services/chain_service/tron/tron_chain_service.dart";
import 'package:cake_wallet/src/screens/wallet_connect/services/key_service/chain_key_model.dart';
import 'package:cake_wallet/src/screens/wallet_connect/services/key_service/wallet_connect_key_service.dart';
import 'package:cake_wallet/src/screens/wallet_connect/utils/eth_utils.dart';
import 'package:cake_wallet/src/screens/wallet_connect/utils/method_utils.dart';
import 'package:cake_wallet/src/screens/wallet_connect/widgets/bottom_sheet/bottom_sheet_message_display_widget.dart';
import 'package:cake_wallet/src/screens/wallet_connect/widgets/wc_connection_request_sheet.dart';
import 'package:cake_wallet/src/screens/wallet_connect/widgets/wc_signing_request_sheet.dart';
import 'package:cake_wallet/store/app_store.dart';
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:connectivity_plus/connectivity_plus.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:eth_sig_util/util/utils.dart";
import "package:flutter/material.dart";
import "package:mobx/mobx.dart";
import "package:reown_core/connectivity/i_connectivity.dart";
import "package:reown_walletkit/reown_walletkit.dart";
import "package:shared_preferences/shared_preferences.dart";

import 'bottom_sheet_service.dart';
import 'chain_service/solana/solana_chain_id.dart';
import 'chain_service/solana/solana_chain_service.dart';

part 'walletkit_service.g.dart';

class WalletKitService = WalletKitServiceBase with _$WalletKitService;

abstract class WalletKitServiceBase with Store {
  WalletKitServiceBase(
    this._bottomSheetHandler,
    this.walletKeyService,
    this.appStore,
    this.sharedPreferences,
    this.fiatConversionStore,
  )   : pairings = ObservableList<PairingInfo>(),
        sessions = ObservableList<SessionData>(),
        auth = ObservableList<PendingSessionAuthRequest>(),
        isInitialized = false,
        isLoadingConnections = true;

  final AppStore appStore;
  final SharedPreferences sharedPreferences;
  final FiatConversionStore fiatConversionStore;
  final BottomSheetService _bottomSheetHandler;
  final WalletConnectKeyService walletKeyService;

  final Set<String> _evmChainsWithHandler = {};

  Timer? _proposalTimeout;

  late ReownWalletKit _walletKit;

  @observable
  bool isInitialized;

  @observable
  bool isLoadingConnections;

  /// The list of requests from the dapp
  @observable
  ObservableList<PairingInfo> pairings;

  @observable
  ObservableList<SessionData> sessions;

  @observable
  ObservableList<PendingSessionAuthRequest> auth;

  @action
  void create() {
    _walletKit = ReownWalletKit(
      core: ReownCore(
        projectId: secrets.walletConnectProjectId,
      ),
      metadata: const PairingMetadata(
        name: 'Cake Wallet',
        description: 'Cake Wallet',
        url: 'https://cakewallet.com',
        icons: ['https://cakewallet.com/assets/image/cake_logo.png'],
        redirect: Redirect(native: 'cakewallet://'),
      ),
    );

    if (Platform.isLinux) {
      _walletKit.core.connectivity = _LinuxConnectivity(_walletKit.core.connectivity);
    }

    _walletKit.core.addLogListener(_logListener);

    log('Created instance of walletKit');

    _walletKit.core.pairing.onPairingInvalid.subscribe(_onPairingInvalid);
    _walletKit.core.pairing.onPairingCreate.subscribe(_onPairingCreate);
    _walletKit.core.relayClient.onRelayClientError.subscribe(_onRelayClientError);
    _walletKit.core.relayClient.onRelayClientMessage.subscribe(_onRelayClientMessage);

    _walletKit.onSessionProposal.subscribe(_onSessionProposal);
    _walletKit.onSessionProposalError.subscribe(_onSessionProposalError);
    _walletKit.onSessionConnect.subscribe(_onSessionConnect);
    _walletKit.onSessionRequest.subscribe(_onSessionRequest);

    if (isEVMCompatibleChain(appStore.wallet!.type)) {
      _walletKit.onSessionAuthRequest.subscribe(_onSessionAuthRequest);
    }

    _walletKit.pairings.onSync.subscribe(_onPairingsSync);
    _walletKit.core.pairing.onPairingDelete.subscribe(_onPairingDelete);
    _walletKit.core.pairing.onPairingExpire.subscribe(_onPairingDelete);

    _evmChainsWithHandler.clear();
    for (final chain in evm?.getAllChains() ?? const <ChainInfo>[]) {
      final chainService = EvmChainServiceImpl(
        chainId: chain.chainId,
        appStore: appStore,
        wcKeyService: walletKeyService,
        bottomSheetService: _bottomSheetHandler,
        walletKit: _walletKit,
        fiatConversionStore: fiatConversionStore,
      );
      _evmChainsWithHandler.add(chainService.getChainId());
    }

    for (final cId in SolanaChainId.values) {
      SolanaChainService(
        reference: cId,
        appStore: appStore,
        wcKeyService: walletKeyService,
        bottomSheetService: _bottomSheetHandler,
        walletKit: _walletKit,
      );
    }

    // Setup our accounts
    final chainKeys = walletKeyService.getKeys(appStore.wallet!);
    for (final chainKey in chainKeys) {
      for (final chainId in chainKey.chains) {
        _walletKit.registerAccount(
          chainId: chainId,
          accountAddress: chainKey.publicKey,
        );
      }
    }
  }

  void _logListener(String event) {
    debugPrint('[WalletKit] $event');
  }

  @action
  Future<void> init() async {
    // Await the initialization of walletKit
    debugPrint('Intializing walletKit');
    if (!isInitialized) {
      try {
        await _walletKit.init().timeout(
              const Duration(seconds: 8),
              onTimeout: () => throw TimeoutException('walletKit init timed out'),
            );
        debugPrint('Initialized');
        isInitialized = true;
      } catch (e) {
        debugPrint('init Error: ${e.toString()}');
        isInitialized = false;
      }
    }

    _refreshPairings();

    _reloadSessionsForCurrentWallet();

    auth.clear();

    final newAuthRequests = _walletKit.sessionAuthRequests.getAll();
    auth.addAll(newAuthRequests);

    isLoadingConnections = false;

    for (final cId in TronChainId.values) {
      TronChainService(
        reference: cId,
        appStore: appStore,
        wcKeyService: walletKeyService,
        bottomSheetService: _bottomSheetHandler,
        walletKit: _walletKit,
      );
    }

    unawaited(() async {
      try {
        await _emitEvent();
      } catch (e) {
        printV("emitEvent failed: $e");
      }
    }());
  }

  @action
  Future<void> _emitEvent({int retries = 0}) async {
    final isOnline = _walletKit.core.connectivity.isOnline.value;
    if (!isOnline && retries < 3) {
      await Future.delayed(const Duration(milliseconds: 500));
      await _emitEvent(retries: ++retries);
      return;
    }

    final engineSessions = _walletKit.sessions.getAll();
    for (var session in engineSessions) {
      final chainKeys = walletKeyService.getKeysForChain(appStore.wallet!);
      for (var chain in chainKeys) {
        if (!MethodsUtils.isSessionOwnedByWallet(session, chain.publicKey)) {
          continue;
        }

        for (var chainID in chain.chains) {
          try {
            final events = NamespaceUtils.getNamespacesEventsForChain(
              chainId: chainID,
              namespaces: session.namespaces,
            );
            if (events.contains('accountsChanged')) {
              await _walletKit
                  .emitSessionEvent(
                    topic: session.topic,
                    chainId: chainID,
                    event: SessionEventParams(
                      name: 'accountsChanged',
                      data: [chain.publicKey],
                    ),
                  )
                  .timeout(const Duration(seconds: 3));
            }
          } on ReownSignError catch (e) {
            if (e.code == 6) {
              try {
                await deletePairing(topic: session.pairingTopic);
              } catch (_) {}
              sessions.removeWhere((s) => s.topic == session.topic);
              _refreshPairings();
            }
          } catch (_) {}
        }
      }
    }
  }

  @action
  void resetConnectionsState() {
    sessions.clear();
    auth.clear();
    pairings.clear();

    isInitialized = false;
    isLoadingConnections = true;
  }

  @action
  Future<void> onDispose() async {
    log("walletKit dispose");

    resetConnectionsState();

    _proposalTimeout?.cancel();

    _walletKit.core.removeLogListener(_logListener);

    _walletKit.core.pairing.onPairingInvalid.unsubscribe(_onPairingInvalid);
    _walletKit.core.pairing.onPairingCreate.unsubscribe(_onPairingCreate);
    _walletKit.core.relayClient.onRelayClientError.unsubscribe(_onRelayClientError);
    _walletKit.core.relayClient.onRelayClientMessage.unsubscribe(_onRelayClientMessage);

    _walletKit.onSessionProposal.unsubscribe(_onSessionProposal);
    _walletKit.onSessionProposalError.unsubscribe(_onSessionProposalError);
    _walletKit.onSessionConnect.unsubscribe(_onSessionConnect);
    _walletKit.onSessionRequest.unsubscribe(_onSessionRequest);
    _walletKit.onSessionAuthRequest.unsubscribe(_onSessionAuthRequest);

    _walletKit.pairings.onSync.unsubscribe(_onPairingsSync);
    _walletKit.core.pairing.onPairingDelete.unsubscribe(_onPairingDelete);
    _walletKit.core.pairing.onPairingExpire.unsubscribe(_onPairingDelete);

    WidgetsBinding.instance.removeObserver(_walletKit);
    _walletKit.core.heartbeat.stop();

    try {
      await _walletKit.core.connectivity.dispose();
    } catch (e) {
      printV("walletKit connectivity dispose: $e");
    }

    try {
      await _walletKit.core.relayClient.disconnect().timeout(const Duration(seconds: 3));
    } catch (e) {
      printV("walletKit relay disconnect: $e");
    }
  }

  ReownWalletKit get walletKit => _walletKit;

  void _onRelayClientMessage(MessageEvent? event) async {
    if (event != null) {
      final jsonObject = await EthUtils.decodeMessageEvent(event);
      debugPrint('_onRelayClientMessage $jsonObject');

      if (jsonObject is JsonRpcRequest) {
        debugPrint(jsonObject.id.toString());
        debugPrint(jsonObject.method);

        if (jsonObject.method == 'wc_sessionDelete') {
          await disconnectSession(topic: event.topic);
        }
      }
    }
  }

  void _onPairingsSync(StoreSyncEvent? args) {
    if (args != null) {
      _refreshPairings();
    }
  }

  void _onPairingDelete(PairingEvent? event) {
    _refreshPairings();
  }

  @action
  Future<void> _onSessionProposal(SessionProposalEvent? args) async {
    debugPrint('_onSessionProposal ${jsonEncode(args?.params)}');

    _proposalTimeout?.cancel();

    if (args != null) {
      final proposer = args.params.proposer;
      final result = (await _bottomSheetHandler.queueBottomSheet(
            widget: WCConnectionRequestSheet(
              proposalData: args.params,
              requester: proposer,
              verifyContext: args.verifyContext,
              walletKeyService: walletKeyService,
              appStore: appStore,
            ),
          )) ??
          WCBottomSheetResult.reject;

      if (result != WCBottomSheetResult.reject) {
        try {
          await _walletKit.approveSession(
            id: args.id,
            namespaces: NamespaceUtils.regenerateNamespacesWithChains(
              args.params.generatedNamespaces!,
            ),
            sessionProperties: _sessionPropertiesFor(args.params),
          );
        } on ReownSignError catch (error) {
          MethodsUtils.handleRedirect(
            '',
            proposer.metadata.redirect,
            error.message,
          );
        }
      } else {
        final error = Errors.getSdkError(Errors.USER_REJECTED).toSignError();
        await _walletKit.rejectSession(id: args.id, reason: error);
        await _walletKit.core.pairing.disconnect(topic: args.params.pairingTopic);
        MethodsUtils.handleRedirect(
          '',
          proposer.metadata.redirect,
          error.message,
        );
      }
    }
  }

  Map<String, String>? _sessionPropertiesFor(ProposalData proposal) {
    final namespaceKeys = proposal.generatedNamespaces?.keys ?? const <String>[];
    if (!namespaceKeys.any((key) => key.split(":").first == "tron")) {
      return proposal.sessionProperties;
    }

    return {...?proposal.sessionProperties, "tron_method_version": "v1"};
  }

  @action
  Future<void> _onSessionProposalError(SessionProposalErrorEvent? args) async {
    debugPrint('_onSessionProposalError $args');

    _proposalTimeout?.cancel();

    if (args != null) {
      String errorMessage = args.error.message;
      if (args.error.code == 5100) {
        errorMessage =
            errorMessage.replaceFirst('${S.current.requested}:', '\n\n${S.current.requested}:');
        errorMessage =
            errorMessage.replaceFirst('${S.current.supported}:', '\n\n${S.current.supported}:');
      }
      MethodsUtils.goBackModal(
        title: S.current.error,
        message: errorMessage,
        success: false,
      );
    }
  }

  Future<void> _onSessionRequest(SessionRequestEvent? args) async {
    if (args == null || !args.chainId.startsWith("eip155:")) {
      return;
    }

    if (_evmChainsWithHandler.contains(args.chainId)) {
      return;
    }

    final error = Errors.getSdkError(
      Errors.UNSUPPORTED_CHAINS,
      context: "The chain ${args.chainId} is not supported",
    );

    try {
      await _walletKit.respondSessionRequest(
        topic: args.topic,
        response: JsonRpcResponse(
          id: args.id,
          jsonrpc: "2.0",
          error: JsonRpcError(code: error.code, message: error.message),
        ),
      );
    } catch (e) {
      printV("WalletConnect unsupported chain response failed: $e");
    }
  }

  @action
  Future<void> _onSessionConnect(SessionConnect? args) async {
    _proposalTimeout?.cancel();

    if (args != null) {
      final session = jsonEncode(args.session.toJson());

      debugPrint('_onSessionConnect $session');

      await savePairingTopicToLocalStorage(args.session.pairingTopic);

      sessions.add(args.session);

      _refreshPairings();

      MethodsUtils.handleRedirect(
        args.session.topic,
        args.session.peer.metadata.redirect,
        '',
        true,
      );
    }
  }

  @action
  void _onRelayClientError(ErrorEvent? args) {
    debugPrint('_onRelayClientError ${args?.error}');
    //  _bottomSheetHandler.queueBottomSheet(
    //     isModalDismissible: true,
    //     widget: BottomSheetMessageDisplayWidget(
    //       message: "WC RelayClient Error: ${args?.error}",
    //     ),
    //   );
  }

  @action
  void _onPairingInvalid(PairingInvalidEvent? args) {
    debugPrint('_onPairingInvalid $args');
    _bottomSheetHandler.queueBottomSheet(
      isModalDismissible: true,
      widget: BottomSheetMessageDisplayWidget(
        message: '${S.current.pairingInvalidEvent}: $args',
      ),
    );
  }

  @action
  void _onPairingCreate(PairingEvent? args) {
    debugPrint('_onPairingCreate $args');

    if (args != null && args.topic != null && args.topic!.isNotEmpty) {
      savePairingTopicToLocalStorage(args.topic!);

      _refreshPairings();
    }
  }

  Future<void> _onSessionAuthRequest(SessionAuthRequest? args) async {
    _proposalTimeout?.cancel();

    if (args != null) {
      final SessionAuthPayload authPayload = args.authPayload;
      final jsonPyaload = jsonEncode(authPayload.toJson());

      debugPrint('_onSessionAuthRequest $jsonPyaload');

      final chainKeys = walletKeyService.getKeysForChain(appStore.wallet!);
      final supportedChains = chainKeys.first.chains;
      final supportedMethods = getChainSupportedMethodsOnWalletType(appStore.wallet!.type);

      final newAuthPayload = AuthSignature.populateAuthPayload(
        authPayload: authPayload,
        chains: supportedChains.toList(),
        methods: supportedMethods.toList(),
      );
      final cacaoRequestPayload = CacaoRequestPayload.fromSessionAuthPayload(
        newAuthPayload,
      );

      final List<Map<String, dynamic>> formattedMessages = [];
      for (var chain in newAuthPayload.chains) {
        final chainKeys = walletKeyService.getKeysForChain(appStore.wallet!);
        final iss = 'did:pkh:$chain:${chainKeys.first.publicKey}';

        final message = _walletKit.formatAuthMessage(
          iss: iss,
          cacaoPayload: cacaoRequestPayload,
        );
        formattedMessages.add({iss: message});
      }

      final requesterMetadata = args.requester.metadata;
      final requesterIcon =
          requesterMetadata.icons.isNotEmpty ? requesterMetadata.icons.first : null;
      final chainKeysForAuth = walletKeyService.getKeysForChain(appStore.wallet!);
      final addressForAuth = chainKeysForAuth.isNotEmpty ? chainKeysForAuth.first.publicKey : '';
      final combinedMessageBody =
          formattedMessages.map((m) => m.values.first as String).join('\n\n');

      final WCBottomSheetResult result = (await _bottomSheetHandler.queueBottomSheet(
            widget: WCSigningRequestSheet(
              title: S.current.wc_signing_request_title,
              swipeLabel: S.current.wc_swipe_to_sign,
              dappName: requesterMetadata.name,
              dappIconUrl: requesterIcon,
              dappSubtitle: requesterMetadata.url,
              decoded: WCDecodedRequest.signMessage(combinedMessageBody),
              walletName: appStore.wallet?.name ?? '',
              address: addressForAuth,
              verifyContext: args.verifyContext,
              signAllCount: formattedMessages.length,
            ),
          ) as WCBottomSheetResult?) ??
          WCBottomSheetResult.reject;

      if (result != WCBottomSheetResult.reject) {
        if (!await _isAuthRequestStillValid(args.id, addressForAuth)) {
          return;
        }

        final privateKey = "0x${walletKeyService.getPrivateKey(appStore.wallet!)}";
        final credentials = EthPrivateKey.fromHex(privateKey);
        final messageToSign = formattedMessages.length;
        final count = (result == WCBottomSheetResult.one) ? 1 : messageToSign;
        final List<Cacao> cacaos = [];
        for (var i = 0; i < count; i++) {
          final iss = formattedMessages[i].keys.first;
          final message = formattedMessages[i].values.first as String;

          final signature = credentials.signPersonalMessageToUint8List(
            Uint8List.fromList(message.codeUnits),
          );
          final hexSignature = bytesToHex(signature, include0x: true);

          cacaos.add(
            AuthSignature.buildAuthObject(
              requestPayload: cacaoRequestPayload,
              signature: CacaoSignature(t: CacaoSignature.EIP191, s: hexSignature),
              iss: iss,
            ),
          );
        }
        //
        try {
          final session = await _walletKit.approveSessionAuthenticate(
            id: args.id,
            auths: cacaos,
          );

          debugPrint('_onSessionAuthRequest - approveSessionAuthenticate $session');

          MethodsUtils.handleRedirect(
            session.topic,
            session.session?.peer.metadata.redirect,
            '',
            true,
          );
        } on ReownSignError catch (error) {
          MethodsUtils.handleRedirect(
            args.topic,
            args.requester.metadata.redirect,
            error.message,
          );
        }
      } else {
        final error = Errors.getSdkError(Errors.USER_REJECTED_AUTH);
        await _walletKit.rejectSessionAuthenticate(
          id: args.id,
          reason: error.toSignError(),
        );
        MethodsUtils.handleRedirect(
          args.topic,
          args.requester.metadata.redirect,
          error.message,
        );
      }
    }
  }

  Future<bool> _isAuthRequestStillValid(int requestId, String address) async {
    final pending = _walletKit.sessionAuthRequests.get(requestId.toString());
    final nowInSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (pending == null || pending.expiryTimestamp < nowInSeconds) {
      _showMessage(S.current.wc_request_expired);
      return false;
    }

    final wallet = appStore.wallet;
    if (wallet != null) {
      final keys = walletKeyService.getKeysForChain(wallet);
      if (keys.isNotEmpty && MethodsUtils.isSameAccount(keys.first.publicKey, address)) {
        return true;
      }
    }

    _showMessage(S.current.wc_request_for_different_wallet);

    try {
      await _walletKit.rejectSessionAuthenticate(
        id: requestId,
        reason: const ReownSignError(
          code: 4100,
          message: "The requested account has not been authorized by the user.",
        ),
      );
    } catch (e) {
      printV("_isAuthRequestStillValid reject failed: $e");
    }

    return false;
  }

  void _showMessage(String message) {
    unawaited(
      _bottomSheetHandler.queueBottomSheet(
        isModalDismissible: true,
        widget: BottomSheetMessageDisplayWidget(message: message),
      ),
    );
  }

  @action
  Future<void> deletePairing({required String topic}) async {
    final topicSessions = sessions.where((element) => element.pairingTopic == topic).toList();

    await _walletKit.core.pairing.disconnect(topic: topic);
    for (var session in topicSessions) {
      try {
        await _walletKit.disconnectSession(
          topic: session.topic,
          reason: Errors.getSdkError(Errors.USER_DISCONNECTED).toSignError(),
        );
      } catch (_) {}
    }

    await _removePairingTopicFromLocalStorage(topic);
    _reloadSessionsForCurrentWallet();
    _refreshPairings();
  }

  @action
  Future<void> disconnectSession({required String topic}) async {
    String? pairingTopic;
    for (final s in sessions) {
      if (s.topic == topic) {
        pairingTopic = s.pairingTopic;
        break;
      }
    }
    pairingTopic ??= _walletKit.sessions.get(topic)?.pairingTopic;

    try {
      await walletKit.disconnectSession(
        topic: topic,
        reason: Errors.getSdkError(Errors.USER_DISCONNECTED).toSignError(),
      );
    } catch (e) {
      printV('disconnectSession: $e');
    }

    _reloadSessionsForCurrentWallet();

    if (pairingTopic != null &&
        !_walletKit.sessions.getAll().any((s) => s.pairingTopic == pairingTopic)) {
      await _removePairingTopicFromLocalStorage(pairingTopic);
      try {
        await _walletKit.core.pairing.disconnect(topic: pairingTopic);
      } catch (_) {}
    }

    _refreshPairings();
  }

  @action
  Future<void> pairWithUri(Uri uri) async {
    try {
      if (!_isPairingUriUsable(uri)) {
        _showPairingFailed();
        return;
      }

      _awaitProposal();

      debugPrint('pairWithUri - Pairing with URI: $uri');
      await _walletKit.pair(uri: uri);
    } on ReownSignError catch (e) {
      _proposalTimeout?.cancel();
      _bottomSheetHandler.queueBottomSheet(
        isModalDismissible: true,
        widget: BottomSheetMessageDisplayWidget(message: e.message),
      );
    } catch (e, s) {
      printV("pairWithUri failed: $e\n$s");
      _showPairingFailed();
    }
  }

  static final _symKeyFormat = RegExp(r"^[0-9a-fA-F]{64}$");

  bool _isPairingUriUsable(Uri uri) {
    if (uri.path.split("@").first.isEmpty) {
      return false;
    }

    if (!_symKeyFormat.hasMatch(uri.queryParameters["symKey"] ?? "")) {
      return false;
    }

    if ((uri.queryParameters["relay-protocol"] ?? "").isEmpty) {
      return false;
    }

    final expiry = int.tryParse(uri.queryParameters["expiryTimestamp"] ?? "");
    if (expiry != null && expiry < DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      return false;
    }

    return true;
  }

  void _awaitProposal() {
    _proposalTimeout?.cancel();
    _proposalTimeout = Timer(const Duration(seconds: 20), _showPairingFailed);
  }

  void _showPairingFailed() {
    _proposalTimeout?.cancel();
    _proposalTimeout = null;
    _bottomSheetHandler.queueBottomSheet(
      isModalDismissible: true,
      widget: BottomSheetMessageDisplayWidget(
        message: S.current.wc_connection_link_failed,
      ),
    );
  }

  @action
  void _refreshPairings() {
    debugPrint('_refreshPairings - Refreshing pairings');

    pairings.clear();

    final allPairings = _walletKit.pairings.getAll();

    final keyForWallet = getKeyForStoringTopicsForWallet();

    if (keyForWallet.isEmpty) return;

    final currentTopicsForWallet = getPairingTopicsForWallet(keyForWallet);

    final filteredPairings = allPairings.where(
      (pairing) {
        bool isInCurrentTopics = currentTopicsForWallet.contains(pairing.topic);
        // bool isActive = pairing.active;
        // bool hasSession = sessions.any((session) => session.pairingTopic == pairing.topic);

        // return isInCurrentTopics && isActive;
        return isInCurrentTopics;
      },
    ).toList();

    pairings.addAll(filteredPairings);
  }

  @action
  void _reloadSessionsForCurrentWallet() {
    sessions.clear();

    final chainKeys = walletKeyService.getKeysForChain(appStore.wallet!);
    if (chainKeys.isEmpty) {
      return;
    }

    final walletPublicKey = chainKeys.first.publicKey;

    sessions.addAll(
      _walletKit.sessions
          .getAll()
          .where((session) => MethodsUtils.isSessionOwnedByWallet(session, walletPublicKey)),
    );
  }

  @action
  List<SessionData> getSessionsForPairingInfo(PairingInfo pairing) {
    return sessions.where((element) => element.pairingTopic == pairing.topic).toList();
  }

  String getKeyForStoringTopicsForWallet() {
    try {
      // For EVM wallets, use getKeys() to get all EVM keys
      // since the same address works across all EVM chains. For non-EVM wallets, use getKeysForChain()
      // to get keys specific to the current chain.
      List<ChainKeyModel> chainKeys;
      if (isEVMCompatibleChain(appStore.wallet!.type)) {
        chainKeys = walletKeyService.getKeys(appStore.wallet!);

        chainKeys = chainKeys
            .where((key) => key.chains.any((chain) => chain.startsWith('eip155:')))
            .toList();
      } else {
        chainKeys = walletKeyService.getKeysForChain(appStore.wallet!);
      }

      if (chainKeys.isEmpty) return '';

      final publicKey = chainKeys.first.publicKey;
      if (publicKey.isEmpty) return '';

      return PreferencesKey.walletConnectPairingTopicsListForWallet(publicKey);
    } catch (e) {
      return '';
    }
  }

  List<String> getPairingTopicsForWallet(String key) {
    final jsonString = sharedPreferences.getString(key);

    if (jsonString == null) {
      return [];
    }

    final List<dynamic> jsonList = jsonDecode(jsonString) as List<dynamic>;

    return jsonList.map((item) => item as String).toList();
  }

  Future<void> _removePairingTopicFromLocalStorage(String pairingTopic) async {
    final key = getKeyForStoringTopicsForWallet();
    if (key.isEmpty) return;

    final topics = getPairingTopicsForWallet(key);
    if (!topics.contains(pairingTopic)) return;

    topics.remove(pairingTopic);
    await sharedPreferences.setString(key, jsonEncode(topics));
  }

  Future<void> savePairingTopicToLocalStorage(String pairingTopic) async {
    final key = getKeyForStoringTopicsForWallet();

    if (key.isEmpty) return;

    final pairingTopicsForWallet = getPairingTopicsForWallet(key);

    bool isPairingTopicAlreadySaved = pairingTopicsForWallet.contains(pairingTopic);
    debugPrint(
        'Is Pairing Topic Saved: $isPairingTopicAlreadySaved, Key: $key, Topic: $pairingTopic');

    if (!isPairingTopicAlreadySaved) {
      pairingTopicsForWallet.add(pairingTopic);

      final jsonString = jsonEncode(pairingTopicsForWallet);

      await sharedPreferences.setString(key, jsonString);
    }
  }
}

/// connectivity_plus on Linux needs NetworkManager (D-Bus). Without it reown's
/// connectivity init throws and WalletKit never initializes, so assume online.
class _LinuxConnectivity implements IConnectivity {
  _LinuxConnectivity(this._inner);

  final IConnectivity _inner;
  final _fallbackIsOnline = ValueNotifier<bool>(true);
  bool _useFallback = false;

  @override
  ValueNotifier<bool> get isOnline => _useFallback ? _fallbackIsOnline : _inner.isOnline;

  @override
  Future<void> init() async {
    try {
      await Connectivity().checkConnectivity();
    } catch (e) {
      printV('WalletKit connectivity unavailable, assuming online: $e');
      _useFallback = true;
      return;
    }
    await _inner.init();
  }

  @override
  Future<void> dispose() async {
    if (!_useFallback) {
      await _inner.dispose();
    }
  }
}
