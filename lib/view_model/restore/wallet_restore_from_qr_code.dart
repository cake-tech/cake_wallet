import 'dart:convert';

import 'package:cake_wallet/core/address_resolver/address_resolver_utils.dart';
import 'package:cake_wallet/core/seed_validator.dart';
import "package:cake_wallet/core/wallet_network.dart";
import 'package:cake_wallet/entities/qr_scanner.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/widgets/alert_with_one_action.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/restore/restore_mode.dart';
import 'package:cake_wallet/view_model/restore/restore_wallet.dart';
import "package:cake_wallet/wallet_type_utils.dart";
import "package:cake_wallet/wallet_types.g.dart";
import 'package:cake_wallet/zcash/zcash.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/wallet_type.dart';
import 'package:bip39/bip39.dart' as bip39;
import 'package:flutter/cupertino.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:collection/collection.dart';
import 'package:polyseed/polyseed.dart';

class WalletRestoreFromQRCode {
  WalletRestoreFromQRCode();

  static const Map<String, WalletType> _walletTypeMap = {
    'monero': WalletType.monero,
    'monero-wallet': WalletType.monero,
    'monero_wallet': WalletType.monero,
    'bitcoin': WalletType.bitcoin,
    'bitcoin-wallet': WalletType.bitcoin,
    'bitcoin_wallet': WalletType.bitcoin,
    'litecoin': WalletType.litecoin,
    'litecoin-wallet': WalletType.litecoin,
    'litecoin_wallet': WalletType.litecoin,
    'ethereum-wallet': WalletType.ethereum,
    'polygon-wallet': WalletType.polygon,
    'base-wallet': WalletType.base,
    'arbitrum-wallet': WalletType.arbitrum,
    'bsc-wallet': WalletType.bsc,
    "robinhood-wallet": WalletType.robinhood,
    'nano-wallet': WalletType.nano,
    'nano_wallet': WalletType.nano,
    'bitcoincash': WalletType.bitcoinCash,
    'bitcoincash-wallet': WalletType.bitcoinCash,
    'bitcoincash_wallet': WalletType.bitcoinCash,
    'solana-wallet': WalletType.solana,
    'tron': WalletType.tron,
    'tron-wallet': WalletType.tron,
    'tron_wallet': WalletType.tron,
    'wownero': WalletType.wownero,
    'wownero-wallet': WalletType.wownero,
    'wownero_wallet': WalletType.wownero,
    'zano': WalletType.zano,
    'zano-wallet': WalletType.zano,
    'zano_wallet': WalletType.zano,
    'decred': WalletType.decred,
    'decred-wallet': WalletType.decred,
    'decred_wallet': WalletType.decred,
    'dogecoin': WalletType.dogecoin,
    'dogecoin-wallet': WalletType.dogecoin,
    'dogecoin_wallet': WalletType.dogecoin,
    'zcash': WalletType.zcash,
    'zcash-wallet': WalletType.zcash,
    'zcash_wallet': WalletType.zcash,
  };

  static WalletType? _extractWalletType(String code) {
    final sortedKeys = _walletTypeMap.keys.toList()..sort((a, b) => b.length.compareTo(a.length));

    final extracted = sortedKeys.firstWhereOrNull((key) => code.toLowerCase().contains(key));

    if (code.startsWith("xpub")) return WalletType.bitcoin;
    if (code.startsWith("zpub")) return WalletType.bitcoin;

    if (extracted == null) {
      // Special case for view-only monero wallet
      try {
        final codeParsed = json.decode(code);
        if (codeParsed["version"] == 0 &&
            codeParsed["primaryAddress"] != null &&
            codeParsed["privateViewKey"] != null &&
            codeParsed["restoreHeight"] != null) {
          return WalletType.monero;
        }
      } catch (e) {
        return null;
      }
    }
    return _walletTypeMap[extracted];
  }

  static String? _extractAddressFromUrl(String rawString, WalletType type, int? chainId) {
    try {
      return AddressResolverUtils.extractAddressByType(
        raw: rawString,
        type: walletTypeToCryptoCurrency(type, chainId: chainId),
        requireSurroundingWhitespaces: false,
      );
    } catch (_) {
      return null;
    }
  }

