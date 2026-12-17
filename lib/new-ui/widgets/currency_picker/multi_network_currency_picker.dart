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
import 'package:cake_wallet/wallet_types.g.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/currency_groups.dart';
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
  WalletType? _selectedNetwork;
  List<CryptoCurrency> _recents = const [];
  final TextEditingController _searchController = TextEditingController();

  bool get _isSearching => _searchController.text.trim().isNotEmpty;

  late final List<WalletType> _networks = _computeNetworks();

  List<WalletType> _computeNetworks() {
    final counts = <WalletType, int>{};
    for (final currency in widget.args.items) {
      final walletType = cryptoCurrencyOrTokenToWalletType(currency);
      if (walletType == null) continue;
      counts[walletType] = (counts[walletType] ?? 0) + 1;
    }
    return counts.entries.where((e) => e.value >= 2).map((e) => e.key).toList(growable: false);
  }

  late final Map<String, String> _groupNames = _computeGroupNames();

  Map<String, String> _computeGroupNames() {
    final names = <String, String>{};
    for (final currency in widget.args.items) {
      final group = widget.args.assetGroup?.call(currency);
      if (group != null) {
        names.putIfAbsent(group, () => groupedAssetName(currency));
      }
    }
    return names;
  }

  Set<CryptoCurrency> get _natives =>
      {for (final walletType in availableWalletTypes) walletTypeToCryptoCurrency(walletType)};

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
    return cryptoCurrencyOrTokenToWalletType(c) == _selectedNetwork;
  }

  bool _matchesSearch(CryptoCurrency c) {
    final query = _searchController.text.trim();
    final groupName = _groupNames[widget.args.assetGroup?.call(c)];
    return currencyMatchesQuery(c, query) ||
        (groupName?.toLowerCase().contains(query.toLowerCase()) ?? false);
  }

  void _selectCurrency(CryptoCurrency currency) {
    widget.args.onSelected(currency);
    Navigator.of(context, rootNavigator: true).pop();
  }

  void _onAssetTapped(CryptoCurrency tapped, List<CryptoCurrency>? variants) {
    if (variants == null || variants.length < 2) {
      _selectCurrency(tapped);
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => SelectNetworkPage(
          assetTitle: tapped.title,
          assetName: groupedAssetName(tapped),
          assetIconPath: tapped.iconPath,
          variants: variants,
          currentNetwork: widget.args.currentNetwork,
          onSelected: _selectCurrency,
        ),
      ),
    );
  }

  void _onSeeAllStablecoins(
    List<CryptoCurrency> stablecoins,
    CryptoCurrency? selected,
    ValueChanged<CryptoCurrency> onTap,
  ) {
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => StablecoinsPage(
          stablecoins: stablecoins,
          selected: selected,
          symbolResolver: widget.args.symbolResolver,
          onStablecoinTap: onTap,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assets = _GroupedPickerAssets(
      widget.args,
      (c) => _matchesNetwork(c) && _matchesSearch(c),
    );

    void onAssetTap(CryptoCurrency item) => _onAssetTapped(item, assets.variantsFor(item));

    final footerHeight = CurrencyPickerFooter.heightFor(hasAction: false);
    return Column(
      mainAxisSize: MainAxisSize.max,
      children: [
        if (_networks.length > 1)
          ChainChipStrip(
            walletTypes: _networks,
            selected: _selectedNetwork,
            onSelected: (network) => setState(() => _selectedNetwork = network),
          ),
        Expanded(
          child: Stack(
            children: [
              _MultiNetworkPickerBody(
                assets: assets,
                isSearching: _isSearching,
                recents: _recents
                    .where(_matchesNetwork)
                    .map(assets.rowFor)
                    .toSet()
                    .toList(),
                recentsLoaded: _recentsLoaded,
                natives: _natives,
                symbolResolver: widget.args.symbolResolver,
                showStablesHeader: widget.args.showStablesHeader,
                onSelect: assets.collapseGroups ? onAssetTap : _selectCurrency,
                onStablecoinTap: onAssetTap,
                onSeeAllStablecoins: (coins) =>
                    _onSeeAllStablecoins(coins, assets.firstInSelectedGroup, onAssetTap),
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

class _GroupedPickerAssets {
  _GroupedPickerAssets(CurrencyPickerArgs args, bool Function(CryptoCurrency) isVisible)
    : _groupKeyResolver = args.assetGroup ?? _stablecoinKey,
      collapseGroups = args.assetGroup != null {
    for (final currency in args.items.where(isVisible)) {
      final groupKey = _groupKeyResolver(currency);
      if (groupKey != null) {
        final variants = _groups.putIfAbsent(groupKey, () => []);
        variants.add(currency);
        if (collapseGroups && variants.length > 1) {
          continue;
        }
      }
      items.add(currency);
    }

    final selectedCurrency = args.selected;
    final visibleSelection = selectedCurrency != null && isVisible(selectedCurrency)
        ? selectedCurrency
        : null;
    firstInSelectedGroup = visibleSelection == null ? null : variantsFor(visibleSelection)?.first;
    selectedRow = collapseGroups ? firstInSelectedGroup ?? visibleSelection : visibleSelection;
  }

  final String? Function(CryptoCurrency) _groupKeyResolver;
  final bool collapseGroups;
  final _groups = <String, List<CryptoCurrency>>{};
  final items = <CryptoCurrency>[];
  late final CryptoCurrency? selectedRow;
  late final CryptoCurrency? firstInSelectedGroup;

  static String? _stablecoinKey(CryptoCurrency c) =>
      isTrustedStablecoin(c) ? c.title.toUpperCase() : null;

  List<CryptoCurrency>? variantsFor(CryptoCurrency c) => _groups[_groupKeyResolver(c)];

  List<CryptoCurrency>? _collapsedVariantsFor(CryptoCurrency c) =>
      collapseGroups ? variantsFor(c) : null;

  int networkCount(CryptoCurrency c) => _collapsedVariantsFor(c)?.length ?? 1;

  CryptoCurrency rowFor(CryptoCurrency c) => _collapsedVariantsFor(c)?.first ?? c;

  List<CryptoCurrency> get stablecoins {
    final isSingleNetwork = items.map(cryptoCurrencyOrTokenToWalletType).toSet().length == 1;
    return _groups.values
        .map((variants) => variants.first)
        .where((c) => isTrustedStablecoin(c) && (isSingleNetwork || hasBuiltInStablecoinSymbol(c)))
        .toList(growable: false);
  }
}

class _MultiNetworkPickerBody extends StatefulWidget {
  const _MultiNetworkPickerBody({
    required this.assets,
    required this.isSearching,
    required this.recents,
    required this.recentsLoaded,
    required this.natives,
    required this.symbolResolver,
    required this.onSelect,
    required this.onStablecoinTap,
    required this.onSeeAllStablecoins,
    required this.showStablesHeader,
    required this.footerHeight,
  });

  final _GroupedPickerAssets assets;
  final bool isSearching;
  final bool recentsLoaded;
  final bool showStablesHeader;
  final double footerHeight;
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
    final selected = widget.assets.selectedRow;
    if (selected == null) return;

    final moreCryptos = _computeMoreCryptosSection(widget.assets.items);
    final xstocks = _computeXstocksSection(widget.assets.items);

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
    final items = widget.assets.items;
    final recents = widget.recents;
    final recentsLoaded = widget.recentsLoaded;
    final natives = widget.natives;
    final selected = widget.assets.selectedRow;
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

    if (widget.isSearching) {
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
                  _AssetRow(
                    currency: item,
                    isSelected: selected == item,
                    networkCount: widget.assets.networkCount(item),
                    isNative: natives.contains(item),
                    symbolResolver: symbolResolver,
                    onTap: onSelect,
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final stablecoins =
        widget.showStablesHeader ? widget.assets.stablecoins : const <CryptoCurrency>[];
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

    String sortName(CryptoCurrency currency) => widget.assets.networkCount(currency) > 1
        ? groupedAssetName(currency)
        : currency.fullName ?? currency.title;

    final cryptocurrencies = items.where(natives.contains).toList(growable: false);
    final moreCryptos = _computeMoreCryptosSection(items);
    final xstocks = _computeXstocksSection(items);
    final allAssets = [...items]
      ..sort((a, b) => sortName(a).toLowerCase().compareTo(sortName(b).toLowerCase()));

    final section = _selectedSection(
      recents: recents,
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
          if (recentsLoaded && recents.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_recents,
              child: _RecentsRow(
                items: recents,
                selected: section == _SelSection.recents ? selected : null,
                symbolResolver: symbolResolver,
                onTap: onSelect,
              ),
            ),
          if (stablecoins.isNotEmpty)
            _PickerSection(
              title: S.of(context).picker_section_stablecoins,
              child: PillGrid(
                items: stablecoinPills,
                selected: section == _SelSection.stablecoins
                    ? widget.assets.firstInSelectedGroup
                    : null,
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
                    _AssetRow(
                      currency: item,
                      isSelected: section == _SelSection.cryptocurrencies && selected == item,
                      networkCount: widget.assets.networkCount(item),
                      isNative: true,
                      showNetworkCount: false,
                      symbolResolver: symbolResolver,
                      onTap: onSelect,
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
                    _AssetRow(
                      currency: item,
                      isSelected: section == _SelSection.xstocks && selected == item,
                      networkCount: widget.assets.networkCount(item),
                      isNative: natives.contains(item),
                      symbolResolver: symbolResolver,
                      onTap: onSelect,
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
                    _AssetRow(
                      currency: item,
                      isSelected: section == _SelSection.allAssets && selected == item,
                      networkCount: widget.assets.networkCount(item),
                      isNative: natives.contains(item),
                      symbolResolver: symbolResolver,
                      onTap: onSelect,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  _SelSection? _selectedSection({
    required List<CryptoCurrency> recents,
    required List<CryptoCurrency> stablecoins,
    required List<CryptoCurrency> cryptocurrencies,
    required List<CryptoCurrency> moreCryptos,
    required List<CryptoCurrency> xstocks,
  }) {
    final s = widget.assets.selectedRow;
    if (s == null) return null;
    if (recents.contains(s)) return _SelSection.recents;
    if (stablecoins.contains(widget.assets.firstInSelectedGroup)) {
      return _SelSection.stablecoins;
    }
    if (cryptocurrencies.contains(s)) return _SelSection.cryptocurrencies;
    if (moreCryptos.contains(s)) return _SelSection.moreCryptocurrencies;
    if (xstocks.contains(s)) return _SelSection.xstocks;
    return _SelSection.allAssets;
  }
}

class _AssetRow extends StatelessWidget {
  const _AssetRow({
    required this.currency,
    required this.isSelected,
    required this.networkCount,
    required this.isNative,
    required this.symbolResolver,
    required this.onTap,
    this.showNetworkCount = true,
  });

  final CryptoCurrency currency;
  final bool isSelected;
  final int networkCount;
  final bool isNative;
  final bool showNetworkCount;
  final String Function(CryptoCurrency) symbolResolver;
  final ValueChanged<CryptoCurrency> onTap;

  @override
  Widget build(BuildContext context) {
    final grouped = networkCount > 1;
    final isL2Eth = currency.title == CryptoCurrency.eth.title && currency.tag != null;
    final showChain = !grouped && (!isNative || isL2Eth);
    final network = showChain ? cryptoCurrencyOrTokenToWalletType(currency) : null;
    final chainLabel = switch (network) {
      null when !showChain || currency.tag == null => null,
      WalletType.bsc => "BSC",
      WalletType.robinhood => "ROB",
      _ => chainNameForCurrency(currency),
    };
    return CurrencyPickerRow(
      currency: currency,
      assetName: grouped ? groupedAssetName(currency) : null,
      isSelected: isSelected,
      subtitle: grouped && showNetworkCount ? "$networkCount ${S.of(context).networks}" : null,
      chainPillLabel: chainLabel,
      chainBadgePath: network != null
          ? currency.chainIconPath ?? walletTypeToCryptoCurrency(network).chainIconPath
          : null,
      trailing: SymbolTrailing(currency: currency, symbolResolver: symbolResolver),
      onTap: () => onTap(currency),
    );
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
            TokenImageWidget(
              imageUrl: currency.iconPath ?? '',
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
