import "dart:convert";

import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_solana/solana_client.dart";
import "package:flutter_test/flutter_test.dart";
import "package:on_chain/solana/solana.dart";

final _owner = SolanaPrivateKey.fromSeed(List<int>.generate(32, (i) => i + 1));
final _recipient =
    SolanaPrivateKey.fromSeed(List<int>.generate(32, (i) => i + 2)).publicKey().toAddress().address;
const _blockhash = SolAddress.defaultPubKey;
final _lamports = Money.fromInt(1000000, CryptoCurrency.sol);

void main() {
  final client = SolanaWalletClient();

  String programIdOf(SolanaTransaction transaction, CompiledInstruction instruction) =>
      transaction.message.accountKeys[instruction.programIdIndex].address;

  test("builds a transfer plus one memo instruction with exact UTF-8 bytes", () {
    for (final memo in [
      "=:ETH.ETH:0x1111111111111111111111111111111111111111:0/1/0",
      "1234",
      "é漢",
    ]) {
      final transaction = client.buildNativeTransaction(
        ownerPrivateKey: _owner,
        destinationAddress: _recipient,
        latestBlockhash: _blockhash,
        lamports: _lamports,
        memo: memo,
      );

      expect(transaction.message.compiledInstructions, hasLength(2));
      final transfer = transaction.message.compiledInstructions.first;
      expect(programIdOf(transaction, transfer), SystemProgramConst.programId.address);
      expect(transfer.accounts, hasLength(2));

      final memoInstruction = transaction.message.compiledInstructions.last;
      expect(programIdOf(transaction, memoInstruction), MemoProgramConst.programId.address);
      expect(MemoProgramConst.programId.address, "MemoSq4gqABAXKb96qnH8TysNcWxMyWCqXgDLGmfcHr");
      expect(memoInstruction.accounts, isEmpty);
      expect(memoInstruction.data, utf8.encode(memo));
    }
  });

  test("omitting or clearing the memo leaves the transaction byte-for-byte unchanged", () {
    final expected = SolanaTransaction(
      instructions: [
        SystemProgram.transfer(
          from: _owner.publicKey().toAddress(),
          layout: SystemTransferLayout(lamports: _lamports.amount),
          to: SolAddress(_recipient),
        ),
      ],
      recentBlockhash: _blockhash,
      payerKey: _owner.publicKey().toAddress(),
      type: TransactionType.v0,
    );

    for (final memo in [null, ""]) {
      final transaction = client.buildNativeTransaction(
        ownerPrivateKey: _owner,
        destinationAddress: _recipient,
        latestBlockhash: _blockhash,
        lamports: _lamports,
        memo: memo,
      );

      expect(transaction.message.compiledInstructions, hasLength(1));
      expect(transaction.serializeMessage(), expected.serializeMessage());
    }
  });

  test("a signed serialized transaction still contains the memo instruction", () {
    final transaction = client.buildNativeTransaction(
      ownerPrivateKey: _owner,
      destinationAddress: _recipient,
      latestBlockhash: _blockhash,
      lamports: _lamports,
      memo: "1234",
    );
    transaction.addSignature(
      _owner.publicKey().toAddress(),
      _owner.sign(transaction.serializeMessage()),
    );

    final decoded = SolanaTransaction.deserialize(transaction.serialize());
    final instructions = decoded.message.compiledInstructions;

    expect(instructions, hasLength(2));
    expect(
      decoded.message.accountKeys[instructions.last.programIdIndex].address,
      MemoProgramConst.programId.address,
    );
    expect(instructions.last.data, utf8.encode("1234"));
    expect(instructions.last.accounts, isEmpty);
  });

  test("a token transfer with a memo is refused instead of dropping the memo", () async {
    await expectLater(
      client.signSolanaTransaction(
        inputAmount: _lamports,
        destinationAddress: _recipient,
        ownerPrivateKey: _owner,
        isSendAll: false,
        solBalance: _lamports,
        tokenMint: "EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v",
        memo: "=:ETH.ETH:0x1111111111111111111111111111111111111111:0/1/0",
      ),
      throwsA(isA<TransactionGenerationException>()),
    );
  });
}
