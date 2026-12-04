import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_footer.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_list_container.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_row.dart";
import "package:cake_wallet/new-ui/widgets/currency_picker/picker_section_header.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/gestures.dart";
import "package:flutter/material.dart";

class StablecoinsPage extends StatefulWidget {
  const StablecoinsPage({
    required this.stablecoins,
    required this.selected,
    required this.symbolResolver,
    required this.pickNetwork,
    super.key,
  });

  final List<CryptoCurrency> stablecoins;
  final CryptoCurrency? selected;
  final String Function(CryptoCurrency) symbolResolver;
  final Future<CryptoCurrency?> Function(CryptoCurrency) pickNetwork;

  @override
  State<StablecoinsPage> createState() => _StablecoinsPageState();
}

class _StablecoinsPageState extends State<StablecoinsPage> with SingleTickerProviderStateMixin {
  static const double _dismissFraction = 0.4;
  static const double _dismissVelocity = 500;

  final TextEditingController _searchController = TextEditingController();
  late final AnimationController _drag = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final Animation<Offset> _offset =
      _drag.drive(Tween<Offset>(begin: Offset.zero, end: const Offset(0, 1)));
  late final ScrollController _scrollController =
      _PullToDismissScrollController(onPull: _pullBy, onRelease: _release);
  bool _isClosing = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _drag.dispose();
    super.dispose();
  }

  Future<void> _onTap(CryptoCurrency stablecoin) async {
    if (!_drag.isDismissed) {
      return;
    }
    final picked = await widget.pickNetwork(stablecoin);
    if (picked != null && mounted) {
      Navigator.of(context).pop(picked);
    }
  }

  bool _pullBy(double delta) {
    if (_isClosing) {
      return true;
    }
    if (_drag.isDismissed && delta <= 0) {
      return false;
    }
    _drag.value += delta / context.size!.height;
    return true;
  }

  void _release(double velocity) {
    if (_drag.isDismissed || _isClosing) {
      return;
    }
    if (velocity > _dismissVelocity || _drag.value > _dismissFraction) {
      setState(() => _isClosing = true);
      final flingVelocity = velocity / context.size!.height;
      _drag.fling(velocity: flingVelocity > 1 ? flingVelocity : 1).then((_) {
        if (mounted && ModalRoute.of(context)!.isCurrent) {
          Navigator.of(context).pop();
        }
      });
    } else {
      _drag.animateBack(0, curve: Curves.easeOut);
    }
  }

  Widget _swipeToDismiss(Widget child) => SlideTransition(
        position: _offset,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (details) => _pullBy(details.delta.dy),
          onVerticalDragEnd: (details) => _release(details.primaryVelocity ?? 0),
          child: NotificationListener<ScrollNotification>(
            onNotification: (_) => true,
            child: child,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final matches = widget.stablecoins
        .where(
          (c) =>
              c.title.toLowerCase().contains(query) ||
              stablecoinNameForCurrency(c).toLowerCase().contains(query),
        )
        .toList(growable: false);
    final groups = groupStablecoins(matches);
    final selectedTitle = widget.selected?.title.toUpperCase();
    final footerHeight = CurrencyPickerFooter.heightFor(hasAction: false);
    final page = Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Column(
          children: [
            ModalTopBar(
              testId: "stablecoins_page_top_bar",
              title: S.of(context).picker_section_stablecoins,
              leadingIcon: const Icon(Icons.arrow_back_ios_new),
              leadingSemanticLabel: S.of(context).seed_alert_back,
              onLeadingPressed: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Stack(
                children: [
                  if (matches.isEmpty)
                    Center(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(24, 24, 24, footerHeight),
                        child: Text(
                          S.of(context).picker_no_matches,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    )
                  else
                    ListView(
                      controller: _scrollController,
                      padding: EdgeInsets.fromLTRB(16, 8, 16, footerHeight),
                      children: [
                        for (final (title, coins) in [
                          (S.of(context).picker_section_popular, groups.popular),
                          (S.of(context).picker_section_euro_stablecoins, groups.euro),
                          (S.of(context).other, groups.other),
                        ])
                          if (coins.isNotEmpty) ...[
                            PickerSectionHeader(title: title),
                            CurrencyPickerListContainer(
                              rows: [
                                for (final coin in coins)
                                  CurrencyPickerRow(
                                    currency: coin,
                                    assetName: stablecoinNameForCurrency(coin),
                                    isSelected: coin.title.toUpperCase() == selectedTitle,
                                    trailing: SymbolTrailing(
                                      currency: coin,
                                      symbolResolver: widget.symbolResolver,
                                    ),
                                    onTap: () => _onTap(coin),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 20),
                          ],
                      ],
                    ),
                  CurrencyPickerFooter(searchController: _searchController),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return _swipeToDismiss(AbsorbPointer(absorbing: _isClosing, child: page));
  }
}

class _PullToDismissScrollController extends ScrollController {
  _PullToDismissScrollController({required this.onPull, required this.onRelease});

  final bool Function(double delta) onPull;
  final ValueChanged<double> onRelease;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) =>
      _PullToDismissScrollPosition(
        physics: physics,
        context: context,
        onPull: onPull,
        onRelease: onRelease,
        oldPosition: oldPosition,
      );
}

class _PullToDismissScrollPosition extends ScrollPositionWithSingleContext {
  _PullToDismissScrollPosition({
    required super.physics,
    required super.context,
    required this.onPull,
    required this.onRelease,
    super.oldPosition,
  });

  final bool Function(double delta) onPull;
  final ValueChanged<double> onRelease;
  bool _pulling = false;

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    _pulling = pixels <= minScrollExtent;
    return super.drag(details, dragCancelCallback);
  }

  @override
  void applyUserOffset(double delta) {
    _pulling = _pulling && onPull(delta);
    if (!_pulling) {
      super.applyUserOffset(delta);
    }
  }

  @override
  void goBallistic(double velocity) {
    if (!_pulling) {
      super.goBallistic(velocity);
      return;
    }
    _pulling = false;
    onRelease(-velocity);
    super.goBallistic(0);
  }
}