  static String? _extractSeedPhraseFromUrl(String rawString, WalletType walletType) {
    RegExp _getPattern(int wordCount) =>
        RegExp(r'(?<=\W|^)((?:\w+\s+){' + (wordCount - 1).toString() + r'}\w+)(?=\W|$)');

    final List<int> patternCounts = [12, 13, 14, 16, 18, 24, 25, 26];

    for (final count in patternCounts) {
      final pattern = _getPattern(count);
      final match = pattern.firstMatch(rawString);
      if (match != null) {
        return match.group(1)?.trim();
      }
    }
    return null;
  }

  static Future<RestoredWallet> scanQRCodeForRestoring(BuildContext context) async {
    String? code = await presentQRScanner(context);
    if (code == null) throw ScanValueException("QR scan is cancelled");
    if (code.isEmpty) throw ScanValueException('Unexpected scan QR code value: value is empty');

    final accountsQr = zcash?.decodeZcashAccountsQr(code);
    if (accountsQr != null) {
      if (accountsQr.accounts.isEmpty) {
        throw ScanValueException('No Zcash accounts found');
      }
      final account = accountsQr.accounts.firstWhere(
        (item) => item.index == 0,
        orElse: () => accountsQr.accounts.first,
      );
      final name = account.name;
      return RestoredWallet(
        restoreMode: WalletRestoreMode.keys,
        type: WalletType.zcash,
        address: null,
        name: name == null || name.isEmpty ? null : name,
        privateKey: account.ufvk,
        accountIndex: account.index,
        height: 0,
      );
    }

    if (code.startsWith("[")) code = code.substring(code.indexOf("]") + 1);

    String formattedUri = '';
    WalletType? walletType = _extractWalletType(code);
    int? chainId;
    final prefix = code.startsWith('xpub')
        ? 'xpub'
        : code.startsWith('zpub')
        ? 'zpub'
        : '????';
    if (walletType == null) {
      final WalletNetwork? network;
      if (isSingleCoin) {
        network = WalletNetwork.builtin(availableWalletTypes.first);
      } else {
        await _specifyWalletAssets(context, "Can't determine wallet type, please pick it manually");
        network =
            await Navigator.pushNamed(context, Routes.restoreWalletTypeFromQR) as WalletNetwork?;
      }

      if (network == null) throw ScanValueException("Failed to determine wallet type.");
      walletType = network.type;
      chainId = network.chainId;

      final seedPhrase = _extractSeedPhraseFromUrl(code, walletType);

      formattedUri = seedPhrase != null
          ? '$walletType:?seed=$seedPhrase'
          : code.startsWith(prefix)
              ? '$walletType:?$prefix=$code'
              : throw BadMnemonicException('Failed to determine valid seed phrase');
    } else {
      final index = code.indexOf(':');
      final query = code.substring(index + 1).replaceAll('?', '&');
      formattedUri = code.startsWith(prefix) ? '$walletType:?$prefix=$code' : '$walletType:?$query';
    }

    final uri = Uri.parse(formattedUri);
    Map<String, dynamic> queryParameters = {...uri.queryParameters};

    if(!availableWalletTypes.contains(walletType)) {
      throw BadWalletTypeException("This wallet cannot be used in this app.", walletType);
    }

    if (queryParameters['seed'] == null) {
      queryParameters['seed'] = _extractSeedPhraseFromUrl(code, walletType);
    }
    if (queryParameters['address'] == null) {
      queryParameters["address"] = _extractAddressFromUrl(code, walletType, chainId);
    }

    Map<String, dynamic> credentials = {
      "type": walletType,
      ...queryParameters,
      "raw_qr": code,
      "chainId": chainId,
    };

    credentials['mode'] = _determineWalletRestoreMode(credentials);

    switch (credentials['mode']) {
      case WalletRestoreMode.txids:
        return RestoredWallet.fromTxIds(credentials);
      case WalletRestoreMode.seed:
        return RestoredWallet.fromSeed(credentials);
      case WalletRestoreMode.keys:
        return RestoredWallet.fromKey(credentials);
      default:
        throw ScanValueException('Unexpected restore mode: ${credentials['mode']}');
    }
  }

