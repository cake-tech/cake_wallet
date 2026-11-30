import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/pages/address_book/alias_addresses_page.dart";
import "package:cake_wallet/new-ui/pages/address_book/contact_flow.dart";
import "package:cake_wallet/new-ui/pages/address_book/supported_services_page.dart";
import "package:cake_wallet/new-ui/viewmodels/address_book/contacts/address_lookup/address_lookup_bloc.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_text_field_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

// TODO(serhii): localization.
const _descriptionText =
    "Input an address, domain, social handle. Cake will check if they have addresses linked on their profile.";
const _inputLabelText = "Enter an address, domain, or social handle";
const _supportedServicesText = "Supported services";
const _lookupFailedText = "Lookup failed. Please try again.";
const _nothingFoundText = "No addresses found for this input.";
const _addressDetectedText = "Address detected";
const _chooseNetworkText = "Choose a network";
const _aliasDetectedText = "Alias detected";
const _chooseAliasText = "Choose an alias";
const _showAddressesText = "Show addresses";

const _headerImagePath = "assets/images/contact_coins_img.png";
const _headerWidth = 210.0;
const _headerHeight = 117.0;
const _contentPadding = EdgeInsets.symmetric(horizontal: 28);
const _topSpacing = 18.0;
const _headerToDescriptionSpacing = 24.0;
const _descriptionToInputSpacing = 48.0;
const _inputHeight = 58.0;
const _inputCornerRadius = 24.0;
const _inputToContentSpacing = 12.0;
const _bottomPadding = EdgeInsets.fromLTRB(18, 12, 18, 12);
const _linkPadding = EdgeInsets.symmetric(horizontal: 8, vertical: 4);
const _linkRadius = 8.0;
const _chevronSize = 18.0;
const _infoIconSize = 24.0;
const _trailingSpacing = 8.0;

const _chevronOffsetY = 1.0;
const _infoTextPadding = EdgeInsets.symmetric(horizontal: 8);
const _currencyIconSize = 24.0;
const _currencyIconOverlap = 6.0;
const _maxCurrencyIcons = 3;

abstract final class AddressLookupKeys {
  static const input = ValueKey("address_lookup_input");
  static const supportedServices = ValueKey("address_lookup_supported_services");
  static const infoText = ValueKey("address_lookup_info_text");
  static const continueButton = ValueKey("address_lookup_continue_button");

  static String option(int index) => "address_lookup_option_$index";
}

class AddressLookupPage extends StatelessWidget {
  const AddressLookupPage({required this.onContinue, super.key});

  final void Function(LookupSelection selection) onContinue;

  @override
  Widget build(BuildContext context) => BlocProvider<AddressLookupBloc>(
    create: (_) => getIt.get<AddressLookupBloc>(),
    child: _AddressLookupView(onContinue: onContinue),
  );
}

class _AddressLookupView extends StatefulWidget {
  const _AddressLookupView({required this.onContinue});

  final void Function(LookupSelection selection) onContinue;

  @override
  State<_AddressLookupView> createState() => _AddressLookupViewState();
}

