import 'dart:convert';
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/electrum_balance.dart';
import 'package:cw_core/amount/money.dart';
import "package:cw_core/crypto_currency.dart";
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/encryption_file_utils.dart';
import 'package:cw_bitcoin/electrum_derivations.dart';
import 'package:cw_core/pathForWallet.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_core/wallet_type.dart';

class ElectrumWalletSnapshot {
  ElectrumWalletSnapshot({
    required this.name,
    required this.type,
    required this.password,
    required this.mnemonic,
    required this.xpub,
    required this.addresses,
    required this.balance,
    required this.regularAddressIndex,
    required this.changeAddressIndex,
    required this.addressPageType,
    required this.silentAddresses,
    required this.silentAddressIndex,
    required this.mwebAddresses,
    required this.alwaysScan,
    this.birthdayPending = false,
    required this.useLightning,
    this.cachedLightningAddress,
    this.passphrase,
    this.derivationType,
    this.derivationPath,
    this.lightningBalance,
    this.accountBalances,
  });

  final String name;
  final String password;
  final WalletType type;
  final String? addressPageType;

  @deprecated
  String? mnemonic;

  @deprecated
  String? xpub;

  @deprecated
  String? passphrase;

  List<BitcoinAddressRecord> addresses;
  List<BitcoinSilentPaymentAddressRecord> silentAddresses;
  List<BitcoinAddressRecord> mwebAddresses;
  bool alwaysScan;
  bool birthdayPending;
  bool useLightning;
  String? cachedLightningAddress;

  ElectrumBalance balance;
  ElectrumBalance? lightningBalance;
  Map<int, ElectrumBalance>? accountBalances;
  Map<String, int> regularAddressIndex;
  Map<String, int> changeAddressIndex;
  int silentAddressIndex;
  DerivationType? derivationType;
  String? derivationPath;

  static Map<int, ElectrumBalance> _balancesFromJson(
      Map<String, dynamic> source,
      CryptoCurrency currency,
      ) {
    final balances = <int, ElectrumBalance>{};
    for (final entry in source.entries) {
      final index = int.tryParse(entry.key);
      final value = entry.value;
      final balance = value is String ? ElectrumBalance.fromJSON(value, currency) : null;
      if (index != null && balance != null) balances[index] = balance;
    }
    return balances;
  }

  static Future<ElectrumWalletSnapshot> load(EncryptionFileUtils encryptionFileUtils, String name,
      WalletType type, String password, BasedUtxoNetwork network) async {
    final path = await pathForWallet(name: name, type: type);
    final jsonSource = await encryptionFileUtils.read(path: path, password: password);
    final data = json.decode(jsonSource) as Map;
    final mnemonic = data['mnemonic'] as String?;
    final xpub = data['xpub'] as String?;
    final passphrase = data['passphrase'] as String? ?? '';

    final addressesTmp = data['addresses'] as List? ?? <Object>[];
    final addresses = addressesTmp
        .whereType<String>()
        .map((addr) => BitcoinAddressRecord.fromJSON(addr, network: network))
        .toList();

    final silentAddressesTmp = data['silent_addresses'] as List? ?? <Object>[];
    final silentAddresses = silentAddressesTmp
        .whereType<String>()
        .map((addr) => BitcoinSilentPaymentAddressRecord.fromJSON(addr, network: network))
        .toList();

    final mwebAddressTmp = data['mweb_addresses'] as List? ?? <Object>[];
    final mwebAddresses = mwebAddressTmp
        .whereType<String>()
        .map((addr) => BitcoinAddressRecord.fromJSON(addr, network: network))
        .toList();

    final alwaysScan = data['alwaysScan'] as bool? ?? false;
    final birthdayPending = data['birthdayPending'] as bool? ?? false;
    final useLightning = data['useLightning'] as bool? ?? true;
    final cachedLightningAddress = data['cachedLightningAddress'] as String?;

    final currency = walletTypeToCryptoCurrency(type);
    final balance = ElectrumBalance.fromJSON(data['balance'] as String?, currency) ??
        ElectrumBalance(
          confirmed: Money.zero(currency),
          unconfirmed: Money.zero(currency),
          frozen: Money.zero(currency),
        );
    final lightningBalance =
        ElectrumBalance.fromJSON(data['lightningBalance'] as String?, CryptoCurrency.btcln);
    final accountBalancesJson = data["accountBalances"];
    final accountBalances = accountBalancesJson is Map<String, dynamic>
        ? _balancesFromJson(accountBalancesJson, currency)
        : null;

    var regularAddressIndexByType = {SegwitAddresType.p2wpkh.toString(): 0};
    var changeAddressIndexByType = {SegwitAddresType.p2wpkh.toString(): 0};
    var silentAddressIndex = 0;

    final derivationType = DerivationType
        .values[(data['derivationTypeIndex'] as int?) ?? DerivationType.electrum.index];
    final derivationPath = data['derivationPath'] as String? ?? electrum_path;

    try {
      regularAddressIndexByType = {
        SegwitAddresType.p2wpkh.toString(): int.parse(data['account_index'] as String? ?? '0')
      };
      changeAddressIndexByType = {
        SegwitAddresType.p2wpkh.toString():
            int.parse(data['change_address_index'] as String? ?? '0')
      };
      silentAddressIndex = int.parse(data['silent_address_index'] as String? ?? '0');
    } catch (_) {
      try {
        regularAddressIndexByType = data["account_index"] as Map<String, int>? ?? {};
        changeAddressIndexByType = data["change_address_index"] as Map<String, int>? ?? {};
      } catch (_) {}
    }

    return ElectrumWalletSnapshot(
      name: name,
      type: type,
      password: password,
      passphrase: passphrase,
      mnemonic: mnemonic,
      xpub: xpub,
      addresses: addresses,
      balance: balance,
      lightningBalance: lightningBalance,
      accountBalances: accountBalances,
      regularAddressIndex: regularAddressIndexByType,
      changeAddressIndex: changeAddressIndexByType,
      addressPageType: data['address_page_type'] as String?,
      derivationType: derivationType,
      derivationPath: derivationPath,
      silentAddresses: silentAddresses,
      silentAddressIndex: silentAddressIndex,
      mwebAddresses: mwebAddresses,
      alwaysScan: alwaysScan,
      birthdayPending: birthdayPending,
      useLightning: useLightning,
      cachedLightningAddress: cachedLightningAddress,
    );
  }
}
