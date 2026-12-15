import "package:cw_core/wallet_type.dart";

enum OmniChainNetworkStatus {
  queued,
  creating,
  created,
  failed;

  bool get isPending => this == .queued || this == .creating;
}

class OmniChainNetworkFailure {
  const OmniChainNetworkFailure({
    required this.groupId,
    required this.type,
    required this.message,
  });

  final String groupId;
  final WalletType type;
  final String message;
}