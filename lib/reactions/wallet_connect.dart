import 'package:cake_wallet/src/screens/wallet_connect/services/chain_service/eth/evm_chain_id.dart';
import 'package:cake_wallet/src/screens/wallet_connect/services/chain_service/eth/evm_supported_methods.dart';
import 'package:cake_wallet/src/screens/wallet_connect/services/chain_service/solana/solana_chain_id.dart';
import 'package:cake_wallet/src/screens/wallet_connect/services/chain_service/solana/solana_supported_methods.dart';
import "package:cake_wallet/src/screens/wallet_connect/services/chain_service/tron/tron_chain_id.dart";
import "package:cake_wallet/src/screens/wallet_connect/services/chain_service/tron/tron_supported_methods.dart";
import "package:cw_core/wallet_base.dart";
import 'package:cw_core/wallet_type.dart';
import 'package:cake_wallet/evm/evm.dart';

const List<WalletType> walletConnectCompatibleChains = [
  WalletType.ethereum,
  WalletType.polygon,
  WalletType.base,
  WalletType.arbitrum,
  WalletType.bsc,
  WalletType.robinhood,
  WalletType.solana,
  WalletType.tron,
];

String walletConnectCompatibleChainsLabel() {
  final names = walletConnectCompatibleChains.map(walletTypeToDisplayName).toList();
  if (names.length <= 1) return names.join();
  final head = names.sublist(0, names.length - 1).join(', ');
  return '$head, and ${names.last}';
}

String networkDisplayName(WalletType type, int? chainId) {
  if (evm != null && isEVMCompatibleChain(type)) {
    final id = chainId ?? evm!.getChainIdByWalletType(type);
    final info = evm!.getChainInfoByChainId(id);
    if (info != null) {
      return info.name;
    }
  }
  return walletTypeToString(type);
}

bool isEVMCompatibleChain(WalletType walletType) {
  switch (walletType) {
    case WalletType.polygon:
    case WalletType.ethereum:
    case WalletType.base:
    case WalletType.arbitrum:
    case WalletType.bsc:
    case WalletType.robinhood:
      return true;
    default:
      return false;
  }
}

bool supportsDefi(WalletBase wallet) =>
    isEVMCompatibleChain(wallet.type) && wallet.chainId == 1 && !wallet.isHardwareWallet;

// Blink Protection is supported on Ethereum and Base chains
bool canSupportBlinkProtection(int? chainId) {
  if (chainId == null) return false;

  return chainId == 1 || chainId == 8453;
}

bool isNFTACtivatedChain(WalletType walletType, {int? chainId}) {
  if (chainId != null) {
    switch (chainId) {
      case 1:
      case 8453:
      case 137:
      case 42161:
      case 56:
        return true;
      default:
        return false;
    }
  }

  switch (walletType) {
    case WalletType.solana:
      return true;
    default:
      return false;
  }
}

bool isWalletConnectCompatibleChain(WalletType walletType) =>
    walletConnectCompatibleChains.contains(walletType);

String getChainNameSpaceAndIdBasedOnWalletType(WalletType walletType, {int? chainId}) {
  if (chainId != null) {
    return evm!.getCaip2ByChainId(chainId);
  }

  switch (walletType) {
    case WalletType.ethereum:
      return EVMChainId.ethereum.chain();
    case WalletType.polygon:
      return EVMChainId.polygon.chain();
    case WalletType.base:
      return EVMChainId.base.chain();
    case WalletType.arbitrum:
      return EVMChainId.arbitrum.chain();
    case WalletType.bsc:
      return EVMChainId.bsc.chain();
    case WalletType.robinhood:
      return EVMChainId.robinhood.chain();
    case WalletType.solana:
      return SolanaChainId.mainnet.chain();
    case WalletType.tron:
      return TronChainId.mainnet.chain();
    default:
      return '';
  }
}

List<String> getChainSupportedMethodsOnWalletType(WalletType walletType) {
  switch (walletType) {
    case WalletType.ethereum:
    case WalletType.polygon:
    case WalletType.base:
    case WalletType.arbitrum:
    case WalletType.bsc:
    case WalletType.robinhood:
      return EVMSupportedMethods.values.map((e) => e.name).toList();
    case WalletType.solana:
      return SolanaSupportedMethods.values.map((e) => e.name).toList();
    case WalletType.tron:
      return TronSupportedMethods.values.map((e) => e.name).toList();
    default:
      return [];
  }
}

String getChainNameBasedOnWalletType(WalletType walletType, {int? chainId}) {
  if (walletType == WalletType.solana) {
    return 'mainnet';
  }

  if (chainId != null) {
    return evm!.getChainNameByChainId(chainId);
  }

  return evm!.getChainNameByWalletType(walletType);
}

String getTokenNameBasedOnWalletType(WalletType walletType, {int? chainId}) {
  if (walletType == WalletType.solana) {
    return 'SOL';
  }

  if (chainId != null) {
    return evm!.getTokenNameByChainId(chainId);
  }

  return evm!.getTokenNameByWalletType(walletType);
}
