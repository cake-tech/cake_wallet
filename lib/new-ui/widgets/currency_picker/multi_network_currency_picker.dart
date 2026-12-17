import "package:cake_wallet/core/wallet_network.dart";
import "package:cake_wallet/evm/evm.dart";
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/coins_page/token_image_widget.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/chain_chip_strip.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart';
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_footer.dart";
import 'package:cake_wallet/new-ui/widgets/currency_picker/picker_recents_loader.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_list_container.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_row.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_search_field.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/picker_section_header.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/pill_grid.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/select_network_page.dart';
import "package:cake_wallet/new-ui/widgets/currency_picker/stablecoins_page.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import 'package:cake_wallet/wallet_types.g.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/currency_groups.dart';
import "package:cw_core/evm_network.dart";
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_type.dart';
import "package:flutter/cupertino.dart";
import 'package:flutter/material.dart';

class MultiNetworkCurrencyPicker extends StatefulWidget {
  const MultiNetworkCurrencyPicker({super.key, required this.args});

  final CurrencyPickerArgs args;

  @override
  State<MultiNetworkCurrencyPicker> createState() => _MultiNetworkCurrencyPickerState();
}

class _MultiNetworkCurrencyPickerState extends State<MultiNetworkCurrencyPicker> {
  bool _recentsLoaded = false;
  WalletNetwork? _selectedNetwork;
  List<CryptoCurrency> _recents = const [];
  final TextEditingController _searchController = TextEditingController();

  bool get _isSearching => _searchController.text.trim().isNotEmpty;

  late final List<WalletNetwork> _networks = _computeNetworks();

  List<WalletNetwork> _computeNetworks() {
    final counts = <WalletNetwork, int>{};
    for (final currency in widget.args.items) {
      final network = WalletNetwork.tryFromCurrency(currency);
      if (network == null) continue;
      counts[network] = (counts[network] ?? 0) + 1;
    }
    final networks = counts.entries.where((e) => e.value >= 2).map((e) => e.key);
    bool isHidden(WalletNetwork network) => widget.args.hiddenNetworks.contains(network.type);

    return [
      ...networks.where((network) => !isHidden(network)),
      ...networks.where(isHidden),
    ];
  }

  // Added networks have no wallet type of their own, their natives come from the registry
  Set<CryptoCurrency> get _natives => {
        for (final walletType in availableWalletTypes)
          if (walletType != WalletType.evm) walletTypeToCryptoCurrency(walletType),
        for (final chain in evm?.getAddedChains() ?? const <ChainInfo>[]) chain.currency,
      };

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
    _loadRecents();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadRecents() async {
    try {
      final recents = await PickerRecentsLoader.load(
        source: widget.args.recentsSource,
        visibleItems: widget.args.items,
      );
      if (!mounted) return;
      setState(() {
        _recents = recents;
        _recentsLoaded = true;
      });
    } catch (e, s) {
      printV('load picker recents failed: $e\n$s');
      if (!mounted) return;
      setState(() => _recentsLoaded = true);
    }
  }

  bool _matchesNetwork(CryptoCurrency c) {
    if (_selectedNetwork == null) return true;
    return _selectedNetwork!.isCurrencyNetwork(c);
  }

  List<CryptoCurrency> get _visibleItems {
    final query = _searchController.text.trim();
    return widget.args.items
        .where((c) => currencyMatchesQuery(c, query) && _matchesNetwork(c))
        .toList(growable: false);
  }

  void _selectCurrency(CryptoCurrency currency) {
    widget.args.onSelected(currency);
    Navigator.of(context, rootNavigator: true).pop();
  }

