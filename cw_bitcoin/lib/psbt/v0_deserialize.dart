import "package:cw_core/exceptions/cake_exception.dart";
import 'package:flutter/foundation.dart';
import 'package:ledger_bitcoin/psbt.dart';
import 'package:ledger_bitcoin/src/psbt/map_extension.dart';
import 'package:ledger_bitcoin/src/utils/buffer_reader.dart';

extension PsbtSigner on PsbtV2 {
  void deserializeV0(Uint8List psbt) {
    final bufferReader = BufferReader(psbt);
    if (!listEquals(bufferReader.readSlice(5), Uint8List.fromList([0x70, 0x73, 0x62, 0x74, 0xff]))) {
      throw DeserializeException("Invalid magic bytes");
    }
    while (_readKeyPair(globalMap, bufferReader)) {}

    // Not BtcTransaction.fromRaw, because that fails on an OP_RETURN with a short memo
    final tx = BufferReader(globalMap['00']!);

    setGlobalTxVersion(tx.readUInt32());

    setGlobalInputCount(tx.readVarInt());
    for (var i = 0; i < getGlobalInputCount(); i++) {
      inputMaps.insert(i, <String, Uint8List>{});
      while (_readKeyPair(inputMaps[i], bufferReader)) {}
      setInputPreviousTxId(i, tx.readSlice(32));
      setInputOutputIndex(i, tx.readUInt32());
      tx.readVarSlice(); // The script of an input is empty until it is signed
      setInputSequence(i, tx.readUInt32());
    }

    setGlobalOutputCount(tx.readVarInt());
    for (var i = 0; i < getGlobalOutputCount(); i++) {
      outputMaps.insert(i, <String, Uint8List>{});
      while (_readKeyPair(outputMaps[i], bufferReader)) {}
      setOutputAmount(i, tx.readUInt64());
      setOutputScript(i, tx.readVarSlice());
    }

    setGlobalFallbackLocktime(tx.readUInt32());
  }

  bool _readKeyPair(Map<String, Uint8List> map, BufferReader bufferReader) {
    final keyLen = bufferReader.readVarInt();
    if (keyLen == 0) return false;

    final keyType = bufferReader.readUInt8();
    final keyData = bufferReader.readSlice(keyLen - 1);
    final value = bufferReader.readVarSlice();

    map.set(keyType, keyData, value);
    return true;
  }
}