class _AddressLookupViewState extends State<_AddressLookupView> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String text) =>
      context.read<AddressLookupBloc>().add(LookupQueryChanged(text));

  void _onOptionSelected(int index) =>
      context.read<AddressLookupBloc>().add(LookupOptionSelected(index));

  void _close() => Navigator.of(context, rootNavigator: true).pop();

  bool get _canGoBack => Navigator.of(context).canPop();

  void _openHelp() {
    // TODO: help sheet.
  }

  void _openSupportedServices() {
    final sources = context.read<AddressLookupBloc>().supportedSources;
    Navigator.of(context).push(
      sheetPageRoute((_) => SupportedServicesPage(sources: sources)),
    );
  }

  void _openAliasAddresses(int index) {
    final state = context.read<AddressLookupBloc>().state;
    if (state is! LookupDone) return;

    final selection = state.result.selectionAt(index);
    if (selection is! AliasSelection) return;

    Navigator.of(context).push(
      sheetPageRoute((_) => AliasAddressesPage(alias: selection)),
    );
  }

  LookupDone? _currentDone(AddressLookupState state) {
    final input = _controller.text.trim();
    return switch (state) {
      LookupDone(:final result) when !result.isEmpty && result.query == input => state,
      _ => null,
    };
  }

  Widget _buildResultArea(AddressLookupState state, LookupDone? current) => switch (state) {
    LookupIdle() || LookupLoading() => _SupportedServicesLink(onTap: _openSupportedServices),
    LookupFailed() => const _InfoText(_lookupFailedText),
    LookupDone(:final result) when result.isEmpty => const _InfoText(_nothingFoundText),
    LookupDone() when current != null => _LookupSections(
      done: current,
      onSelected: _onOptionSelected,
      onInfo: _openAliasAddresses,
    ),
    LookupDone() => _SupportedServicesLink(onTap: _openSupportedServices),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return BlocBuilder<AddressLookupBloc, AddressLookupState>(
      builder: (context, state) {
        final current = _currentDone(state);
        final selection = current?.selection;

        return Column(
          children: [
            ModalTopBar(
              title: "",
              leadingIcon: Icon(_canGoBack ? Icons.arrow_back : Icons.close),
              leadingSemanticLabel: _canGoBack ? "Back" : S.of(context).close,
              onLeadingPressed: _canGoBack ? () => Navigator.of(context).pop() : _close,
              trailingIcon: const Icon(Icons.question_mark),
              trailingSemanticLabel: S.of(context).help,
              onTrailingPressed: _openHelp,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: _contentPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: _topSpacing),
                    Center(
                      child: Image.asset(
                        _headerImagePath,
                        width: _headerWidth,
                        height: _headerHeight,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: _headerToDescriptionSpacing),
                    Text(
                      _descriptionText,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: _descriptionToInputSpacing),
                    ListItemTextFieldWidget(
                      key: AddressLookupKeys.input,
                      keyValue: AddressLookupKeys.input.value,
                      testId: AddressLookupKeys.input.value,
                      label: _inputLabelText,
                      controller: _controller,
                      onChanged: _onQueryChanged,
                      onFieldSubmitted: (_) => FocusScope.of(context).unfocus(),
                      isFirstInSection: true,
                      isLastInSection: true,
                      height: _inputHeight,
                      cornerRadius: _inputCornerRadius,
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      labelStyle: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textStyle: theme.textTheme.titleMedium,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      autocorrect: false,
                      enableSuggestions: false,
                      unfocusOnTapOutside: true,
                      suffix: state is LookupLoading
                          ? const CupertinoActivityIndicator()
                          : null,
                    ),
                    const SizedBox(height: _inputToContentSpacing),
                    _buildResultArea(state, current),
                  ],
                ),
              ),
            ),
            if (selection != null)
              Padding(
                padding: _bottomPadding,
                child: NewPrimaryButton(
                  key: AddressLookupKeys.continueButton,
                  onPressed: () => widget.onContinue(selection),
                  text: S.of(context).continue_text,
                  color: theme.colorScheme.primary,
                  textColor: theme.colorScheme.onPrimary,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LookupSections extends StatelessWidget {
  const _LookupSections({required this.done, required this.onSelected, required this.onInfo});

  final LookupDone done;
  final ValueChanged<int> onSelected;
  final ValueChanged<int> onInfo;

  @override
  Widget build(BuildContext context) {
    final result = done.result;
    final isChoice = result.optionCount > 1;
    final networkOptions = result.networkOptions;
    final aliasOptions = result.aliasOptions;

    ListItemRegularRow row(LookupOption option, int index, {Widget? trailing}) {
      final key = AddressLookupKeys.option(index);
      return ListItemRegularRow(
        keyValue: key,
        testId: key,
        label: option.label,
        secondaryLabel: option.secondaryLabel,
        iconPath: option.iconPath,
        showArrow: false,
        leadingAccessory: isChoice ? done.selectedIndex == index : null,
        onTap: isChoice ? () => onSelected(index) : null,
        trailingWidget: trailing,
      );
    }

    return NewListSections(
      showHeader: true,
      sections: {
        if (networkOptions.isNotEmpty)
          networkOptions.length > 1 ? _chooseNetworkText : _addressDetectedText: [
            for (var i = 0; i < networkOptions.length; i++) row(networkOptions[i], i),
          ],
        if (aliasOptions.isNotEmpty)
          aliasOptions.length > 1 ? _chooseAliasText : _aliasDetectedText: [
            for (var i = 0; i < aliasOptions.length; i++)
              row(
                aliasOptions[i],
                networkOptions.length + i,
                trailing: _AliasTrailing(
                  currencies: aliasOptions[i].currencies,
                  onInfo: () => onInfo(networkOptions.length + i),
                ),
              ),
          ],
      },
    );
  }
}

class _AliasTrailing extends StatelessWidget {
  const _AliasTrailing({required this.currencies, required this.onInfo});

  final List<CryptoCurrency> currencies;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (currencies.isNotEmpty) _CurrencyIcons(currencies: currencies),
      const SizedBox(width: _trailingSpacing),
      IconButton(
        onPressed: onInfo,
        tooltip: _showAddressesText,
        icon: Icon(
          Icons.info_outline,
          size: _infoIconSize,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        padding: EdgeInsets.zero,
        // Same size as the icon, so the row keeps its normal height.
        constraints: const BoxConstraints.tightFor(
          width: _infoIconSize,
          height: _infoIconSize,
        ),
        // Without this, Material pads the button to a 48×48 tap target.
        style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
      ),
    ],
  );
}

class _CurrencyIcons extends StatelessWidget {
  const _CurrencyIcons({required this.currencies});

  final List<CryptoCurrency> currencies;

  @override
  Widget build(BuildContext context) {
    final shown = currencies.where((c) => c.iconPath != null).take(_maxCurrencyIcons).toList();
    final extra = currencies.length - shown.length;
    const step = _currencyIconSize - _currencyIconOverlap;

    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (shown.isNotEmpty)
            SizedBox(
              width: _currencyIconSize + (shown.length - 1) * step,
              height: _currencyIconSize,
              child: Stack(
                children: [
                  for (var i = 0; i < shown.length; i++)
                    Positioned(
                      left: i * step,
                      child: CakeImageWidget(
                        imageUrl: shown[i].iconPath,
                        width: _currencyIconSize,
                        height: _currencyIconSize,
                      ),
                    ),
                ],
              ),
            ),
          if (extra > 0) ...[
            const SizedBox(width: 4),
            Text(
              "+$extra",
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SupportedServicesLink extends StatelessWidget {
  const _SupportedServicesLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      child: InkWell(
        key: AddressLookupKeys.supportedServices,
        onTap: onTap,
        borderRadius: BorderRadius.circular(_linkRadius),
        child: Padding(
          padding: _linkPadding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _supportedServicesText,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color, height: 1),
                textHeightBehavior: const TextHeightBehavior(
                  applyHeightToFirstAscent: false,
                  applyHeightToLastDescent: false,
                ),
              ),
              Transform.translate(
                offset: const Offset(0, _chevronOffsetY),
                child: Icon(Icons.chevron_right, size: _chevronSize, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoText extends StatelessWidget {
  const _InfoText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      key: AddressLookupKeys.infoText,
      padding: _infoTextPadding,
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
