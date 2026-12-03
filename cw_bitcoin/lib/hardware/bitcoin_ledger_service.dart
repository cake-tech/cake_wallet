import "dart:async";
import "dart:convert";
import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/hardware/bitcoin_hardware_wallet_service.dart";
import "package:cw_bitcoin/multisig/multisig_config.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/hardware/hardware_wallet_service.dart";
import "package:cw_core/multisig/multisig_config.dart";
import "package:cw_core/wallet_info.dart";
import "package:ledger_bitcoin/ledger_bitcoin.dart";
import "package:ledger_flutter_plus/ledger_flutter_plus.dart";

class BitcoinLedgerService extends HardwareWalletService with BitcoinHardwareWalletService {
  BitcoinLedgerService(this.ledgerConnection)
      : bitcoinLedgerApp = BitcoinLedgerApp(ledgerConnection);

  final LedgerConnection ledgerConnection;
  final BitcoinLedgerApp bitcoinLedgerApp;

  void setAccountDerivationPath(String derivationPath) {
    bitcoinLedgerApp.derivationPath = derivationPath;
  }

  @override
  Future<List<BitcoinHardwareAccountData>> getAvailableAccounts(
      {int index = 0, int limit = 5}) async {
    final masterFp = await getMasterFingerprint();

    final accounts = <BitcoinHardwareAccountData>[];
    final indexRange = List.generate(limit, (i) => i + index);

    for (final i in indexRange) {
      final derivationPath = "m/84'/0'/$i'";
      final xPub = await bitcoinLedgerApp.getXPubKey(derivationPath: derivationPath);
      final hd = Bip32Slip10Secp256k1.fromExtendedKey(xPub).childKey(Bip32KeyIndex(0));

      final address = generateP2WPKHAddress(hd: hd, index: 0, network: BitcoinNetwork.mainnet);

      accounts.add(
        BitcoinHardwareAccountData(
          address: address,
          accountIndex: i,
          derivationPath: derivationPath,
          masterFingerprint: masterFp,
          xpub: xPub,
        ),
      );
    }

    return accounts;
  }

  @override
  Future<MultisigSigner> getMultisigSigner({int account = 0}) async {
    final derivationPath = "m/48'/0'/$account'/2'";
    final masterFingerprint = hex.encode(await getMasterFingerprint());

    final xPub = await bitcoinLedgerApp.getXPubKey(derivationPath: derivationPath);

    return BitcoinMultisigSigner(
      xPub: xPub,
      masterFingerprint: masterFingerprint,
      derivationPath: derivationPath,
      name: ledgerConnection.device.name,
      hardwareWalletType: HardwareWalletType.ledger,
    );
  }

  @override
  Future<Uint8List> signTransaction({required String transaction}) =>
      bitcoinLedgerApp.signPsbt(psbt: PsbtV2()..deserialize(base64Decode(transaction)));

  @override
  Future<Uint8List> getMasterFingerprint() => bitcoinLedgerApp.getMasterFingerprint();

  @override
  Future<Uint8List> signMessage({required Uint8List message, String? derivationPath}) =>
      bitcoinLedgerApp.signMessage(message: message, signDerivationPath: derivationPath);

  @override
  Future<String?> registerWalletPolicy(BitcoinMultisigConfig config, String walletName) async {
    final policy = WalletPolicy(
      walletName,
      config.toPolicy(),
      config.signers.map((c) => c.keyOrigin).toList(),
    );
    return BytesUtils.toHexString(
        (await bitcoinLedgerApp.registerWallet(walletPolicy: policy)).walletHMAC);
  }

  @override
  Future<PsbtV2> signMultisigTransaction(PsbtV2 psbt, BitcoinMultisigConfig config, String masterFingerprint) {
    throw UnimplementedError();
  }
}