  void _onStablecoinTapped(CryptoCurrency tapped) {
    var variants = widget.args.items
        .where((c) => isTrustedStablecoin(c) && c.title.toUpperCase() == tapped.title.toUpperCase())
        .toList();

    if (_selectedNetwork != null) {
      final filtered =
          variants.where((c) => _selectedNetwork!.isCurrencyNetwork(c)).toList(growable: false);
      if (filtered.isNotEmpty) variants = filtered;
    }

    if (variants.length <= 1) {
      _selectCurrency(variants.isNotEmpty ? variants.first : tapped);
      return;
    }

    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => SelectNetworkPage(
          assetTitle: tapped.title,
          assetName: stablecoinNameForCurrency(tapped),
          assetIconPath: tapped.iconPath,
          variants: variants,
          currentNetwork: widget.args.currentNetwork,
          onSelected: _selectCurrency,
        ),
      ),
    );
  }

  void _onSeeAllStablecoins(List<CryptoCurrency> stablecoins) {
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => StablecoinsPage(
          stablecoins: stablecoins,
          selected: widget.args.selected,
          symbolResolver: widget.args.symbolResolver,
          onStablecoinTap: _onStablecoinTapped,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final footerHeight = CurrencyPickerFooter.heightFor(hasAction: false);
    return Column(
      mainAxisSize: MainAxisSize.max,
      children: [
        if (_networks.length > 1)
          ChainChipStrip(
            networks: _networks,
            selected: _selectedNetwork,
            onSelected: (network) => setState(() => _selectedNetwork = network),
          ),
        Expanded(
          child: Stack(
            children: [
              _MultiNetworkPickerBody(
                items: _visibleItems,
                isSearching: _isSearching,
                recents: _recents,
                recentsLoaded: _recentsLoaded,
                natives: _natives,
                selected: widget.args.selected,
                symbolResolver: widget.args.symbolResolver,
                showStablesHeader: widget.args.showStablesHeader,
                onSelect: _selectCurrency,
                onStablecoinTap: _onStablecoinTapped,
                onSeeAllStablecoins: _onSeeAllStablecoins,
                footerHeight: footerHeight,
              ),
              CurrencyPickerFooter(searchController: _searchController),
            ],
          ),
        ),
      ],
    );
  }
}

class _MultiNetworkPickerBody extends StatefulWidget {
  const _MultiNetworkPickerBody({
    required this.items,
    required this.isSearching,
    required this.recents,
    required this.recentsLoaded,
    required this.natives,
    required this.selected,
    required this.symbolResolver,
    required this.onSelect,
    required this.onStablecoinTap,
    required this.onSeeAllStablecoins,
    required this.showStablesHeader,
    required this.footerHeight,
  });

  final bool isSearching;
  final bool recentsLoaded;
  final bool showStablesHeader;
  final double footerHeight;
  final CryptoCurrency? selected;
  final List<CryptoCurrency> items;
  final List<CryptoCurrency> recents;
  final Set<CryptoCurrency> natives;
  final void Function(CryptoCurrency) onSelect;
  final String Function(CryptoCurrency) symbolResolver;
  final void Function(CryptoCurrency) onStablecoinTap;
  final void Function(List<CryptoCurrency>) onSeeAllStablecoins;

  @override
  State<_MultiNetworkPickerBody> createState() => _MultiNetworkPickerBodyState();
}

class _MultiNetworkPickerBodyState extends State<_MultiNetworkPickerBody> {
  static const int _previewCount = 3;
  static const int _stablecoinGridSize = 4;

  final ScrollController _scrollController = ScrollController();
  bool _moreCryptosSectionExpanded = false;
  bool _xstocksSectionExpanded = false;

