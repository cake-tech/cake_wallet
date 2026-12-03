import "dart:io";

import 'package:cake_wallet/generated/i18n.dart';
import "package:cake_wallet/new-ui/pages/keychain_restore.dart";
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/src/widgets/alert_with_one_action.dart';
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import 'package:cake_wallet/src/widgets/option_tile.dart';
import 'package:cake_wallet/themes/core/material_base_theme.dart';
import 'package:cake_wallet/utils/device_info.dart';
import 'package:cake_wallet/utils/feature_flag.dart';
import 'package:cake_wallet/utils/permission_handler.dart';
import 'package:cake_wallet/utils/responsive_layout_util.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/restore/wallet_restore_from_qr_code.dart';
import 'package:cw_core/wallet_info.dart';
import "package:cw_keychain/cw_keychain.dart";
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class RestoreOptionsPage extends BasePage {
  RestoreOptionsPage({required this.isNewInstall, required this.keychain});

  @override
  String get title => S.current.restore_restore_wallet;
  final bool isNewInstall;
  final CwKeychain keychain;

  @override
  Widget body(BuildContext context) => _RestoreOptionsBody(
        isNewInstall: isNewInstall,
        themeType: currentTheme.type,
    keychain: keychain,
      );
}

class _RestoreOptionsBody extends StatefulWidget {
  const _RestoreOptionsBody(
      {required this.isNewInstall, required this.themeType, required this.keychain});

  final bool isNewInstall;
  final ThemeType themeType;
  final CwKeychain keychain;

  @override
  _RestoreOptionsBodyState createState() => _RestoreOptionsBodyState();
}

class _RestoreOptionsBodyState extends State<_RestoreOptionsBody> {
  bool isRestoring = false;
  bool hasKeychain = false;

  @override
  void initState() {
    super.initState();
    checkKeychain();
  }

  Future<void> checkKeychain() async {
    if(widget.isNewInstall) {
      return;
    }

    final available = await widget.keychain.available();
    if (!mounted) return;
    setState(() {
      hasKeychain = available;
    });
  }


  String get imageRestoreHWPath => widget.themeType == ThemeType.dark
      ? 'assets/images/restore_hw_dark.png'
      : 'assets/images/restore_hw.png';

  String get imageRestoreCupcakePath => widget.themeType == ThemeType.dark
      ? 'assets/images/restore_cupcake_dark.png'
      : 'assets/images/restore_cupcake.png';

  String get imageRestoreQRPath => widget.themeType == ThemeType.dark
      ? 'assets/images/restore_qr_dark.png'
      : 'assets/images/restore_qr.png';

  String get imageRestoreHotWalletPath => widget.themeType == ThemeType.dark
      ? 'assets/images/restore_hot_wallet_dark.png'
      : 'assets/images/restore_hot_wallet.png';

  String get imageRestoreBackupPath => widget.themeType == ThemeType.dark
      ? 'assets/images/restore_backup_dark.png'
      : 'assets/images/restore_backup.png';

  @override
  Widget build(BuildContext context) {
    final imageRestoreHW = Image.asset(imageRestoreHWPath, width: 55);
    final imageRestoreCupcake = Image.asset(imageRestoreCupcakePath, width: 55);
    final imageRestoreQR = Image.asset(imageRestoreQRPath, width: 55);
    final imageSeedKeys = Image.asset(imageRestoreHotWalletPath, width: 55);
    final imageRestoreBackup = Image.asset(imageRestoreBackupPath, width: 55);
    final imageKeychain = CakeImageWidget(imageUrl: "assets/new-ui/cloud_keys.svg", width:55);
    final keychainName = Platform.isAndroid ? "Keystore" : "Keychain";

    return Center(
      child: Container(
        width: ResponsiveLayoutUtilBase.kDesktopMaxWidthConstraint,
        height: double.infinity,
        padding: EdgeInsets.symmetric(vertical: 24, horizontal: 24),
        child: SingleChildScrollView(
          child: Column(
            children: <Widget>[
              OptionTile(
                key: ValueKey('restore_options_from_seeds_or_keys_button_key'),
                onPressed: () => Navigator.pushNamed(context, Routes.restoreWalletFromSeedKeys),
                image: imageSeedKeys,
                title: S.of(context).restore_title_from_seed_keys,
                description: S.of(context).restore_description_from_seed_keys,
              ),
              if (FeatureFlag.hasBitcoinViewOnly && DeviceInfo.instance.isMobile)
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: OptionTile(
                    key: ValueKey('restore_options_from_cupcake_button_key'),
                    onPressed: () => _onScanQRCode(context),
                    image: imageRestoreCupcake,
                    title: S.of(context).restore_title_from_cupcake,
                    description: S.of(context).restore_description_from_cupcake,
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(top: 12),
                child: OptionTile(
                  key: ValueKey('restore_options_from_hardware_wallet_button_key'),
                  onPressed: () =>
                      Navigator.pushNamed(context, Routes.restoreWalletFromHardwareWallet),
                  image: imageRestoreHW,
                  title: S.of(context).restore_title_from_hardware_wallet,
                  description: S.of(context).restore_description_from_hardware_wallet,
                ),
              ),
              if (widget.isNewInstall)
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: OptionTile(
                    key: ValueKey('restore_options_from_backup_button_key'),
                    onPressed: () => Navigator.pushNamed(context, Routes.restoreFromBackup),
                    image: imageRestoreBackup,
                    title: S.of(context).restore_title_from_backup,
                    description: S.of(context).restore_description_from_backup,
                  ),
                ),
              if (DeviceInfo.instance.isMobile)
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: OptionTile(
                    key: ValueKey('restore_options_from_qr_button_key'),
                    onPressed: () => _onScanQRCode(context),
                    image: imageRestoreQR,
                    title: S.of(context).scan_qr_code,
                    description: S.of(context).cold_or_recover_wallet,
                  ),
                ),
              if(!widget.isNewInstall && hasKeychain)
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: OptionTile(
                    onPressed: ()=>Navigator.of(context).pushNamed(Routes.keychainRestorePage, arguments: KeychainRestorePageParams(isInitial: false)),
                    image: imageKeychain,
                    title: keychainName,
                    description: S.of(context).restore_from_keychain_desc(keychainName.toLowerCase()),
                  )
                )
            ],
          ),
        ),
      ),
    );
  }

  void _showQRScanError(BuildContext context, String error) {
    if (mounted) {
      setState(() => isRestoring = false);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        showPopUp<void>(
            context: context,
            builder: (BuildContext context) {
              return AlertWithOneAction(
                  alertTitle: S.current.error,
                  alertContent: error,
                  buttonText: S.of(context).ok,
                  buttonAction: () => Navigator.of(context).pop());
            });
      }
    });
  }

  Future<void> _onScanQRCode(BuildContext context) async {
    final isCameraPermissionGranted =
        await PermissionHandler.checkPermission(Permission.camera, context);

    if (!isCameraPermissionGranted) return;
    try {
      if (isRestoring) return;

      setState(() => isRestoring = true);

      final restoredWallet = await WalletRestoreFromQRCode.scanQRCodeForRestoring(context);

      final params = {
        'walletType': restoredWallet.type,
        'restoredWallet': restoredWallet,
        'hardwareWalletType': HardwareWalletType.cupcake,
      };

      Navigator.pushNamed(context, Routes.restoreWallet, arguments: params).then((_) {
        if (mounted) setState(() => isRestoring = false);
      });
    } catch (e) {
      if (mounted) setState(() => isRestoring = false);
      _showQRScanError(context, e.toString());
    }
  }
}
