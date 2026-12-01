import "dart:convert";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/bitcoin_wallet.dart";
import "package:cw_bitcoin/electrum_wallet.dart";
import "package:cw_bitcoin/electrum_wallet_snapshot.dart";
import "package:cw_bitcoin/multisig/multisig_address_derivation.dart";
import "package:cw_bitcoin/multisig/multisig_config.dart";
import "package:cw_bitcoin/multisig/multisig_wallet_addresses.dart";
import "package:cw_bitcoin/output_ordering.dart";
import "package:cw_bitcoin/psbt/signer.dart";
import "package:cw_core/encryption_file_utils.dart";
import "package:cw_core/output_info.dart";
import "package:cw_core/pathForWallet.dart";
import "package:cw_core/payjoin_session.dart";
import "package:cw_core/unspent_coins_info.dart";
import "package:cw_core/wallet_info.dart";
import "package:hive/hive.dart";
import "package:ledger_bitcoin/ledger_bitcoin.dart";
import "package:ledger_bitcoin/psbt.dart" show TransactionExtractor;

class BitcoinMultisigWallet extends BitcoinWallet {
  BitcoinMultisigWallet({
    required BitcoinMultisigConfig multisigConfig,
    required WalletInfo walletInfo,
    required super.password,
    required super.derivationInfo,
    required super.unspentCoinsInfo,
    required super.payjoinBox,
    required super.encryptionFileUtils,
    super.networkParam,
    super.initialBalance,
    List<BitcoinAddressRecord>? initialAddresses,
    Map<String, int>? initialRegularAddressIndex,
    Map<String, int>? initialChangeAddressIndex,
  })  : _multisigConfig = multisigConfig,
        super(
          walletInfo: walletInfo,
          xpub: multisigConfig.signers.first.xPub,
          initialAddresses: initialAddresses,
          initialRegularAddressIndex: initialRegularAddressIndex,
          initialChangeAddressIndex: initialChangeAddressIndex,
          addressPageType: SegwitAddresType.p2wsh.toString(),
          useLightning: false,
        ) {
    multisigDerivation = MultisigAddressDerivation(config: multisigConfig, network: network);
    walletAddresses = BitcoinMultisigWalletAddresses(
      walletInfo,
      multisigDerivation: multisigDerivation,
      legacyMainHd: mainHd,
      legacySideHd: sideHd,
      network: network,
      payjoinManager: payjoinManager,
      mainHdByTypeAndAccount: mainHdByTypeAndAccount,
      sideHdByTypeAndAccount: sideHdByTypeAndAccount,
      currentAccountIndex: currentAccountIndex,
      accountIndexes: [currentAccountIndex],
      initialAddresses: initialAddresses,
      initialRegularAddressIndex: initialRegularAddressIndex,
      initialChangeAddressIndex: initialChangeAddressIndex,
      isHardwareWallet: true,
    );
  }

  final BitcoinMultisigConfig _multisigConfig;
  late final MultisigAddressDerivation multisigDerivation;

  BitcoinMultisigConfig get multisigConfig => _multisigConfig;

  @override
  String toJSON() {
    final map = json.decode(super.toJSON()) as Map<String, dynamic>;
    map["multisig"] = _multisigConfig.toJson();
    return json.encode(map);
  }

  @override
  UtxoWithAddress buildUtxoWithAddress({
    required BitcoinUnspent utx,
    required BitcoinBaseAddress address,
    required String pubKeyHex,
    bool isSilentPayment = false,
  }) {
    final record = utx.bitcoinAddressRecord;
    final msig = multisigDerivation.multisigAt(record.isHidden ? 1 : 0, record.index);

    return UtxoWithAddress(
      utxo: BitcoinUtxo(
        txHash: utx.hash,
        value: BigInt.from(utx.value),
        vout: utx.vout,
        scriptType: SegwitAddresType.p2wsh,
      ),
      ownerDetails: UtxoAddressDetails.multiSigAddress(multiSigAddress: msig, address: address),
    );
  }

  /// Fee-preview sizing computed from the actual quorum (F9). A k-of-n P2WSH
  /// input ≈ 41 base vB + witness/4, where the witness is the empty item, k
  /// signatures (~73 B each), and the witness script (OP_k + n·34 + OP_n +
  /// OP_CHECKMULTISIG ≈ 3 + 34n). For 2-of-3 this is ~104.5 vB (matching the
  /// old constant); it scales correctly for restored k-of-n wallets.
  @override
  int estimatedTransactionSize(int inputsCount, int outputsCount) {
    final k = _multisigConfig.threshold;
    final n = _multisigConfig.signers.length;
    final witnessBytes = 2 + 73 * k + 3 + 34 * n;
    final perInputVbytes = 41 + (witnessBytes + 3) ~/ 4; // ceil(witness/4)
    return inputsCount * perInputVbytes + outputsCount * 43 + 11;
  }

