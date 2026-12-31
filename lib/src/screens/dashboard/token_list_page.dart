import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_search_field.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/screens/dashboard/widgets/token_list_section.dart";
import "package:cake_wallet/view_model/dashboard/home_settings_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";

class TokenListPage extends StatefulWidget {
  const TokenListPage(this.viewModel, {required this.showPopular, super.key});

  final HomeSettingsViewModel viewModel;
  final bool showPopular;

  @override
  State<TokenListPage> createState() => _TokenListPageState();
}

class _TokenListPageState extends State<TokenListPage> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        color: Theme.of(context).colorScheme.surface,
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          bottom: false,
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _searchController,
            builder: (_, search, __) => Column(
              children: [
                ModalTopBar(
                  testId: "token_list_page_top_bar",
                  title: widget.showPopular
                      ? S.of(context).popular_assets
                      : S.of(context).other_assets,
                  leadingIcon: const Icon(Icons.arrow_back_ios_new),
                  leadingSemanticLabel: S.of(context).seed_alert_back,
                  onLeadingPressed: Navigator.of(context).pop,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Observer(
                      builder: (_) => TokenListSection(
                        viewModel: widget.viewModel,
                        tokens: (widget.showPopular
                                ? widget.viewModel.tokenSections.popular
                                : widget.viewModel.tokenSections.other)
                            .where((token) => widget.viewModel.matchesSearch(token, search.text))
                            .toList(),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 22),
                  child: CurrencyPickerSearchField(
                    controller: _searchController,
                    hintText: S.of(context).search,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
