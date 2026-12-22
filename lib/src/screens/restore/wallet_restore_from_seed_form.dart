import 'package:cake_wallet/core/wallet_name_validator.dart';
import 'package:cw_core/generate_name.dart';
import 'package:cake_wallet/entities/seed_type.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/widgets/base_text_form_field.dart';
import 'package:cake_wallet/src/widgets/blockchain_height_widget.dart';
import 'package:cake_wallet/src/widgets/picker.dart';
import 'package:cake_wallet/src/widgets/seed_language_picker.dart';
import 'package:cake_wallet/src/widgets/seed_widget.dart';
import 'package:cake_wallet/utils/show_pop_up.dart';
import 'package:cake_wallet/view_model/restore/restore_wallet.dart';
import 'package:cake_wallet/view_model/seed_settings_view_model.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:mobx/mobx.dart';
import 'package:polyseed/polyseed.dart';
import "package:cake_wallet/utils/test_id.dart";

class WalletRestoreFromSeedForm extends StatefulWidget {
  WalletRestoreFromSeedForm({
    Key? key,
    required this.displayLanguageSelector,
    required this.displayBlockHeightSelector,
    required this.type,
    required this.displayWalletPassword,
    required this.seedSettingsViewModel,
    this.blockHeightFocusNode,
    this.restoredWallet,
    this.onHeightOrDateEntered,
    this.onSeedChange,
    this.onLanguageChange,
    this.onPasswordChange,
    this.onRepeatedPasswordChange,
  }) : super(key: key);

  final WalletType type;
  final bool displayLanguageSelector;
  final bool displayBlockHeightSelector;
  final bool displayWalletPassword;
  final SeedSettingsViewModel seedSettingsViewModel;
  final FocusNode? blockHeightFocusNode;
  final RestoredWallet? restoredWallet;
  final Function(bool)? onHeightOrDateEntered;
  final void Function(String)? onSeedChange;
  final void Function(String)? onLanguageChange;
  final void Function(String)? onPasswordChange;
  final void Function(String)? onRepeatedPasswordChange;

  @override
  WalletRestoreFromSeedFormState createState() =>
      WalletRestoreFromSeedFormState('English', displayWalletPassword: displayWalletPassword);
}

class WalletRestoreFromSeedFormState extends State<WalletRestoreFromSeedForm> {
  WalletRestoreFromSeedFormState(this.language, {required bool displayWalletPassword})
      : seedWidgetStateKey = GlobalKey<SeedWidgetState>(),
        blockchainHeightKey = GlobalKey<BlockchainHeightState>(),
        formKey = GlobalKey<FormState>(),
        languageController = TextEditingController(),
        nameTextEditingController = TextEditingController(),
        passwordTextEditingController = displayWalletPassword ? TextEditingController() : null,
        repeatedPasswordTextEditingController =
            displayWalletPassword ? TextEditingController() : null,
        seedTypeController = TextEditingController();

  final GlobalKey<SeedWidgetState> seedWidgetStateKey;
  final GlobalKey<BlockchainHeightState> blockchainHeightKey;
  final TextEditingController languageController;
  final TextEditingController nameTextEditingController;
  final TextEditingController? passwordTextEditingController;
  final TextEditingController? repeatedPasswordTextEditingController;
  final TextEditingController seedTypeController;
  final GlobalKey<FormState> formKey;
  late ReactionDisposer moneroSeedTypeReaction;
  String language;

  // Local, sanitized copy of the persisted seed type. The persisted value is
  // global across wallet types, so it can hold a type this wallet does not
  // offer (e.g. bip39 left over when restoring Wownero); the form must not
  // read it directly, and must not rewrite the user's setting just by
  // opening the restore screen.
  MoneroSeedType _seedType = MoneroSeedType.defaultSeedType;

  void Function()? passwordListener;
  void Function()? repeatedPasswordListener;

  String get _baseLanguage => language.replaceAll('POLYSEED_', '').replaceAll('WOWSEED_', '');

  /// The single place where a seed type and a base language name (as shown in
  /// the language picker, e.g. 'Spanish') are combined into the encoded
  /// language string the seed validator understands.
  ///
  /// Combinations the picker never offers are clamped to English instead of
  /// producing a word list that does not match the seed type: Dutch has no
  /// Polyseed list, Korean has no legacy list, and BIP39 restore only
  /// validates English, so a Spanish BIP39 seed must show as invalid rather
  /// than validating against the Polyseed Spanish list.
  ///
  /// wowneroSeed always encodes as plain 'English'. The deprecated 14-word
  /// Wownero seed is restored natively and its word list is not verified in
  /// this repo, so this keeps the current behaviour on purpose: the WOW
  /// 14-word case is only partially addressed until a real deprecated seed
  /// fixture confirms which list it uses.
  static String encodeSeedLanguage(MoneroSeedType type, String baseLanguage) {
    final supported = type == MoneroSeedType.wowneroSeed
        ? baseLanguage == 'English'
        : seedLanguages.any(
            (option) => option.name == baseLanguage && option.supportedSeedTypes.contains(type));
    final lang = supported ? baseLanguage : 'English';

    return (type == MoneroSeedType.polyseed || type == MoneroSeedType.bip39)
        ? 'POLYSEED_$lang'
        : lang;
  }

