import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:cw_solana/pending_solana_transaction.dart';
import 'package:on_chain/solana/solana.dart';

const solanaMainnetGenesisHash =
    '5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d';

const _signatureLength = 64;

void ensureSolanaMainnetGenesis(String genesisHash) {
  if (genesisHash != solanaMainnetGenesisHash) {
    throw const TransactionGenerationException(
      'Supplied Solana transaction requires mainnet',
    );
  }
}

class SignedSerializedSolanaTransaction {
  const SignedSerializedSolanaTransaction({
    required this.bytes,
    required this.message,
    required this.signature,
    required this.signatureBase58,
  });

  final List<int> bytes;
  final List<int> message;
  final List<int> signature;
  final String signatureBase58;
}

class _ParsedSerializedSolanaTransaction {
  const _ParsedSerializedSolanaTransaction({
    required this.transactionBytes,
    required this.messageBytes,
    required this.signatureSectionOffset,
    required this.messageOffset,
  });

  final List<int> transactionBytes;
  final List<int> messageBytes;
  final int signatureSectionOffset;
  final int messageOffset;

  static _ParsedSerializedSolanaTransaction parse({
    required List<int> transactionBytes,
    required SolanaPrivateKey privateKey,
  }) {
    if (transactionBytes.isEmpty) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction is empty',
      );
    }

    final signatureCount = _readCompactU16(transactionBytes, 0);
    if (signatureCount.value == 0) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction has no signature slots',
      );
    }

    final signatureSectionOffset = signatureCount.nextOffset;
    final messageOffset =
        signatureSectionOffset + signatureCount.value * _signatureLength;
    if (messageOffset >= transactionBytes.length) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction is truncated',
      );
    }

    final SolanaTransaction transaction;
    try {
      transaction = SolanaTransaction.deserialize(transactionBytes);
    } catch (e) {
      throw TransactionGenerationException(
        'Supplied Solana transaction could not be decoded: $e',
      );
    }

    if (transaction.message.header.numRequiredSignatures !=
        signatureCount.value) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction signature count does not match its message',
      );
    }

    final messageBytes =
        List<int>.unmodifiable(transactionBytes.sublist(messageOffset));
    if (!BytesUtils.bytesEqual(messageBytes, transaction.serializeMessage())) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction message changed while decoding',
      );
    }

    final owner = privateKey.publicKey().toAddress();
    final signers = transaction.signers;
    if (signers.isEmpty || signers.first.address != owner.address) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction has a different fee payer',
      );
    }

    return _ParsedSerializedSolanaTransaction(
      transactionBytes: List<int>.unmodifiable(transactionBytes),
      messageBytes: messageBytes,
      signatureSectionOffset: signatureSectionOffset,
      messageOffset: messageOffset,
    );
  }

  SignedSerializedSolanaTransaction sign(SolanaPrivateKey privateKey) {
    final signature = privateKey.sign(messageBytes);
    if (signature.length != _signatureLength) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction signature has an invalid length',
      );
    }

    final owner = privateKey.publicKey().toAddress();
    if (!owner.toPublicKey().verify(message: messageBytes, signature: signature)) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction signature verification failed',
      );
    }

    final signedBytes = List<int>.from(transactionBytes);
    // the fee payer always has the first slot, the slots of other signers are kept
    signedBytes.setRange(
      signatureSectionOffset,
      signatureSectionOffset + _signatureLength,
      signature,
    );

    final signedTransaction = SolanaTransaction.deserialize(signedBytes);
    if (!BytesUtils.bytesEqual(
          signedTransaction.serializeMessage(),
          messageBytes,
        ) ||
        !BytesUtils.bytesEqual(
          signedTransaction.signatures.first,
          signature,
        )) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction signature was not placed in the correct slot',
      );
    }

    return SignedSerializedSolanaTransaction(
      bytes: List<int>.unmodifiable(signedBytes),
      message: messageBytes,
      signature: List<int>.unmodifiable(signature),
      signatureBase58: Base58Encoder.encode(signature),
    );
  }
}

({int value, int nextOffset}) _readCompactU16(List<int> bytes, int offset) {
  var value = 0;
  var shift = 0;
  var cursor = offset;
  while (true) {
    if (cursor >= bytes.length) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction is truncated',
      );
    }
    final byte = bytes[cursor++];
    value |= (byte & 0x7f) << shift;
    if ((byte & 0x80) == 0) {
      return (value: value, nextOffset: cursor);
    }
    shift += 7;
    if (shift > 14) {
      throw const TransactionGenerationException(
        'Supplied Solana transaction has an invalid signature count',
      );
    }
  }
}

/// Signs a complete transaction as its fee payer. The message is signed exactly as supplied:
/// what its instructions do is not checked here, so the source has to be trusted.
SignedSerializedSolanaTransaction signSerializedSolanaTransaction({
  required List<int> transactionBytes,
  required SolanaPrivateKey privateKey,
}) {
  final parsed = _ParsedSerializedSolanaTransaction.parse(
    transactionBytes: transactionBytes,
    privateKey: privateKey,
  );
  return parsed.sign(privateKey);
}

Future<Money> _fetchFee(SolanaRPC provider, List<int> message) async {
  try {
    final lamports = await provider.request(
      SolanaRPCGetFeeForMessage(
        encodedMessage: base64Encode(message),
        commitment: Commitment.confirmed,
      ),
    );
    if (lamports == null) return Money.zero(CryptoCurrency.sol);
    return Money(lamports, CryptoCurrency.sol);
  } catch (_) {
    return Money.zero(CryptoCurrency.sol);
  }
}

Future<PendingSolanaTransaction> prepareSerializedSolanaTransaction({
  required List<int> transactionBytes,
  required SolanaPrivateKey privateKey,
  required SolanaRPC provider,
  required Money amount,
  required String destinationAddress,
  required bool Function() isCurrentProvider,
}) async {
  final parsed = _ParsedSerializedSolanaTransaction.parse(
    transactionBytes: transactionBytes,
    privateKey: privateKey,
  );

  if (!isCurrentProvider()) {
    throw const TransactionGenerationException(
      'Solana wallet connection changed',
    );
  }

  final genesisHash = await provider.request(SolanaRPCGetGenesisHash());
  ensureSolanaMainnetGenesis(genesisHash);

  if (!isCurrentProvider()) {
    throw const TransactionGenerationException(
      'Solana wallet connection changed',
    );
  }

  final fee = await _fetchFee(provider, parsed.messageBytes);
  final signed = parsed.sign(privateKey);
  final wire = Base58Encoder.encode(signed.bytes);
  final id = signed.signatureBase58;

  return PendingSolanaTransaction(
    amount: amount,
    fee: fee,
    serializedTransaction: wire,
    destinationAddress: destinationAddress,
    id: id,
    sendTransaction: () async {
      if (!isCurrentProvider()) {
        throw const TransactionSendingException(
          'Solana wallet connection changed',
        );
      }
      final returned = await provider.request(
        SolanaRPCSendTransaction(
          encodedTransaction: wire,
          commitment: Commitment.confirmed,
          skipPreflight: false,
        ),
      );
      if (returned != id) {
        throw const TransactionSendingException(
          'Solana returned a different transaction ID',
        );
      }
      return id;
    },
  );
}
