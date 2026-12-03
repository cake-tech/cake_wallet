import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/omnichain_wallet/omnichain_advanced_settings_sheet.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_bloc.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_event.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/creation/omnichain_wallet_creation_state.dart";
import "package:cake_wallet/new-ui/widgets/wallet_icon_editor.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/base_page.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_text_field_widget.dart";
import "package:cake_wallet/src/widgets/primary_button.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

abstract final class _Strings {
  static const subtitle = "Choose the name and icon for your wallet";
  static const singleNetworkSubtitle = "Choose the name for your wallet";
}

abstract final class _Assets {
  static const newWalletIllustrationForLight = "assets/new-ui/hero/wallet_type_light.svg";
  static const newWalletIllustrationForDark = "assets/new-ui/hero/wallet_type_dark.svg";
}

class WalletCreationDetailsPage extends BasePage {
  WalletCreationDetailsPage();

  @override
  String get title => S.current.wallet_name;

  @override
  Widget? middle(BuildContext context) => BlocBuilder<OmniChainWalletBloc, WalletCreationState>(
    buildWhen: (_, current) => current is WalletCreationCustomization,
    builder: (context, state) => Text(
      state is WalletCreationCustomization && state.isSingleNetwork
          ? S.of(context).new_wallet
          : title,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontSize: 18, fontWeight: .w600, color: titleColor(context)),
    ),
  );

  @override
  Widget body(BuildContext context) => const WalletCreationDetailsPageBody();
}

class WalletCreationDetailsPageBody extends StatefulWidget {
  const WalletCreationDetailsPageBody({super.key});

  @override
  State<WalletCreationDetailsPageBody> createState() => _WalletCreationDetailsPageBodyState();
}

class _WalletCreationDetailsPageBodyState extends State<WalletCreationDetailsPageBody> {
  final TextEditingController _walletNameController = TextEditingController();

  @override
  void initState() {
    super.initState();

    _walletNameController.addListener(() {
      context.read<OmniChainWalletBloc>().add(
        OmniChainWalletGroupNameChanged(_walletNameController.text),
      );
    });
  }

  @override
  void dispose() {
    _walletNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outlineBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    );
    return BlocConsumer<OmniChainWalletBloc, WalletCreationState>(
      listenWhen: (_, current) => current is WalletCreationCustomization,
      listener: (context, state) {
        final groupName = (state as WalletCreationCustomization).groupName;

        if (_walletNameController.text == groupName) {
          return;
        }

        _walletNameController.text = groupName;
        _walletNameController.selection = TextSelection.fromPosition(
          TextPosition(offset: groupName.length),
        );
      },
      buildWhen: (_, current) => current is WalletCreationCustomization,
      builder: (context, rawState) {
        if (rawState is! WalletCreationCustomization) return const SizedBox.shrink();
        final state = rawState;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 2),
              if (state.isSingleNetwork)
                CakeImageWidget(
                  imageUrl: Theme.of(context).brightness == .dark
                      ? _Assets.newWalletIllustrationForDark
                      : _Assets.newWalletIllustrationForLight,
                  height: 160,
                )
              else
                WalletIconEditor(
                  icon: state.walletIcon,
                  cryptoTypes: const [],
                  emojiOnly: true,
                  onChanged: (icon) =>
                      context.read<OmniChainWalletBloc>().add(OmniChainWalletIconChanged(icon)),
                ),
              const SizedBox(height: 28),
              Text(
                state.isSingleNetwork ? _Strings.singleNetworkSubtitle : _Strings.subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 32),
              ListItemTextFieldWidget(
                keyValue: "new_chain_customization_page_wallet_name_row_key",
                controller: _walletNameController,
                label: "Wallet Name",
                isFirstInSection: true,
                isLastInSection: true,
                height: 60,
                floatingLabelBehavior: .never,
                textFontSize: 18,
                border: outlineBorder,
                enabledBorder: outlineBorder,
                focusedBorder: outlineBorder,
                suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                suffixIcon: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      context.read<OmniChainWalletBloc>().add(OmniChainWalletGroupNameGenerated());
                    },
                    child: const SizedBox(
                      width: 36,
                      height: 36,
                      child: Center(
                        child: CakeImageWidget(
                          imageUrl: "assets/new-ui/random_icon.svg",
                          width: 18,
                          height: 18,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (state.groupNameError != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12.0),
                  child: Text(
                    state.groupNameError!,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ],

              const SizedBox(height: 12),
              _advancedSettingsLink(context, state),
              const Spacer(flex: 3),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: PrimaryButton(
                  key: const ValueKey("new_wallet_customization_continue_button_key"),
                  onPressed: () {
                    final bloc = context.read<OmniChainWalletBloc>();
                    bloc.add(OmniChainWalletCredentialsSubmitted());
                    Navigator.of(
                      context,
                    ).pushNamed(Routes.walletCreationSuccessPage, arguments: bloc);
                  },
                  text: S.of(context).continue_text,
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(24),
                  textColor: Theme.of(context).colorScheme.onPrimary,
                  isDisabled: !state.canContinue,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _advancedSettingsLink(BuildContext context, WalletCreationCustomization state) => Center(
    child: Material(
      color: Colors.transparent,
      borderRadius: .circular(999999),
      child: InkWell(
        borderRadius: .circular(999999),
        onTap: () {
          final bloc = context.read<OmniChainWalletBloc>();

          OmniChainAdvancedSettingsSheet.show(
            context,
            types: state.selectedTypes.toList(),
            useTestnet: state.useTestnet,
            toggleUseTestnet: (bool? value) => bloc.add(OmniChainWalletTestnetToggled(value)),
            zcashNetwork: state.zcashNetwork,
            setZcashNetwork: (int network) => bloc.add(OmniChainWalletZcashNetworkChanged(network)),
            isChildWallet: false,
            onPassphraseSaved: (String? passphrase) =>
                bloc.add(OmniChainWalletPassphraseChanged(passphrase)),
            seedType: state.isSingleNetwork ? state.seedType : null,
            onSeedTypeChanged: state.isSingleNetwork && state.seedType != null
                ? (seedType) => bloc.add(OmniChainWalletSeedTypeChanged(seedType))
                : null,
          );
        },
        child: Padding(
          padding: const .symmetric(horizontal: 12, vertical: 8),
          child: Text(
            S.of(context).advanced_settings,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      ),
    ),
  );
}