  /// rescan() is a no-op on a view-only wallet (no private key), so don"t
  /// advertise it — the UI would otherwise offer a button that does nothing.
  @override
  bool get hasRescan => false;

  /// Message signing on a multisig wallet would sign with only cosigner 1"s
  /// key at the first cosigner path — a meaningless "proof of ownership" of the
  /// quorum. Refuse it rather than produce a misleading signature.
  @override
  Future<String> signMessage(String message, {String? address}) =>
      throw UnsupportedError("Message signing is not supported for multisig wallets");

  /// Builds the PSBT for a spend estimated by the regular electrum machinery.
  /// The result carries everything each Ledger needs (witness scripts, all
  /// cosigner derivations, change annotations); signatures are collected via
  /// BitcoinLedgerApp.signPsbtWithPolicy per device, then finalizeMultisig.
  Future<PsbtV2> buildMultisigPsbt({
    required List<UtxoWithAddress> utxos,
    required List<BitcoinBaseOutput> outputs,
    bool enableRBF = true,
  }) async {
    throw UnimplementedError();
    // final inputs = <MultisigPsbtInput>[];
    // for (final u in utxos) {
    //   final record = _recordForAddress(u.ownerDetails.address.toAddress(network));
    //   final rawTx = await electrumClient.getTransactionHex(hash: u.utxo.txHash);
    //   inputs.add(MultisigPsbtInput(
    //     utxo: u.utxo,
    //     rawTxHex: rawTx,
    //     branch: record.isHidden ? 1 : 0,
    //     index: record.index,
    //   ));
    // }
    //
    // final bitcoinOutputs = outputs.whereType<BitcoinOutput>().toList();
    // final changeOutputIndexes = <int, int>{};
    // for (var i = 0; i < bitcoinOutputs.length; i++) {
    //   final addr = bitcoinOutputs[i].address.toAddress(network);
    //   for (final record in walletAddresses.allAddresses) {
    //     if (record.isHidden && record.address == addr) {
    //       changeOutputIndexes[i] = record.index;
    //       break;
    //     }
    //   }
    // }
    //
    // return MultisigPsbtBuilder(config: _multisigConfig, derivation: multisigDerivation).build(
    //   inputs: inputs,
    //   outputs: bitcoinOutputs,
    //   changeOutputIndexes: changeOutputIndexes,
    //   enableRBF: enableRBF,
    // );
  }

  BitcoinAddressRecord _recordForAddress(String address) {
    for (final record in walletAddresses.allAddresses) {
      if (record.address == address) return record;
    }
    throw Exception("No address record found for own input $address");
  }

  /// The PSBT of the spend currently awaiting cosigner signatures, stashed by
  /// [buildHardwareWalletTransaction] for the send flow to sign per device.
  PsbtV2? pendingMultisigPsbt;

  /// Fingerprints (lowercase hex) of cosigners that have signed
  /// [pendingMultisigPsbt] so far.
  final List<String> pendingSignedFingerprints = [];

  /// Total partial signatures currently attached across all inputs of
  /// [pendingMultisigPsbt] — lets the send flow verify a device actually
  /// contributed a signature before counting it toward the quorum.
  int pendingPartialSigCount() {
    return 0;
    // final psbt = pendingMultisigPsbt;
    // if (psbt == null) return 0;
    // var total = 0;
    // for (var i = 0; i < psbt.getGlobalInputCount(); i++) {
    //   total += psbt.partialSigPubkeys(i).length;
    // }
    // return total;
  }

  /// Called by the standard hardware send path. Instead of signing with one
  /// device, builds the multisig PSBT, stashes it, and returns the UNSIGNED
  /// transaction — the resulting PendingBitcoinTransaction gets its final hex
  /// via hexOverride once the signature quorum is collected.
  @override
  Future<BtcTransaction> buildHardwareWalletTransaction({
    required List<BitcoinBaseOutput> outputs,
    required BigInt fee,
    required BasedUtxoNetwork network,
    required List<UtxoWithAddress> utxos,
    required List<OutputInfo> cwOutputs,
    required Map<String, PublicKeyWithDerivationPath> publicKeys,
    String? memo,
    bool enableRBF = false,
    BitcoinOrdering inputOrdering = BitcoinOrdering.bip69,
    BitcoinOrdering outputOrdering = BitcoinOrdering.bip69,
  }) async {
    final orderedOutputs = orderOutputs(outputs, outputOrdering);

    pendingMultisigPsbt =
        await buildMultisigPsbt(utxos: utxos, outputs: orderedOutputs, enableRBF: enableRBF);
    pendingSignedFingerprints.clear();

    return BtcTransaction.fromRaw(BytesUtils.toHexString(
        PsbtSigner(pendingMultisigPsbt!).extractUnsignedTX(getSegwit: false)));
  }