  static WalletRestoreMode _determineWalletRestoreMode(Map<String, dynamic> credentials) {
    final type = credentials['type'] as WalletType;
    if (credentials.containsKey('tx_payment_id')) {
      final txIdValue = credentials['tx_payment_id'] as String? ?? '';
      if (txIdValue.isNotEmpty) return WalletRestoreMode.txids;
      throw ScanValueException('Unexpected restore mode: tx_payment_id is invalid');
    }

    if (credentials.containsKey("xpub") || credentials.containsKey("zpub")) {
      return WalletRestoreMode.keys;
    }

    if (credentials['seed'] != null) {
      final seedValue = credentials['seed'] as String;
      final words = SeedValidator.getWordList(type: type, language: 'english');

      if ((type == WalletType.monero || type == WalletType.wownero) &&
          Polyseed.isValidSeed(seedValue)) {
        return WalletRestoreMode.seed;
      }

      if ((type == WalletType.monero || type == WalletType.wownero)) {
        return WalletRestoreMode.seed;
      }

      seedValue.split(' ').forEach((element) {
        if (!words.contains(element)) {
          throw ScanValueException(
              "Unexpected restore mode: mnemonic_seed is invalid or doesn't match wallet type");
        }
      });
      if (isEVMCompatibleChain(type) && !bip39.validateMnemonic(seedValue)) {
        throw BadMnemonicException(
          'EVM mnemonic has an invalid checksum. Please check the seed phrase for typos.',
        );
      }
      return WalletRestoreMode.seed;
    }

    if (credentials.containsKey('spend_key') || credentials.containsKey('view_key')) {
      final spendKeyValue = credentials['spend_key'] as String? ?? '';
      final viewKeyValue = credentials['view_key'] as String? ?? '';

      return spendKeyValue.isNotEmpty || viewKeyValue.isNotEmpty
          ? WalletRestoreMode.keys
          : throw ScanValueException('Unexpected restore mode: spend_key or view_key is invalid');
    }

    if (isEVMCompatibleChain(type) && credentials.containsKey('private_key')) {
      final privateKey = credentials['private_key'] as String;
      if (privateKey.isEmpty) {
        throw ScanValueException('Unexpected restore mode: private_key');
      }
      return WalletRestoreMode.keys;
    }

    if ((type == WalletType.nano || type == WalletType.banano) &&
        credentials.containsKey('hexSeed')) {
      final hexSeed = credentials['hexSeed'] as String;
      if (hexSeed.isEmpty) {
        throw ScanValueException('Unexpected restore mode: hexSeed');
      }
      return WalletRestoreMode.seed;
    }

    if (type == WalletType.solana && credentials.containsKey('private_key')) {
      final privateKey = credentials['private_key'] as String;
      if (privateKey.isEmpty) {
        throw ScanValueException('Unexpected restore mode: private_key');
      }
      return WalletRestoreMode.keys;
    }

    if (type == WalletType.tron && credentials.containsKey('private_key')) {
      final privateKey = credentials['private_key'] as String;
      if (privateKey.isEmpty) {
        throw ScanValueException('Unexpected restore mode: private_key');
      }
      return WalletRestoreMode.keys;
    }

    if (type == WalletType.zcash && credentials.containsKey('private_key')) {
      final privateKey = credentials['private_key'] as String;
      if (privateKey.isEmpty) {
        throw ScanValueException('Unexpected restore mode: private_key');
      }
      return WalletRestoreMode.keys;
    }

    if (type == WalletType.monero) {
      final codeParsed = json.decode(credentials['raw_qr'].toString());
      if (codeParsed["version"] != 0)
        throw UnimplementedError("Found view-only restore with unsupported version");
      if (codeParsed["primaryAddress"] == null ||
          codeParsed["privateViewKey"] == null ||
          codeParsed["restoreHeight"] == null) {
        throw UnimplementedError("Missing one or more attributes in the JSON");
      }
      return WalletRestoreMode.keys;
    }

    throw ScanValueException('Unexpected restore mode: restore params are invalid');
  }
}

Future<void> _specifyWalletAssets(BuildContext context, String error) async {
  await showPopUp<void>(
    context: context,
    builder: (BuildContext context) {
      return AlertWithOneAction(
        alertTitle: S.current.error,
        alertContent: error,
        buttonText: S.of(context).ok,
        buttonAction: () => Navigator.of(context).pop(),
      );
    },
  );
}
