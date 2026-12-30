import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/address_from_output.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_core/bitcoin_cash_token.dart";
import "package:cw_core/wallet_type.dart";

class AccountTransactionBuilder {
  AccountTransactionBuilder._();

  static List<ElectrumTransactionInfo> build(
      ElectrumTransactionBundle bundle, {
        required String txId,
        required WalletType type,
        required BasedUtxoNetwork network,
        required Map<int, Set<String>> addressesByAccount,
        required bool splitByAccount,
        int? height,
        List<BitcoinCashToken> tokens = const [],
      }) {
    ElectrumTransactionInfo buildInfo(Set<String> addresses, int? accountIndex) {
      final info = ElectrumTransactionInfo.fromElectrumBundle(
        bundle,
        type,
        network,
        addresses: addresses,
        height: height,
        tokens: tokens,
      );
      info.id = txId;
      info.accountIndex = accountIndex;
      return info;
    }

    final owners = splitByAccount ? _owners(bundle, network, addressesByAccount) : <int>{};

    if (owners.isEmpty) {
      final allAddresses = addressesByAccount.values.expand((addresses) => addresses).toSet();
      return [buildInfo(allAddresses, null)];
    }

    return [for (final account in owners) buildInfo(addressesByAccount[account]!, account)];
  }

  static Set<int> _owners(
      ElectrumTransactionBundle bundle,
      BasedUtxoNetwork network,
      Map<int, Set<String>> addressesByAccount,
      ) {
    final txAddresses = {
      ..._inputAddresses(bundle, network),
      ..._outputAddresses(bundle, network),
    };

    return {
      for (final entry in addressesByAccount.entries)
        if (txAddresses.any(entry.value.contains)) entry.key,
    };
  }

  static List<String> _inputAddresses(ElectrumTransactionBundle bundle, BasedUtxoNetwork network) {
    final inputs = bundle.originalTransaction.inputs;
    final addresses = <String>[];

    for (var i = 0; i < inputs.length && i < bundle.ins.length; i++) {
      final spentOutputs = bundle.ins[i]?.outputs;
      final outputIndex = inputs[i].txIndex;
      if (spentOutputs == null || outputIndex >= spentOutputs.length) continue;

      addresses.add(addressFromOutputScript(spentOutputs[outputIndex].scriptPubKey, network));
    }

    return addresses;
  }

  static Iterable<String> _outputAddresses(
      ElectrumTransactionBundle bundle,
      BasedUtxoNetwork network,
      ) =>
      bundle.originalTransaction.outputs
          .map((output) => addressFromOutputScript(output.scriptPubKey, network));
}