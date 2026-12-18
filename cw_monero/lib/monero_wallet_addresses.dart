import 'package:cw_core/account.dart';
import "package:cw_core/address_entry.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import 'package:cw_core/payment_uris.dart';
import "package:cw_core/receive_page_option.dart";
import 'package:cw_core/subaddress.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_addresses.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:cw_monero/api/subaddress_list.dart' as subaddress_list;
import 'package:cw_monero/api/wallet.dart';
import 'package:cw_monero/monero_account_list.dart';
import 'package:cw_monero/monero_subaddress_list.dart';
import 'package:cw_monero/monero_transaction_history.dart';
import 'package:mobx/mobx.dart';

part 'monero_wallet_addresses.g.dart';

class MoneroWalletAddresses = MoneroWalletAddressesBase with _$MoneroWalletAddresses;

abstract class MoneroWalletAddressesBase extends WalletAddresses with Store {
  MoneroWalletAddressesBase(
      WalletInfo walletInfo, MoneroTransactionHistory moneroTransactionHistory)
      : accountList = MoneroAccountList(),
        _moneroTransactionHistory = moneroTransactionHistory,
        subaddressList = MoneroSubaddressList(),
        address = '',
        super(walletInfo);

  final MoneroTransactionHistory _moneroTransactionHistory;
  @override
  @observable
  String address;

  @override
  String get primaryAddress => getAddress(accountIndex: account?.id ?? 0, addressIndex: 0);

  @override
  String get latestAddress {
    var addressIndex = subaddress_list.numSubaddresses(account?.id ?? 0) - 1;
    var address = getAddress(accountIndex: account?.id ?? 0, addressIndex: addressIndex);
    while (hiddenAddresses.contains(address)) {
      addressIndex++;
      address = getAddress(accountIndex: account?.id ?? 0, addressIndex: addressIndex);
      subaddressList.update(accountIndex: account?.id ?? 0);
    }
    return address;
  }

  @override
  String addressFor(ReceivePageOption type) =>
      hiddenAddresses.contains(address) ? latestAddress : address;

  @override
  PaymentURI paymentUriFor(ReceivePageOption type, String amount, {CryptoCurrency? token}) =>
      MoneroURI(address: addressFor(type), amount: amount);

  @override
  String get addressForExchange {
    var addressIndex = subaddress_list.numSubaddresses(account?.id ?? 0) - 1;
    var address = getAddress(accountIndex: account?.id ?? 0, addressIndex: addressIndex);
    while (hiddenAddresses.contains(address) ||
        manualAddresses.contains(address) ||
        subaddress_list
            .getRawLabel(accountIndex: account?.id ?? 0, addressIndex: addressIndex)
            .isNotEmpty) {
      addressIndex++;
      address = getAddress(accountIndex: account?.id ?? 0, addressIndex: addressIndex);
      subaddressList.update(accountIndex: account?.id ?? 0);
    }
    return address;
  }

  @observable
  Account? account;

  @observable
  Subaddress? subaddress;

  MoneroSubaddressList subaddressList;

  MoneroAccountList accountList;

  Set<String> usedAddresses = Set();

  @override
  Future<void> init() async {
    accountList.update();
    account = accountList.accounts.isEmpty
        ? Account(id: 0, label: "Primary address")
        : accountList.accounts.first;
    await updateSubaddressList(accountIndex: account?.id ?? 0);
    await updateAddressesInBox();
  }

  @override
  Future<void> updateAddressesInBox() async {
    try {
      final _subaddressList = MoneroSubaddressList();

      addressesMap.clear();
      addressInfos.clear();

      for (final account in accountList.accounts) {
        await _subaddressList.update(accountIndex: account.id);
        _subaddressList.subaddresses.forEach((subaddress) {
          addressesMap[subaddress.address] = subaddress.label;
          addressInfos[account.id] ??= [];
          addressInfos[account.id]?.add(WalletInfoAddressInfo(
              walletInfoId: walletInfo.internalId,
              mapKey: account.id,
              accountIndex: account.id,
              address: subaddress.address,
              label: subaddress.label));
        });
      }

      await saveAddressesInBox();
    } catch (e) {
      printV(e.toString());
    }
  }

  bool validate() {
    accountList.update();
    final accountListLength = accountList.accounts.length;

    if (accountListLength <= 0) {
      return false;
    }

    subaddressList.update(accountIndex: accountList.accounts.first.id);
    final subaddressListLength = subaddressList.subaddresses.length;

    if (subaddressListLength <= 0) {
      return false;
    }

    return true;
  }

  Future<void> updateSubaddressList({required int accountIndex}) async {
    await subaddressList.update(accountIndex: accountIndex);
    address = subaddressList.subaddresses.isNotEmpty
        ? subaddressList.subaddresses.first.address
        : getAddress();
  }

  Future<void> updateUsedSubaddress() async {
    final transactions = _moneroTransactionHistory.transactions.values.toList();

    transactions.forEach((element) {
      final accountIndex = element.additionalInfo['accountIndex'] as int? ?? 0;
      final addressIndex = element.additionalInfo['addressIndex'] as int? ?? 0;
      usedAddresses.add(getAddress(accountIndex: accountIndex, addressIndex: addressIndex));
    });
  }

  Future<void> updateUnusedSubaddress(
      {required int accountIndex, required String defaultLabel}) async {
    await subaddressList.updateWithAutoGenerate(
        accountIndex: accountIndex,
        defaultLabel: defaultLabel,
        usedAddresses: usedAddresses.toList());
    subaddress = (subaddressList.subaddresses.isEmpty)
        ? Subaddress(id: 0, address: address, label: defaultLabel, balance: '0', txCount: 0)
        : subaddressList.subaddresses.last;
    if (num.tryParse(subaddress!.balance ?? '0') != 0) {
      getAddress(accountIndex: accountIndex, addressIndex: (subaddress?.id ?? 0) + 1);
    }

    final isShownStillUnused = !usedAddresses.contains(address) &&
        !hiddenAddresses.contains(address) &&
        subaddressList.subaddresses.any((subaddress) => subaddress.address == address);
    if (!isShownStillUnused) {
      address = subaddress!.address;
    }
  }

  @override
  bool containsAddress(String address) =>
      addressInfos[account?.id ?? 0]?.any((it) => it.address == address) ?? false;

  @override
  PaymentURI getPaymentUri(String amount) => MoneroURI(address: address, amount: amount);

  @override
  List<AddressGroup> addressListFor(ReceivePageOption type) => [
        AddressGroup(
          entries: subaddressList.subaddresses
              .map(
                (subaddress) => AddressEntry(
                  id: subaddress.id,
                  address: subaddress.address,
                  label: subaddress.label,
                  txCount: subaddress.txCount,
                  balance: Money.tryParse(subaddress.balance ?? "", CryptoCurrency.xmr),
                  isHidden: hiddenAddresses.contains(subaddress.address),
                ),
              )
              .toList(),
        ),
      ];
}
