part of "restore_multi_sig_bloc.dart";

sealed class RestoreMultiSigEvent {
  const RestoreMultiSigEvent();
}

final class SetOptions extends RestoreMultiSigEvent {
  const SetOptions(this.walletName, this.threshold, this.signers);

  final String walletName;
  final int threshold;
  final int signers;
}

final class ConnectSigner extends RestoreMultiSigEvent {
  const ConnectSigner(this.signer);

  final MultisigSigner signer;
}

final class RestoreMultisigWallet extends RestoreMultiSigEvent {
  const RestoreMultisigWallet();
}

sealed class RestoreMultiSigPresentationEvent {
  const RestoreMultiSigPresentationEvent();
}

final class DuplicateSigner extends RestoreMultiSigPresentationEvent {
  const DuplicateSigner();
}
