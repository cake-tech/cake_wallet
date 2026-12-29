import "dart:typed_data";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";
import "package:cw_bitcoin/electrum_derivations.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/utils.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";

final testSeed = Uint8List.fromList(List<int>.generate(64, (i) => i));
final testMaster = Bip32Slip10Secp256k1.fromSeed(testSeed);

Bip32Slip10Secp256k1 testHd(String path) => testMaster.derivePath(path) as Bip32Slip10Secp256k1;

WalletInfo testWalletInfo(
  String name, {
  WalletType type = WalletType.bitcoin,
  BitcoinAddressType? addressPageType,
  int currentAccountIndex = 0,
}) =>
    WalletInfo.external(
      id: name,
      name: name,
      type: type,
      isRecovery: false,
      restoreHeight: 0,
      date: DateTime(2026),
      dirPath: "",
      path: "",
      address: "",
      currentAccountIndex: currentAccountIndex,
    )..addressPageType = addressPageType?.toString();

BitcoinAddressRecord testRecord(
  String address, {
  int index = 0,
  int accountIndex = 0,
  BitcoinAddressType type = SegwitAddresType.p2wpkh,
  bool isHidden = false,
  BasedUtxoNetwork network = BitcoinNetwork.mainnet,
}) =>
    BitcoinAddressRecord(
      address,
      index: index,
      accountIndex: accountIndex,
      type: type,
      isHidden: isHidden,
      network: network,
    );

List<String> testP2wpkhAddresses(
  String path,
  int count, {
  BasedUtxoNetwork network = BitcoinNetwork.mainnet,
}) =>
    [
      for (var i = 0; i < count; i++)
        generateP2WPKHAddress(hd: testHd(path), network: network, index: i),
    ];

List<BitcoinAddressRecord> testRecords(
  List<String> addresses, {
  bool isHidden = false,
  BasedUtxoNetwork network = BitcoinNetwork.mainnet,
}) =>
    [
      for (var i = 0; i < addresses.length; i++)
        testRecord(addresses[i], index: i, isHidden: isHidden, network: network),
    ];

BtcTransaction testTransaction(String inputTxId, Map<BitcoinBaseAddress, int> outputs) =>
    BtcTransaction(
      inputs: [TxInput(txId: inputTxId, txIndex: 0)],
      outputs: [
        for (final MapEntry(key: address, value: amount) in outputs.entries)
          TxOutput(amount: BigInt.from(amount), scriptPubKey: address.toScriptPubKey()),
      ],
    );

ElectrumTransactionInfo testTxInfo(
  String id, {
  int amount = 1000,
  int? fee,
  int? account,
  TransactionDirection direction = TransactionDirection.incoming,
  bool isSilentPayment = false,
  bool isLightning = false,
  List<BitcoinSilentPaymentsUnspent>? unspents,
}) =>
    ElectrumTransactionInfo(
      WalletType.bitcoin,
      id: id,
      height: 800000,
      amount: Money.fromInt(amount, CryptoCurrency.btc),
      fee: fee == null ? null : Money.fromInt(fee, CryptoCurrency.btc),
      direction: direction,
      isPending: false,
      date: DateTime(2026),
      confirmations: 1,
      accountIndex: account,
      isReceivedSilentPayment: isSilentPayment,
      unspents: unspents,
      additionalInfo: {if (isLightning) "isLightning": true},
    );

final testSilentPaymentTweak = "01" * 32;

/// The taproot output a silent payment to [testMaster] would land on.
final testSilentPaymentOutput =
    ECPrivate.fromHex(testHd(SILENT_PAYMENTS_SPEND_PATH).privateKey.toHex())
        .tweakAdd(BigintUtils.fromBytes(BytesUtils.fromHexString(testSilentPaymentTweak)))
        .getPublic()
        .toTaprootAddress(tweak: false);

BitcoinSilentPaymentAddressRecord testSilentPaymentRecord() => BitcoinSilentPaymentAddressRecord(
      testSilentPaymentOutput.toAddress(BitcoinNetwork.mainnet),
      index: 0,
      isUsed: true,
      network: BitcoinNetwork.mainnet,
      silentPaymentTweak: testSilentPaymentTweak,
      type: SegwitAddresType.p2tr,
      spendDerivationPath: SILENT_PAYMENTS_SPEND_PATH,
    );

/// A scanned incoming silent payment as it is stored in history.
ElectrumTransactionInfo testScannedSilentPayment(String txId, int value) => testTxInfo(
      txId,
      amount: value,
      isSilentPayment: true,
      unspents: [
        BitcoinSilentPaymentsUnspent(
          testSilentPaymentRecord(),
          txId,
          value,
          0,
          silentPaymentTweak: testSilentPaymentTweak,
          silentPaymentLabel: null,
        ),
      ],
    );
