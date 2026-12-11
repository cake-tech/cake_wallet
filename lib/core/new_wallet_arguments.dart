import 'package:cw_core/wallet_type.dart';

class NewWalletArguments {

  NewWalletArguments({required this.type, this.mnemonic, this.isChildWallet = false, this.chainId});
  
  final WalletType type;
  final String? mnemonic;
  final bool isChildWallet;
  final int? chainId;
}
