import "package:bloc/bloc.dart";
import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/core/wallet_creation_service.dart";
import "package:cake_wallet/entities/hash_wallet_identifier.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cw_core/multisig/multisig_config.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_info.dart";

part "restore_multi_sig_event.dart";

part "restore_multi_sig_state.dart";

class RestoreMultiSigBloc extends Bloc<RestoreMultiSigEvent, RestoreMultiSigState> {
  RestoreMultiSigBloc(this._appStore, this.walletCreationService) : super(RestoreMultiSigInitial()) {
    on<SetOptions>(_onSetOptions);
    on<ConnectSigner>(_onConnectSigner);
    on<RestoreMultisigWallet>(_onRestoreWallet);
  }

  final AppStore _appStore;
  final WalletCreationService walletCreationService;

  void _onSetOptions(SetOptions event, Emitter<RestoreMultiSigState> emit) {
    emit(RestoreMultiSigConnectSigners(event.walletName, event.threshold, event.signers, []));
  }

  void _onConnectSigner(ConnectSigner event, Emitter<RestoreMultiSigState> emit) {
    if (state case final RestoreMultiSigConnectSigners s) {
      s.connectedSigners.add(event.signer);
      emit(s);
    }
  }

  Future<void> _onRestoreWallet(
      RestoreMultisigWallet event, Emitter<RestoreMultiSigState> emit) async {
    if (state case final RestoreMultiSigConnectSigners s) {
      if (s.signers == s.connectedSigners.length) {
        final multisigConfig = MultisigConfig(threshold: s.threshold, signers: s.connectedSigners);

        final credentials = bitcoin!
            .createBitcoinMultisigCredentials(name: s.walletName, multisigConfig: multisigConfig);

        final wallet = await walletCreationService.restoreMultiSigWallet(credentials);

        await _appStore.changeCurrentWallet(wallet);
        _appStore.authenticationStore.allowedCreate();
      }
    }
  }
}
