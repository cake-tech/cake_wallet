import "dart:math" as math;
import "dart:typed_data";

import "package:web3dart/crypto.dart";
import "package:web3dart/web3dart.dart";

typedef EVMBalanceKey = (String owner, String? tokenContract);

class EVMMulticallBalances {
  EVMMulticallBalances(this._client);

  static const multicall3Address = "0xcA11bde05977b3631167028862bE2a173976CA11";

  static const _multicall3Abi =
      '[{"inputs":[{"components":[{"name":"target","type":"address"},{"name":"allowFailure","type":"bool"},{"name":"callData","type":"bytes"}],"name":"calls","type":"tuple[]"}],"name":"aggregate3","outputs":[{"components":[{"name":"success","type":"bool"},{"name":"returnData","type":"bytes"}],"name":"returnData","type":"tuple[]"}],"stateMutability":"payable","type":"function"},'
      '{"inputs":[{"name":"addr","type":"address"}],"name":"getEthBalance","outputs":[{"name":"balance","type":"uint256"}],"stateMutability":"view","type":"function"}]';

  static const _erc20BalanceOfAbi =
      '[{"inputs":[{"name":"owner","type":"address"}],"name":"balanceOf","outputs":[{"name":"","type":"uint256"}],"stateMutability":"view","type":"function"}]';

  static final _multicall = DeployedContract(
    ContractAbi.fromJson(_multicall3Abi, "Multicall3"),
    EthereumAddress.fromHex(multicall3Address),
  );

  static final _balanceOf = ContractAbi.fromJson(_erc20BalanceOfAbi, "ERC20")
      .functions
      .firstWhere((function) => function.name == "balanceOf");

  final Web3Client _client;

  static Future<bool> isDeployed(Web3Client client) async =>
      (await client.getCode(EthereumAddress.fromHex(multicall3Address))).isNotEmpty;

  Future<Map<EVMBalanceKey, BigInt>> fetch({
    required List<String> owners,
    required List<String> tokenContracts,
    int chunkSize = 300,
  }) async {
    final getEthBalance = _multicall.function("getEthBalance");
    final aggregate3 = _multicall.function("aggregate3");

    final queries = <EVMBalanceKey>[
      for (final owner in owners) ...[
        (owner.toLowerCase(), null),
        for (final token in tokenContracts) (owner.toLowerCase(), token.toLowerCase()),
      ],
    ];

    final result = <EVMBalanceKey, BigInt>{};

    for (var start = 0; start < queries.length; start += chunkSize) {
      final chunk = queries.sublist(start, math.min(start + chunkSize, queries.length));

      final calls = [
        for (final (owner, token) in chunk)
          switch (token) {
            null => [
              _multicall.address,
              true,
              getEthBalance.encodeCall([EthereumAddress.fromHex(owner)]),
            ],
            final String contract => [
              EthereumAddress.fromHex(contract),
              true,
              _balanceOf.encodeCall([EthereumAddress.fromHex(owner)]),
            ],
          },
      ];

      final response = await _client.call(
        contract: _multicall,
        function: aggregate3,
        params: [calls],
      );

      final results = response.first as List<dynamic>;

      for (final (position, key) in chunk.indexed) {
        final [success as bool, data as Uint8List] = results[position] as List<dynamic>;
        if (!success || data.length < 32) continue;

        result[key] = bytesToUnsignedInt(data.sublist(0, 32));
      }
    }

    return result;
  }
}