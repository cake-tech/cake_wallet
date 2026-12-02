import 'dart:async';
import 'dart:typed_data';

import 'package:cw_core/hardware/hardware_account_data.dart';
import "package:cw_core/multisig/multisig_config.dart";

abstract class HardwareWalletService {
  Future<List<HardwareAccountData>> getAvailableAccounts({int index = 0, int limit = 5}) =>
      throw UnimplementedError();

  Future<MultisigSigner> getMultisigSigner({int account = 0}) => throw UnimplementedError();

  Future<Uint8List> signTransaction({required String transaction}) => throw UnimplementedError();

  Future<Uint8List> signMessage({required Uint8List message, String? derivationPath}) =>
      throw UnimplementedError();
}
