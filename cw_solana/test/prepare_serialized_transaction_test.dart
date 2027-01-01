import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/exceptions/cake_exception.dart';
import 'package:cw_solana/prepare_serialized_transaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:on_chain/solana/solana.dart';

final _owner = SolanaPrivateKey.fromSeed(List<int>.generate(32, (i) => i + 1));
final _other = SolanaPrivateKey.fromSeed(List<int>.generate(32, (i) => i + 2));
final _second = SolanaPrivateKey.fromSeed(List<int>.generate(32, (i) => i + 3));

const _recentBlockhash =
    SolAddress.unchecked('4sGjMW1sUnHzSxGspuhpqLDx6wiyjNtZAMdL4VZHirAn');
const _devnetGenesis = '4uhcVJyU9pJkvQyS88uRDiswHXSCkY3zQawwpjk2NsNY';
final _amount = Money.fromInt(1000000, CryptoCurrency.sol);

final _ownerAddress = _owner.publicKey().toAddress();
final _otherAddress = _other.publicKey().toAddress();
final _secondAddress = _second.publicKey().toAddress();
final _destinationAddress = _second.publicKey().toAddress();

TransactionInstruction _transferInstruction({
  required SolAddress from,
  required int lamports,
}) =>
    SystemProgram.transfer(
      from: from,
      to: _destinationAddress,
      layout: SystemTransferLayout(lamports: BigInt.from(lamports)),
    );

SolanaTransaction _unsignedTransaction({
  required SolAddress payer,
  required List<TransactionInstruction> instructions,
  TransactionType type = TransactionType.legacy,
}) =>
    SolanaTransaction(
      payerKey: payer,
      instructions: instructions,
      recentBlockhash: _recentBlockhash,
      type: type,
    );

class _SecondSignerInstruction extends TransactionInstruction {
  _SecondSignerInstruction(SolAddress signer)
      : super(
          keys: [
            AccountMeta(
              publicKey: signer,
              isSigner: true,
              isWritable: false,
            ),
          ],
          programId: MemoProgramConst.programId,
          layout: const MemoLayout(memo: ''),
        );
}

class _FakeSolanaRpcService with SolanaJSONRPCService {
  _FakeSolanaRpcService({
    this.genesisHash = solanaMainnetGenesisHash,
    this.fee = '5000',
  });

  @override
  String get url => 'https://fake.invalid';

  String genesisHash;
  String? fee;
  String? sendResult;
  final List<SolanaRequestDetails> requests = [];

  @override
  Future<Map<String, dynamic>> call(
    SolanaRequestDetails params, [
    Duration? timeout,
  ]) async {
    requests.add(params);
    final Object? result;
    switch (params.method) {
      case 'getGenesisHash':
        result = genesisHash;
      case 'getFeeForMessage':
        result = fee;
      case 'sendTransaction':
        result = sendResult;
      default:
        throw StateError('Unexpected RPC method: ${params.method}');
    }
    return {'jsonrpc': '2.0', 'id': params.id, 'result': result};
  }
}

