import "dart:typed_data";

import "package:web3dart/crypto.dart";
import "package:web3dart/web3dart.dart" as web3;

final _multicall3Abi = web3.ContractAbi.fromJson(
  """[{"inputs":[{"components":[{"internalType":"address","name":"target","type":"address"},{"internalType":"bool","name":"allowFailure","type":"bool"},{"internalType":"bytes","name":"callData","type":"bytes"}],"internalType":"struct Multicall3.Call3[]","name":"calls","type":"tuple[]"}],"name":"aggregate3","outputs":[{"components":[{"internalType":"bool","name":"success","type":"bool"},{"internalType":"bytes","name":"returnData","type":"bytes"}],"internalType":"struct Multicall3.Result[]","name":"returnData","type":"tuple[]"}],"stateMutability":"payable","type":"function"},{"inputs":[{"internalType":"address","name":"addr","type":"address"}],"name":"getEthBalance","outputs":[{"internalType":"uint256","name":"balance","type":"uint256"}],"stateMutability":"view","type":"function"}]""",
  "Multicall3",
);

class Multicall3 extends web3.GeneratedContract {
  Multicall3({required web3.Web3Client client})
      : super(web3.DeployedContract(_multicall3Abi, _address), client, null);

  static final _address =
      web3.EthereumAddress.fromHex("0xcA11bde05977b3631167028862bE2a173976CA11");

  static const _codeHash = "d5c15df687b16f2ff992fc8d767b4216323184a2bbc6ee2f9c398c318e770891";

  // this prevents us from reading data from a fake Multicall3 deployment at thiss address
  Future<bool> isDeployed() async =>
      bytesToHex(keccak256(await client.getCode(_address))) == _codeHash;

  (web3.EthereumAddress, Uint8List) nativeBalanceCall(web3.EthereumAddress owner) =>
      (_address, self.function("getEthBalance").encodeCall([owner]));

  Future<List<BigInt?>> readAmounts(List<(web3.EthereumAddress, Uint8List)> calls) async {
    final response = await read(
      self.function("aggregate3"),
      [
        [
          for (final (target, callData) in calls) [target, true, callData],
        ],
      ],
      null,
    );

    return (response.first as List<dynamic>).map((result) {
      final [success as bool, returnData as Uint8List] = result as List<dynamic>;

      // if an address doesn't have the contract, the call will succeeed but then it would have empty daata in it
      if (!success || returnData.length < 32) {
        return null;
      }

      return bytesToUnsignedInt(returnData.sublist(0, 32));
    }).toList();
  }
}
