import "package:cw_core/crypto_currency.dart";
import "package:cw_core/wallet_account.dart";
import "package:cw_evm/evm_erc20_balance.dart";
import "package:mobx/mobx.dart";
import "package:web3dart/web3dart.dart";

String evmAccountDerivationPath(int index) => "m/44'/60'/$index'/0/0";

String evmAccountHistoryFileName(String baseFileName, int accountIndex) =>
    accountIndex == 0 ? baseFileName : "${baseFileName}_account_$accountIndex";

class EVMChainAccount {
  EVMChainAccount({
    required this.index,
    this.label,
    this.address = "",
    this.credentials,
    ObservableMap<CryptoCurrency, EVMChainERC20Balance>? balance,
    Map<int, BigInt>? nativeBalanceByChainId,
  })  : balance = balance ?? ObservableMap<CryptoCurrency, EVMChainERC20Balance>(),
        nativeBalanceByChainId = nativeBalanceByChainId ?? {};

  factory EVMChainAccount.fromJson(Map<String, dynamic> json) => EVMChainAccount(
        index: json["index"] as int,
        address: json["address"] as String? ?? "",
        nativeBalanceByChainId: {
          for (final MapEntry(:key, :value)
              in ((json["native_balances"] as Map?) ?? const {}).cast<String, String>().entries)
            int.parse(key): BigInt.parse(value),
        },
      );

  final int index;
  final String? label;
  String address;
  Credentials? credentials;
  final ObservableMap<CryptoCurrency, EVMChainERC20Balance> balance;
  final Map<int, BigInt> nativeBalanceByChainId;

  Map<String, dynamic> toJson() => {
        "index": index,
        "address": address,
        "native_balances": {
          for (final MapEntry(:key, :value) in nativeBalanceByChainId.entries)
            "$key": value.toString(),
        },
      };
}

class EVMChainWalletAccount implements WalletAccount<EVMChainERC20Balance> {
  EVMChainWalletAccount({
    required this.index,
    required this.label,
    required EVMChainERC20Balance Function() balance,
  }) : _balance = balance;

  final EVMChainERC20Balance Function() _balance;

  @override
  final int index;

  @override
  final String? label;

  @override
  EVMChainERC20Balance get balance => _balance();
}