void main() {
  test('signs a legacy transaction and preserves its message bytes', () {
    final unsigned = _unsignedTransaction(
      payer: _ownerAddress,
      instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
    );
    final unsignedBytes = unsigned.serialize();
    final originalMessage = List<int>.from(unsigned.serializeMessage());
    final expectedSignature = _owner.sign(originalMessage);

    final signed = signSerializedSolanaTransaction(
      transactionBytes: unsignedBytes,
      privateKey: _owner,
    );

    expect(signed.message, originalMessage);
    expect(signed.signature, expectedSignature);
    expect(signed.signatureBase58, Base58Encoder.encode(expectedSignature));
    expect(signed.bytes.sublist(1, 65), expectedSignature);
    expect(signed.bytes.sublist(signed.bytes.length - originalMessage.length),
        originalMessage);

    final decoded = SolanaTransaction.deserialize(
      signed.bytes,
      verifySignatures: true,
    );
    expect(decoded.type, TransactionType.legacy);
    expect(decoded.serializeMessage(), originalMessage);
    expect(decoded.signatures.first, expectedSignature);
  });

  test('signs a v0 transaction and preserves its message bytes', () {
    final unsigned = _unsignedTransaction(
      payer: _ownerAddress,
      instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
      type: TransactionType.v0,
    );
    final unsignedBytes = unsigned.serialize();
    final originalMessage = List<int>.from(unsigned.serializeMessage());
    expect(originalMessage.first & 0x80, 0x80);
    final expectedSignature = _owner.sign(originalMessage);

    final signed = signSerializedSolanaTransaction(
      transactionBytes: unsignedBytes,
      privateKey: _owner,
    );

    expect(signed.message, originalMessage);
    expect(signed.bytes.sublist(1, 65), expectedSignature);
    expect(signed.bytes.sublist(signed.bytes.length - originalMessage.length),
        originalMessage);

    final decoded = SolanaTransaction.deserialize(
      signed.bytes,
      verifySignatures: true,
    );
    expect(decoded.type, TransactionType.v0);
    expect(decoded.serializeMessage(), originalMessage);
    expect(decoded.signatures.first, expectedSignature);
  });

  test('signs a v0 transaction with an address lookup table', () {
    final lookupTable = AddressLookupTableAccount(
      key: SolAddress.unchecked('41qD3b6w8vY1e1R6Y4oZ3j4m7sYb7vYx8G9xA1JT2QhE'),
      deactivationSlot: BigInt.one,
      lastExtendedSlot: BigInt.zero,
      lastExtendedStartIndex: 0,
      authority: null,
      addresses: [_destinationAddress],
    );
    final unsigned = SolanaTransaction(
      payerKey: _ownerAddress,
      instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
      recentBlockhash: _recentBlockhash,
      type: TransactionType.v0,
      addressLookupTableAccounts: [lookupTable],
    );
    final originalMessage = List<int>.from(unsigned.serializeMessage());
    expect(originalMessage.first & 0x80, 0x80);
    final expectedSignature = _owner.sign(originalMessage);

    final signed = signSerializedSolanaTransaction(
      transactionBytes: unsigned.serialize(),
      privateKey: _owner,
    );

    expect(signed.message, originalMessage);
    expect(signed.signature, expectedSignature);
    final decoded = SolanaTransaction.deserialize(
      signed.bytes,
      verifySignatures: true,
    );
    expect(decoded.type, TransactionType.v0);
    expect(decoded.serializeMessage(), originalMessage);
  });

  test('rejects a transaction with a different fee payer', () {
    final unsigned = _unsignedTransaction(
      payer: _otherAddress,
      instructions: [_transferInstruction(from: _otherAddress, lamports: 1000)],
    );

    expect(
      () => signSerializedSolanaTransaction(
        transactionBytes: unsigned.serialize(),
        privateKey: _owner,
      ),
      throwsA(
        isA<TransactionGenerationException>().having(
          (e) => e.message,
          'message',
          contains('fee payer'),
        ),
      ),
    );
  });

  test('signs only the fee payer slot when there are multiple signers', () {
    final unsigned = _unsignedTransaction(
      payer: _ownerAddress,
      instructions: [_SecondSignerInstruction(_secondAddress)],
    );
    expect(unsigned.message.header.numRequiredSignatures, 2);
    final originalMessage = List<int>.from(unsigned.serializeMessage());
    final unsignedBytes = unsigned.serialize();

    final secondSignature = _second.sign(originalMessage);
    final partiallySigned = List<int>.from(unsignedBytes);
    partiallySigned.setRange(65, 129, secondSignature);
    final ownerSignature = _owner.sign(originalMessage);

    final signed = signSerializedSolanaTransaction(
      transactionBytes: partiallySigned,
      privateKey: _owner,
    );

    expect(signed.bytes.length, partiallySigned.length);
    expect(signed.bytes.sublist(1, 65), ownerSignature);
    expect(signed.bytes.sublist(65, 129), secondSignature);
    expect(signed.bytes.sublist(129), originalMessage);
    expect(signed.signatureBase58, Base58Encoder.encode(ownerSignature));

    final decoded = SolanaTransaction.deserialize(
      signed.bytes,
      verifySignatures: true,
    );
    expect(decoded.signatures[0], ownerSignature);
    expect(decoded.signatures[1], secondSignature);
  });

  test('rejects a devnet genesis hash', () {
    expect(
      () => ensureSolanaMainnetGenesis(solanaMainnetGenesisHash),
      returnsNormally,
    );
    expect(
      () => ensureSolanaMainnetGenesis(_devnetGenesis),
      throwsA(isA<TransactionGenerationException>()),
    );
  });

  test('rejects malformed transaction bytes', () {
    expect(
      () => signSerializedSolanaTransaction(
        transactionBytes: const [1, 2, 3],
        privateKey: _owner,
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
  });

  test('prepares a pending transaction with id, fee and commit broadcast',
      () async {
    final service = _FakeSolanaRpcService();
    final rpc = SolanaRPC(service);
    final unsigned = _unsignedTransaction(
      payer: _ownerAddress,
      instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
    );
    final expected = signSerializedSolanaTransaction(
      transactionBytes: unsigned.serialize(),
      privateKey: _owner,
    );

    final pending = await prepareSerializedSolanaTransaction(
      transactionBytes: unsigned.serialize(),
      privateKey: _owner,
      provider: rpc,
      amount: _amount,
      destinationAddress: _destinationAddress.address,
      isCurrentProvider: () => true,
    );

    expect(pending.id, expected.signatureBase58);
    expect(pending.fee.amount, BigInt.from(5000));
    expect(pending.hex, Base58Encoder.encode(expected.bytes));
    expect(pending.amount, _amount);
    expect(service.requests.map((r) => r.method),
        ['getGenesisHash', 'getFeeForMessage']);

    service.sendResult = expected.signatureBase58;
    await pending.commit();
    expect(pending.id, expected.signatureBase58);
    expect(service.requests.map((r) => r.method), [
      'getGenesisHash',
      'getFeeForMessage',
      'sendTransaction',
    ]);
    final sendRequest = service.requests.last;
    final sendParams = jsonDecode(sendRequest.params) as Map<String, dynamic>;
    expect(
      (sendParams['params'] as List).first,
      Base58Encoder.encode(expected.bytes),
    );
  });

  test('rejects devnet genesis from the injected RPC', () async {
    final service = _FakeSolanaRpcService(genesisHash: _devnetGenesis);
    final rpc = SolanaRPC(service);
    final unsigned = _unsignedTransaction(
      payer: _ownerAddress,
      instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
    );

    await expectLater(
      prepareSerializedSolanaTransaction(
        transactionBytes: unsigned.serialize(),
        privateKey: _owner,
        provider: rpc,
        amount: _amount,
        destinationAddress: _destinationAddress.address,
        isCurrentProvider: () => true,
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
    expect(service.requests.map((r) => r.method), ['getGenesisHash']);
  });

  test('uses a zero fee when the RPC does not return a fee', () async {
    final service = _FakeSolanaRpcService(fee: null);
    final rpc = SolanaRPC(service);
    final unsigned = _unsignedTransaction(
      payer: _ownerAddress,
      instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
    );

    final pending = await prepareSerializedSolanaTransaction(
      transactionBytes: unsigned.serialize(),
      privateKey: _owner,
      provider: rpc,
      amount: _amount,
      destinationAddress: _destinationAddress.address,
      isCurrentProvider: () => true,
    );

    expect(pending.fee, Money.zero(CryptoCurrency.sol));
  });

  test('does not send after the wallet connection changed', () async {
    final service = _FakeSolanaRpcService();
    var isCurrent = true;
    final pending = await prepareSerializedSolanaTransaction(
      transactionBytes: _unsignedTransaction(
        payer: _ownerAddress,
        instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
      ).serialize(),
      privateKey: _owner,
      provider: SolanaRPC(service),
      amount: _amount,
      destinationAddress: _destinationAddress.address,
      isCurrentProvider: () => isCurrent,
    );

    isCurrent = false;

    await expectLater(pending.commit(), throwsA(isA<TransactionSendingException>()));
    expect(service.requests.map((r) => r.method), isNot(contains('sendTransaction')));
  });

  test('fails when the node reports another transaction ID', () async {
    final service = _FakeSolanaRpcService()..sendResult = 'another-id';
    final pending = await prepareSerializedSolanaTransaction(
      transactionBytes: _unsignedTransaction(
        payer: _ownerAddress,
        instructions: [_transferInstruction(from: _ownerAddress, lamports: 1000)],
      ).serialize(),
      privateKey: _owner,
      provider: SolanaRPC(service),
      amount: _amount,
      destinationAddress: _destinationAddress.address,
      isCurrentProvider: () => true,
    );

    await expectLater(pending.commit(), throwsA(isA<TransactionSendingException>()));
  });
}