  static List<MoneroSeedType> _validSeedTypes(WalletType walletType) => switch (walletType) {
        WalletType.monero => [
            MoneroSeedType.legacy,
            MoneroSeedType.polyseed,
            MoneroSeedType.bip39
          ],
        WalletType.wownero => [
            MoneroSeedType.legacy,
            MoneroSeedType.polyseed,
            MoneroSeedType.wowneroSeed
          ],
        _ => [MoneroSeedType.legacy],
      };

  /// Falls back to the default type for this wallet when [type] is not one of
  /// the types it offers, without touching the persisted setting.
  static MoneroSeedType sanitizeSeedType(MoneroSeedType type, WalletType walletType) {
    if (_validSeedTypes(walletType).contains(type)) {
      return type;
    }

    return [WalletType.monero, WalletType.wownero].contains(walletType)
        ? MoneroSeedType.defaultSeedType
        : MoneroSeedType.legacy;
  }

  @override
  void initState() {
    _seedType = sanitizeSeedType(widget.seedSettingsViewModel.moneroSeedType, widget.type);
    _setSeedType(_seedType);
    // Encode before the first build so the seed field validates against the
    // word list matching the selected seed type from the start. Previously
    // the language stayed plain 'English' (the legacy list) while the type
    // was Polyseed, marking roughly half of all valid Polyseed words invalid.
    language = encodeSeedLanguage(_seedType, _baseLanguage);
    _setLanguageLabel(language);

    if (passwordTextEditingController != null) {
      passwordListener = () => widget.onPasswordChange?.call(passwordTextEditingController!.text);
      passwordTextEditingController?.addListener(passwordListener!);
    }

    if (repeatedPasswordTextEditingController != null) {
      repeatedPasswordListener =
          () => widget.onRepeatedPasswordChange?.call(repeatedPasswordTextEditingController!.text);
      repeatedPasswordTextEditingController?.addListener(repeatedPasswordListener!);
    }

    moneroSeedTypeReaction =
        reaction((_) => widget.seedSettingsViewModel.moneroSeedType, (MoneroSeedType item) {
      final sanitized = sanitizeSeedType(item, widget.type);
      // Only react to an actual change of the sanitized type. Applying the
      // type locally before the persisted value updates (seed autodetection)
      // makes this a no-op, so it cannot reset a detected language such as
      // Spanish back to English.
      if (sanitized != _seedType) {
        _applySeedType(sanitized);
      }
    });

    // Sync the encoded language to the parent once this form is mounted; the
    // parent validates through this form's state, which does not exist yet
    // during initState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onLanguageChange?.call(language);
      }
    });

    super.initState();
  }

  @override
  void dispose() {
    moneroSeedTypeReaction();

    if (passwordListener != null) {
      passwordTextEditingController?.removeListener(passwordListener!);
    }

    if (repeatedPasswordListener != null) {
      repeatedPasswordTextEditingController?.removeListener(repeatedPasswordListener!);
    }

    super.dispose();
  }

  void onSeedChange(String seed) {
    if ([WalletType.monero, WalletType.wownero].contains(widget.type) &&
        (seed.split(" ").length == 12 || Polyseed.isValidSeed(seed))) {
      try {
        final lang = PolyseedLang.getByPhrase(seed);

        if (widget.type == WalletType.monero && seed.split(" ").length == 12) {
          _changeSeedType(MoneroSeedType.bip39);
        } else {
          _changeSeedType(MoneroSeedType.polyseed);
        }
        _changeLanguage(lang.nameEnglish);
      } catch (e) {
        printV(e);
      }
    }
    if (widget.type == WalletType.wownero && seed.split(" ").length == 14) {
      _changeSeedType(MoneroSeedType.wowneroSeed);
      _changeLanguage("English");
    }
    widget.onSeedChange?.call(seed);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          SizedBox(height: 8),
          Form(
              key: formKey,
              child: BaseTextFormField(
                key: ValueKey('wallet_restore_from_seed_wallet_name_textfield_key'),
                controller: nameTextEditingController,
                hintText: S.of(context).wallet_name,
                suffixIcon: TestId.merge("wallet_restore_from_seed_wallet_name_refresh_button_key", child: IconButton(
                  key: ValueKey('wallet_restore_from_seed_wallet_name_refresh_button_key'),
                  onPressed: () async {
                    final rName = await generateName();
                    FocusManager.instance.primaryFocus?.unfocus();

                    setState(() {
                      nameTextEditingController.text = rName;
                      nameTextEditingController.selection = TextSelection.fromPosition(
                          TextPosition(offset: nameTextEditingController.text.length));
                    });
                  },
                  icon: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12.0),
                      color: Theme.of(context).colorScheme.surface,
                    ),
                    width: 34,
                    height: 34,
                    child: Image.asset(
                      'assets/images/refresh_icon.png',
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )),
                validator: WalletNameValidator(),
              )),
          Container(height: 20),
          SeedWidget(
            key: seedWidgetStateKey,
            initialSeed: widget.restoredWallet?.mnemonicSeed,
            language: language,
            type: widget.type,
            onSeedChange: onSeedChange,
            seedTextFieldKey: ValueKey('wallet_restore_from_seed_wallet_seeds_textfield_key'),
            pasteButtonKey: ValueKey('wallet_restore_from_seed_wallet_seeds_paste_button_key'),
          ),
          if ([WalletType.monero, WalletType.wownero].contains(widget.type))
            TestId.merge("wallet_restore_from_seed_seedtype_picker_button_key", child: GestureDetector(
              key: ValueKey('wallet_restore_from_seed_seedtype_picker_button_key'),
              onTap: () async {
                await showPopUp<void>(
                  context: context,
                  builder: (_) => Picker(
                    items: _getItems(),
                    selectedAtIndex: _getItems().indexOf(_seedType),
                    mainAxisAlignment: MainAxisAlignment.start,
                    onItemSelected: _changeSeedType,
                    isSeparated: false,
                  ),
                );
              },
              child: Container(
                color: Colors.transparent,
                padding: EdgeInsets.only(top: 20.0),
                child: IgnorePointer(
                  child: BaseTextFormField(
                    controller: seedTypeController,
                    enableInteractiveSelection: false,
                    readOnly: true,
                    suffixIcon: expandIcon,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
            )),
          if (widget.displayWalletPassword) ...[
            BaseTextFormField(
              key: ValueKey('password'),
              controller: passwordTextEditingController,
              hintText: S.of(context).password,
              obscureText: true,
            ),
            BaseTextFormField(
              key: ValueKey('repeat_wallet_password'),
              controller: repeatedPasswordTextEditingController,
              hintText: S.of(context).repeat_wallet_password,
              obscureText: true,
            )
          ],
          // No language picker for the deprecated Wownero seed type: it has
          // no verified word list to pick from (see encodeSeedLanguage).
          if (widget.displayLanguageSelector && _seedType != MoneroSeedType.wowneroSeed)
            GestureDetector(
              onTap: () async {
                await showPopUp<void>(
                  context: context,
                  builder: (_) => SeedLanguagePicker(
                    // The picker lists base names; passing the encoded
                    // 'POLYSEED_English' left nothing selected.
                    selected: _baseLanguage,
                    onItemSelected: _changeLanguage,
                    seedType: _seedType,
                  ),
                );
              },
              child: Container(
                color: Colors.transparent,
                padding: EdgeInsets.only(top: 20.0),
                child: IgnorePointer(
                  child: BaseTextFormField(
                    controller: languageController,
                    enableInteractiveSelection: false,
                    readOnly: true,
                    suffixIcon: expandIcon,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
            ),
          if ((!isPolyseed) && widget.displayBlockHeightSelector)
            BlockchainHeightWidget(
              focusNode: widget.blockHeightFocusNode,
              key: blockchainHeightKey,
              blockHeightTextFieldKey: ValueKey(
                'wallet_restore_from_seed_blockheight_textfield_key',
              ),
              onHeightOrDateEntered: widget.onHeightOrDateEntered,
              hasDatePicker: [
                WalletType.monero,
                WalletType.wownero,
                WalletType.zcash,
                WalletType.zano,
              ].contains(
                widget.type,
              ),
              walletType: widget.type,
            ),
        ],
      ),
    );
  }

  bool get isPolyseed =>
      _seedType == MoneroSeedType.polyseed &&
      [WalletType.monero, WalletType.wownero].contains(widget.type);

  bool get isBip39 => _seedType == MoneroSeedType.bip39 && WalletType.monero == widget.type;

  Widget get expandIcon => Container(
        padding: EdgeInsets.all(18),
        width: 24,
        height: 24,
        child: Image.asset(
          'assets/images/arrow_bottom_purple_icon.png',
          height: 8,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );

  void _changeLanguage(String baseLanguage) {
    final setLang = encodeSeedLanguage(_seedType, baseLanguage);
    setState(() {
      language = setLang;
      seedWidgetStateKey.currentState?.changeSeedLanguage(setLang);
      _setLanguageLabel(setLang);
    });
    widget.onLanguageChange?.call(setLang);
  }

  void _setLanguageLabel(String language) => languageController.text =
      "${language.replaceAll("POLYSEED_", "").replaceAll("WOWSEED_", "")} "
      "(${S.current.seed_language})";

  void _changeSeedType(MoneroSeedType item) {
    widget.seedSettingsViewModel.setMoneroSeedType(item);
    _applySeedType(item);
  }

  void _applySeedType(MoneroSeedType item) {
    if (item == _seedType) {
      _setSeedType(item);
      return;
    }
    // Keep the current base language across the type change where the new
    // type supports it (e.g. Spanish legacy <-> Polyseed); encodeSeedLanguage
    // clamps the rest to English, visible in the language label.
    final baseLanguage = _baseLanguage;
    _seedType = item;
    _setSeedType(item);
    _changeLanguage(baseLanguage);
  }

  void _setSeedType(MoneroSeedType item) {
    seedTypeController.text = item.toString();
  }

  List<MoneroSeedType> _getItems() => _validSeedTypes(widget.type);
}