  @override
  void initState() {
    super.initState();
    final selected = widget.selected;
    if (selected == null) return;

    final moreCryptos = _computeMoreCryptosSection(widget.items);
    final xstocks = _computeXstocksSection(widget.items);

    if (moreCryptos.indexOf(selected) >= _previewCount) {
      _moreCryptosSectionExpanded = true;
    }

    if (xstocks.indexOf(selected) >= _previewCount) {
      _xstocksSectionExpanded = true;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<CryptoCurrency> _computeMoreCryptosSection(List<CryptoCurrency> from) {
    final list = from
        .where((c) =>
            !widget.natives.contains(c) &&
            cryptoCurrencyOrTokenToWalletType(c) == null &&
            c.tag == null &&
            !c.groups.contains(CurrencyGroups.stablecoin) &&
            !c.groups.contains(CurrencyGroups.tokenizedStock))
        .toList();

    list.sort((a, b) => (a.fullName ?? a.title).toLowerCase().compareTo(
          (b.fullName ?? b.title).toLowerCase(),
        ));

    return list;
  }

  List<CryptoCurrency> _computeXstocksSection(List<CryptoCurrency> from) {
    return from
        .where((c) => c.groups.contains(CurrencyGroups.tokenizedStock))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final isSearching = widget.isSearching;
    final recents = widget.recents;
    final recentsLoaded = widget.recentsLoaded;
    final natives = widget.natives;
    final selected = widget.selected;
    final symbolResolver = widget.symbolResolver;
    final onSelect = widget.onSelect;
    final onStablecoinTap = widget.onStablecoinTap;

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 24, 24, widget.footerHeight),
          child: Text(
            S.of(context).picker_no_matches,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
      );
    }

    if (isSearching) {
      return NotificationListener<ScrollNotification>(
        onNotification: (_) => true,
        child: ListView(
          controller: _scrollController,
          primary: false,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 8, 16, widget.footerHeight),
          children: [
            CurrencyPickerListContainer(
              rows: [
                for (final item in items)
                  CurrencyPickerRow(
                    currency: item,
                    isSelected: selected != null && selected == item,
                    chainPillLabel: _chainPillLabelFor(item),
                    chainBadgePath: _chainBadgePathFor(item),
                    trailing: SymbolTrailing(
                      currency: item,
                      symbolResolver: symbolResolver,
                    ),
                    onTap: () => onSelect(item),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final visibleRecents = recents.where(items.contains).toList(growable: false);

    final isSingleNetwork = items.map(cryptoCurrencyOrTokenToWalletType).toSet().length == 1;
    final seenStablecoinTitles = <String>{};
    final stablecoins = items
        .where((c) =>
            isTrustedStablecoin(c) &&
            (isSingleNetwork || hasBuiltInStablecoinSymbol(c)) &&
            seenStablecoinTitles.add(c.title.toUpperCase()))
        .toList(growable: false);
    final stablecoinGroups = groupStablecoins(stablecoins);
    final orderedStablecoins = [
      ...stablecoinGroups.popular,
      ...stablecoinGroups.euro,
      ...stablecoinGroups.other,
    ];
    final hasMoreStablecoins = stablecoins.length > _stablecoinGridSize;
    final stablecoinPills = hasMoreStablecoins
        ? orderedStablecoins.take(_stablecoinGridSize - 1).toList(growable: false)
        : orderedStablecoins;

    final cryptocurrencies = items.where(natives.contains).toList(growable: false);
    final moreCryptos = _computeMoreCryptosSection(items);
    final xstocks = _computeXstocksSection(items);
    final allAssets = [...items]..sort((a, b) => (a.fullName ?? a.title).toLowerCase().compareTo(
          (b.fullName ?? b.title).toLowerCase(),
        ));

    final section = _selectedSection(
      recents: visibleRecents,
      stablecoins: stablecoinPills,
      cryptocurrencies: cryptocurrencies,
      moreCryptos: moreCryptos,
      xstocks: xstocks,
    );

    final moreCryptosVisible = _moreCryptosSectionExpanded
        ? moreCryptos
        : moreCryptos.take(_previewCount).toList(growable: false);
    final xstocksVisible =
        _xstocksSectionExpanded ? xstocks : xstocks.take(_previewCount).toList(growable: false);

    return NotificationListener<ScrollNotification>(
      onNotification: (_) => true,
      child: ListView(
        controller: _scrollController,
        primary: false,
        physics: const ClampingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(16, 8, 16, widget.footerHeight),
        children: [
          if (recentsLoaded && visibleRecents.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_recents,
              child: _RecentsRow(
                items: visibleRecents,
                selected: section == _SelSection.recents ? selected : null,
                symbolResolver: symbolResolver,
                onTap: onSelect,
              ),
            ),
          if (stablecoins.isNotEmpty && widget.showStablesHeader)
            _PickerSection(
              title: S.of(context).picker_section_stablecoins,
              child: PillGrid(
                items: stablecoinPills,
                selected: section == _SelSection.stablecoins ? selected : null,
                onTap: onStablecoinTap,
                onSeeAll: hasMoreStablecoins ? () => widget.onSeeAllStablecoins(stablecoins) : null,
                symbolResolver: symbolResolver,
              ),
            ),
          if (cryptocurrencies.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_cryptocurrencies,
              child: CurrencyPickerListContainer(
                rows: [
                  for (final item in cryptocurrencies)
                    CurrencyPickerRow(
                      currency: item,
                      isSelected: section == _SelSection.cryptocurrencies && selected == item,
                      chainPillLabel: _chainPillLabelFor(item),
                      chainBadgePath: _chainBadgePathFor(item),
                      trailing: SymbolTrailing(
                        currency: item,
                        symbolResolver: symbolResolver,
                      ),
                      onTap: () => onSelect(item),
                    ),
                ],
              ),
            ),
          if (moreCryptos.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_more_cryptocurrencies,
              child: CurrencyPickerListContainer(
                rows: [
                  for (final item in moreCryptosVisible)
                    CurrencyPickerRow(
                      currency: item,
                      isSelected: section == _SelSection.moreCryptocurrencies && selected == item,
                      trailing: SymbolTrailing(
                        currency: item,
                        symbolResolver: symbolResolver,
                      ),
                      onTap: () => onSelect(item),
                    ),
                  if (moreCryptos.length > _previewCount)
                    _SeeAllRow(
                      expanded: _moreCryptosSectionExpanded,
                      onTap: () => setState(
                          () => _moreCryptosSectionExpanded = !_moreCryptosSectionExpanded),
                    ),
                ],
              ),
            ),
          if (xstocks.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_tokenized_stocks,
              child: CurrencyPickerListContainer(
                rows: [
                  for (final item in xstocksVisible)
                    CurrencyPickerRow(
                      currency: item,
                      isSelected: section == _SelSection.xstocks && selected == item,
                      trailing: SymbolTrailing(
                        currency: item,
                        symbolResolver: symbolResolver,
                      ),
                      onTap: () => onSelect(item),
                      chainPillLabel: _chainPillLabelFor(item),
                      chainBadgePath: _chainBadgePathFor(item),
                    ),
                  if (xstocks.length > _previewCount)
                    _SeeAllRow(
                      expanded: _xstocksSectionExpanded,
                      onTap: () =>
                          setState(() => _xstocksSectionExpanded = !_xstocksSectionExpanded),
                    ),
                ],
              ),
            ),
          if (allAssets.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_all_assets,
              child: CurrencyPickerListContainer(
                rows: [
                  for (final item in allAssets)
                    CurrencyPickerRow(
                      currency: item,
                      isSelected: section == _SelSection.allAssets && selected == item,
                      chainPillLabel: _chainPillLabelFor(item),
                      chainBadgePath: _chainBadgePathFor(item),
                      trailing: SymbolTrailing(
                        currency: item,
                        symbolResolver: symbolResolver,
                      ),
                      onTap: () => onSelect(item),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String? _chainPillLabelFor(CryptoCurrency c) {
    if (c == CryptoCurrency.btcln) return _shortChainLabel(c);
    if (_isL2NativeEth(c)) return _shortChainLabel(c);
    if (widget.natives.contains(c)) return null;
    if (c.tag == null && cryptoCurrencyOrTokenToWalletType(c) == null) return null;
    return _shortChainLabel(c);
  }

  String _shortChainLabel(CryptoCurrency c) {
    if (cryptoCurrencyOrTokenToWalletType(c) == WalletType.bsc) return 'BSC';
    if (cryptoCurrencyOrTokenToWalletType(c) == WalletType.robinhood) return "ROB";
    return chainNameForCurrency(c);
  }

  String? _chainBadgePathFor(CryptoCurrency c) {
    if (_isL2NativeEth(c) || AddedNetworkCurrency.of(c)?.usesNetworkIcon == false) {
      return c.chainIconPath;
    }

    if (widget.natives.contains(c)) return null;
    final network = WalletNetwork.tryFromCurrency(c);
    if (network == null) return null;
    return c.chainIconPath ?? network.nativeCurrency.chainIconPath;
  }

  bool _isL2NativeEth(CryptoCurrency c) =>
      c == CryptoCurrency.arbEth || c == CryptoCurrency.baseEth || c == CryptoCurrency.robEth;

  _SelSection? _selectedSection({
    required List<CryptoCurrency> recents,
    required List<CryptoCurrency> stablecoins,
    required List<CryptoCurrency> cryptocurrencies,
    required List<CryptoCurrency> moreCryptos,
    required List<CryptoCurrency> xstocks,
  }) {
    final s = widget.selected;
    if (s == null) return null;
    if (recents.contains(s)) return _SelSection.recents;
    if (stablecoins.any((c) => c.title.toUpperCase() == s.title.toUpperCase())) {
      return _SelSection.stablecoins;
    }
    if (cryptocurrencies.contains(s)) return _SelSection.cryptocurrencies;
    if (moreCryptos.contains(s)) return _SelSection.moreCryptocurrencies;
    if (xstocks.contains(s)) return _SelSection.xstocks;
    return _SelSection.allAssets;
  }
}

class _PickerSection extends StatelessWidget {
  const _PickerSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PickerSectionHeader(title: title),
        child,
        const SizedBox(height: 20),
      ],
    );
  }
}

class _SeeAllRow extends StatelessWidget {
  const _SeeAllRow({
    required this.expanded,
    required this.onTap,
  });

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = expanded ? S.of(context).picker_show_less : S.of(context).picker_see_all;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: colors.primary,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentsRow extends StatelessWidget {
  const _RecentsRow({
    required this.items,
    required this.selected,
    required this.symbolResolver,
    required this.onTap,
  });

  final List<CryptoCurrency> items;
  final CryptoCurrency? selected;
  final String Function(CryptoCurrency) symbolResolver;
  final void Function(CryptoCurrency) onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 4),
        itemBuilder: (_, i) {
          final item = items[i];
          return _RecentPill(
            currency: item,
            label: symbolResolver(item),
            isSelected: selected != null && selected == item,
            onTap: () => onTap(item),
          );
        },
      ),
    );
}

class _RecentPill extends StatelessWidget {
  const _RecentPill({
    required this.currency,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final CryptoCurrency currency;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final currency = this.currency;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(80),
      child: Container(
        height: 36,
        padding: const EdgeInsets.only(left: 6, right: 10),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(80),
          border: isSelected ? Border.all(color: colors.primary, width: 1.5) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (AddedNetworkCurrency.tryWithNetworkIcon(currency) case final native?)
              CakeImageWidget(
                imageUrl: native.iconPath,
                width: 24,
                height: 24,
                isRoundedSquare: true,
                isOutlined: true,
                fallbackName: native.networkName,
              )
            else
              TokenImageWidget(
                imageUrl: currency.iconPath ?? "",
                size: 24,
              ),
            const SizedBox(width: 8),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.06,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SelSection {
  recents,
  stablecoins,
  cryptocurrencies,
  moreCryptocurrencies,
  xstocks,
  allAssets,
}