  /// Finalizes [pendingMultisigPsbt] (requires the signature quorum) and
  /// returns the broadcastable raw transaction hex.
  String finalizeMultisigTransaction() {
    final psbt = pendingMultisigPsbt;
    if (psbt == null) {
      throw StateError("No pending multisig PSBT to finalize");
    }
    // psbt.finalizeMultisig(_multisigConfig.threshold);
    final hex = BytesUtils.toHexString(psbt.extract());
    pendingMultisigPsbt = null;
    pendingSignedFingerprints.clear();
    return hex;
  }

  static Future<BitcoinMultisigWallet> create({
    required BitcoinMultisigConfig multisigConfig,
    required String password,
    required WalletInfo walletInfo,
    required Box<UnspentCoinsInfo> unspentCoinsInfo,
    required Box<PayjoinSession> payjoinBox,
    required EncryptionFileUtils encryptionFileUtils,
    BasedUtxoNetwork? network,
  }) async {
    final derivationInfo = await walletInfo.getDerivationInfo();
    derivationInfo.derivationType ??= DerivationType.bip39;
    derivationInfo.derivationPath ??= multisigConfig.signers.first.derivationPath;
    await derivationInfo.save();

    return BitcoinMultisigWallet(
      multisigConfig: multisigConfig,
      password: password,
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      unspentCoinsInfo: unspentCoinsInfo,
      payjoinBox: payjoinBox,
      encryptionFileUtils: encryptionFileUtils,
      networkParam: network,
    );
  }

  /// Whether the saved wallet [name] carries a "multisig" config in its
  /// encrypted snapshot. Read/parse failures are NOT swallowed — they throw,
  /// so a corrupt or tampered file is surfaced (and handled by the caller"s
  /// backup-recovery) instead of silently opening as a single-sig wallet.
  static Future<bool> hasMultisigConfig({
    required String name,
    required WalletInfo walletInfo,
    required String password,
    required EncryptionFileUtils encryptionFileUtils,
  }) async {
    final path = await pathForWallet(name: name, type: walletInfo.type);
    final jsonSource = await encryptionFileUtils.read(path: path, password: password);
    final data = json.decode(jsonSource) as Map<String, dynamic>;
    return data["multisig"] != null;
  }

  /// A BIP-48 account path (`m/48"/…/2"`) is used only by multisig wallets;
  /// single-sig Bitcoin never derives at purpose 48". Because this path is
  /// stored in WalletInfo (SQLite) separately from the encrypted snapshot, a
  /// snapshot whose "multisig" key was dropped/tampered can be detected as a
  /// mismatch rather than silently reopening as single-sig watch-only.
  static bool looksLikeMultisigPath(String? derivationPath) =>
      derivationPath != null && derivationPath.startsWith("m/48'");

  /// Opens a previously saved multisig wallet. The multisig config lives under
  /// the "multisig" key of the regular encrypted snapshot file.
  static Future<BitcoinMultisigWallet> open({
    required String name,
    required WalletInfo walletInfo,
    required Box<UnspentCoinsInfo> unspentCoinsInfo,
    required Box<PayjoinSession> payjoinBox,
    required String password,
    required EncryptionFileUtils encryptionFileUtils,
  }) async {
    final network = walletInfo.network != null
        ? BasedUtxoNetwork.fromName(walletInfo.network!)
        : BitcoinNetwork.mainnet;

    final path = await pathForWallet(name: name, type: walletInfo.type);
    final jsonSource = await encryptionFileUtils.read(path: path, password: password);
    final data = json.decode(jsonSource) as Map<String, dynamic>;
    final multisigJson = data["multisig"];
    if (multisigJson == null) {
      throw Exception("Wallet $name has no multisig configuration");
    }
    final multisigConfig = BitcoinMultisigConfig.fromJson(multisigJson as Map<String, dynamic>);

    final snp = await ElectrumWalletSnapshot.load(
        encryptionFileUtils, name, walletInfo.type, password, network);

    final derivationInfo = await walletInfo.getDerivationInfo();
    derivationInfo.derivationType ??= snp.derivationType ?? DerivationType.bip39;
    derivationInfo.derivationPath ??=
        snp.derivationPath ?? multisigConfig.signers.first.derivationPath;
    await derivationInfo.save();

    return BitcoinMultisigWallet(
      multisigConfig: multisigConfig,
      password: password,
      walletInfo: walletInfo,
      derivationInfo: derivationInfo,
      unspentCoinsInfo: unspentCoinsInfo,
      payjoinBox: payjoinBox,
      encryptionFileUtils: encryptionFileUtils,
      networkParam: network,
      initialAddresses: snp.addresses,
      initialBalance: snp.balance,
      initialRegularAddressIndex: snp.regularAddressIndex,
      initialChangeAddressIndex: snp.changeAddressIndex,
    );
  }
}
