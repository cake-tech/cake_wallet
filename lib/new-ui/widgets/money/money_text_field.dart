import "package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart";
import "dart:async";

import "package:cake_wallet/utils/decimal_input_formatter.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/currency.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

/// A [TextEditingController] that keeps a [Money] value in sync with its text.
///
/// The text representation is determined by [MoneySettingsState.useBaseUnit].
/// When the user edits the text, the controller parses it back into [amount].
///
/// The controller reads the unit from [settings] directly, so parsing and
/// formatting stay correct even before the controller is attached to a field or
/// while the field is unmounted.
class MoneyEditingController extends TextEditingController {
  MoneyEditingController({required Currency currency, required this.settings, Money? amount})
    : _currency = currency,
      _amount = amount {
    if (amount != null && amount.currency != currency) {
      throw ArgumentError.value(
        amount,
        "amount",
        "Expected a value in $currency but got ${amount.currency}.",
      );
    }

    _writeText();
    _settingsSubscription = settings.stream.listen(_onSettingsChanged);
  }

  final MoneySettingsCubit settings;
  late final StreamSubscription<MoneySettingsState> _settingsSubscription;

  Currency _currency;
  Currency get currency => _currency;
  set currency(Currency currency) {
    if (currency != _currency) {
      _currency = currency;
      amount = null;
    }
  }

  Money? _amount;
  Money? get amount => _amount;
  set amount(Money? value) {
    if (value != null && value.currency != currency) {
      throw ArgumentError.value(
        value,
        "amount",
        "Expected a value in $currency but got ${value.currency}.",
      );
    }

    _amount = value;
    _writeText();
  }

  bool get _useBaseUnit => settings.state.useBaseUnit(currency);

  /// Whether the current text was formatted or parsed in base units.
  late bool _renderedUseBaseUnit;

  void _onSettingsChanged(MoneySettingsState state) {
    // Also rewrites text that does not parse (e.g. a lone "."), which the
    // input formatter of the new unit might otherwise never accept again.
    if (_useBaseUnit != wasUsingBaseUnit) {
    if (state.useBaseUnit(currency) != _renderedUseBaseUnit) {
      _writeText();
    }
  }

  bool get _useBaseUnit => _settings?.useBaseUnit(currency) ?? false;

  Money? _parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    return Money.tryParse(trimmed, currency, isBaseUnit: _useBaseUnit);
  }

  String _format(Money? value) {
    if (value == null) {
      return "";
    }

    return value.toStringWithPrecision(useBaseUnit: _useBaseUnit, trimZeros: true);
  }

  bool _isWritingText = false;
  void _writeText() {
    final text = _format(_amount);
    _renderedUseBaseUnit = _useBaseUnit;
    if (text == value.text) {
      return;
    }

    _isWritingText = true;
    value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _isWritingText = false;
  }

  @override
  set value(TextEditingValue newValue) {
    if (!_isWritingText) {
      _amount = _parse(newValue.text);
      _renderedUseBaseUnit = _useBaseUnit;
    }

    super.value = newValue;
  }

  @override
  void dispose() {
    _settingsSubscription.cancel();
    super.dispose();
  }
}

/// A text field for editing [Money] values.
///
/// The edited amount is shown in the unit selected by the user's
/// [MoneySettingsState]: BTC/BTCLN respects the satoshi setting while every
/// other currency uses its normal decimals. Changing the setting while editing
/// re-renders the same amount in the newly selected unit.
///
/// Errors are shown through [InputDecoration.errorText], like with any [TextField].
///
/// The arguments mirror [TextField]. The keyboard type, input formatters and
/// line count are owned by the widget, because they depend on the unit.
class MoneyTextField extends StatefulWidget {
  const MoneyTextField({
    required this.currency,
    super.key,
    this.initialAmount,
    this.controller,
    this.focusNode,
    this.decoration,
    this.style,
    this.strutStyle,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.textInputAction,
    this.enabled,
    this.readOnly = false,
    this.autofocus = false,
    this.showCursor,
    this.cursorColor,
    this.cursorWidth = 2,
    this.cursorHeight,
    this.enableInteractiveSelection = true,
    this.contextMenuBuilder = _defaultContextMenuBuilder,
    this.scrollPadding = const EdgeInsets.all(20),
    this.onChanged,
    this.onTap,
    this.onTapOutside,
    this.onEditingComplete,
    this.onSubmitted,
  }) : assert(
         initialAmount == null || controller == null,
         "Provide either initialAmount or controller, not both.",
       );

  /// The currency of the edited [Money] value.
  final Currency currency;

  /// The initial amount. Mutually exclusive with [controller].
  final Money? initialAmount;

  /// An external controller. Mutually exclusive with [initialAmount].
  final MoneyEditingController? controller;

  /// Defines the keyboard focus for this widget.
  ///
  /// The [focusNode] is a long-lived object that's typically managed by a
  /// [StatefulWidget] parent. See [FocusNode] for more information.
  ///
  /// To give the keyboard focus to this widget, provide a [focusNode] and then
  /// use the current [FocusScope] to request the focus:
  ///
  /// ```dart
  /// FocusScope.of(context).requestFocus(myFocusNode);
  /// ```
  ///
  /// This happens automatically when the widget is tapped.
  ///
  /// To be notified when the widget gains or loses the focus, add a listener
  /// to the [focusNode]:
  ///
  /// ```dart
  /// myFocusNode.addListener(() { print(myFocusNode.hasFocus); });
  /// ```
  ///
  /// If null, this widget will create its own [FocusNode].
  ///
  /// See [TextField.focusNode].
  final FocusNode? focusNode;

  /// The decoration to show around the text field.
  ///
  /// By default, draws a horizontal line under the text field but can be
  /// configured to show an icon, label, hint text, and error text.
  ///
  /// Unlike [TextField.decoration], null uses a default [InputDecoration]
  /// instead of removing the decoration.
  final InputDecoration? decoration;

  /// The style to use for the text being edited.
  ///
  /// This text style is also used as the base style for the [decoration].
  ///
  /// If null, [TextTheme.bodyLarge] will be used. When the text field is disabled,
  /// [TextTheme.bodyLarge] with an opacity of 0.38 will be used instead.
  ///
  /// If null and [ThemeData.useMaterial3] is false, [TextTheme.titleMedium] will
  /// be used. When the text field is disabled, [TextTheme.titleMedium] with
  /// [ThemeData.disabledColor] will be used instead.
  final TextStyle? style;

  /// {@macro flutter.widgets.editableText.strutStyle}
  final StrutStyle? strutStyle;

  /// {@macro flutter.widgets.editableText.textAlign}
  final TextAlign textAlign;

  /// {@macro flutter.material.InputDecorator.textAlignVertical}
  final TextAlignVertical? textAlignVertical;

  /// The type of action button to use for the keyboard.
  ///
  /// Defaults to [TextInputAction.done].
  final TextInputAction? textInputAction;

  /// If false the text field is "disabled": it ignores taps and its
  /// [decoration] is rendered in grey.
  ///
  /// If non-null this property overrides the [decoration]'s
  /// [InputDecoration.enabled] property.
  ///
  /// When a text field is disabled, all of its children widgets are also
  /// disabled, including the [InputDecoration.suffixIcon]. If you need to keep
  /// the suffix icon interactive while disabling the text field, consider using
  /// [readOnly] and [enableInteractiveSelection] instead.
  final bool? enabled;

  /// {@macro flutter.widgets.editableText.readOnly}
  final bool readOnly;

  /// {@macro flutter.widgets.editableText.autofocus}
  final bool autofocus;

  /// {@macro flutter.widgets.editableText.showCursor}
  final bool? showCursor;

  /// The color of the cursor.
  ///
  /// The cursor indicates the current location of text insertion point in
  /// the field.
  ///
  /// If this is null it will default to the ambient
  /// [DefaultSelectionStyle.cursorColor]. If that is null, and the
  /// [ThemeData.platform] is [TargetPlatform.iOS] or [TargetPlatform.macOS]
  /// it will use [CupertinoThemeData.primaryColor]. Otherwise it will use
  /// the value of [ColorScheme.primary] of [ThemeData.colorScheme].
  final Color? cursorColor;

  /// {@macro flutter.widgets.editableText.cursorWidth}
  final double cursorWidth;

  /// {@macro flutter.widgets.editableText.cursorHeight}
  final double? cursorHeight;

  /// {@macro flutter.widgets.editableText.enableInteractiveSelection}
  final bool enableInteractiveSelection;

  /// {@macro flutter.widgets.EditableText.contextMenuBuilder}
  ///
  /// If not provided, will build a default menu based on the platform.
  ///
  /// See also:
  ///
  ///  * [AdaptiveTextSelectionToolbar], which is built by default.
  ///  * [BrowserContextMenu], which allows the browser's context menu on web to
  ///    be disabled and Flutter-rendered context menus to appear.
  final EditableTextContextMenuBuilder? contextMenuBuilder;

  /// {@macro flutter.widgets.editableText.scrollPadding}
  final EdgeInsets scrollPadding;

  /// Called whenever the user edits the text.
  ///
  /// Also called after [currency] changes on a field without a [controller]:
  /// the field then resets to [initialAmount].
  ///
  /// The value is `null` when the text is empty or cannot be parsed as [Money].
  final ValueChanged<Money?>? onChanged;

  /// {@macro flutter.material.textfield.onTap}
  final GestureTapCallback? onTap;

  /// {@macro flutter.widgets.editableText.onTapOutside}
  ///
  /// See also:
  ///
  ///  * [TapRegion] for how the region group is determined.
  final TapRegionCallback? onTapOutside;

  /// {@macro flutter.widgets.editableText.onEditingComplete}
  final VoidCallback? onEditingComplete;

  /// {@macro flutter.widgets.editableText.onSubmitted}
  ///
  /// See also:
  ///
  ///  * [TextInputAction.next] and [TextInputAction.previous], which
  ///    automatically shift the focus to the next/previous focusable item when
  ///    the user is done editing.
  final ValueChanged<String>? onSubmitted;

  static Widget _defaultContextMenuBuilder(
    BuildContext context,
    EditableTextState editableTextState,
  ) => AdaptiveTextSelectionToolbar.editableText(editableTextState: editableTextState);

  @override
  State<MoneyTextField> createState() => _MoneyTextFieldState();
}

class _MoneyTextFieldState extends State<MoneyTextField> {
  late MoneyEditingController _controller;
  late MoneySettingsState _settings;
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    _assertCurrencies();
    _settings = context.read<MoneySettingsCubit>().state;
    _attachController();
  }

  @override
  void didUpdateWidget(covariant MoneyTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    _assertCurrencies();

    if (widget.controller == oldWidget.controller && widget.currency == oldWidget.currency) {
      return;
    }

    final previousAmount = _controller.amount;
    _detachController();
    _settings = context.read<MoneySettingsCubit>().state;
    _attachController();

    // An owned controller is recreated from [MoneyTextField.initialAmount]
    // when the currency changes. Report that to the parent once the frame is
    // done, so it does not keep the amount of the previous currency.
    if (_ownsController && _controller.amount != previousAmount) {
    final resetController = _controller;
    final resetAmount = resetController.amount;
    if (_ownsController && resetAmount != previousAmount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_controller, resetController)) {
          widget.onChanged?.call(resetAmount);
        }
      });
    }
  }

  @override
  void dispose() {
    _detachController();
    super.dispose();
  }

  void _assertCurrencies() {
    assert(
      widget.initialAmount == null || widget.initialAmount!.currency == widget.currency,
      "initialAmount must use the same currency as the field.",
    );
    assert(
      widget.controller == null || widget.controller!.currency == widget.currency,
      "The controller must use the same currency as the field.",
    );
  }

  void _attachController() {
    final settings = context.read<MoneySettingsCubit>();
    final external = widget.controller;
    if (external != null) {
      assert(
        identical(external.settings, settings),
        "The controller must use the same MoneySettingsCubit as the field.",
      );
      _controller = external;
      _ownsController = false;
      // Rewriting the text of an external controller notifies its listeners,
      // which may belong to an ancestor. Do that after the current build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_controller, external)) {
          external.updateSettings(_settings);
        }
      });
    } else {
      _controller = MoneyEditingController(
        currency: widget.currency,
        amount: widget.initialAmount,
        settings: settings,
      );
      _ownsController = true;
    }
  }

  void _detachController() {
    if (_ownsController) {
      _controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<MoneySettingsCubit, MoneySettingsState>(
    buildWhen: (previous, current) =>
        previous.useBaseUnit(widget.currency) != current.useBaseUnit(widget.currency),
    builder: (context, state) {
      final maxDecimals = state.useBaseUnit(widget.currency) ? 0 : widget.currency.decimals;

      return TextField(
        controller: _controller,
        focusNode: widget.focusNode,
        decoration: widget.decoration ?? const InputDecoration(),
        style: widget.style,
        strutStyle: widget.strutStyle,
        textAlign: widget.textAlign,
        textAlignVertical: widget.textAlignVertical,
        textInputAction: widget.textInputAction,
        enabled: widget.enabled,
        readOnly: widget.readOnly,
        autofocus: widget.autofocus,
        showCursor: widget.showCursor,
        cursorColor: widget.cursorColor,
        cursorWidth: widget.cursorWidth,
        cursorHeight: widget.cursorHeight,
        enableInteractiveSelection: widget.enableInteractiveSelection,
        contextMenuBuilder: widget.contextMenuBuilder,
        scrollPadding: widget.scrollPadding,
        maxLines: 1,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.numberWithOptions(signed: false, decimal: maxDecimals > 0),
        inputFormatters: [DecimalInputFormatter(maxDecimals: maxDecimals)],
        onChanged: (_) => widget.onChanged?.call(_controller.amount),
        onTap: widget.onTap,
        onTapOutside: widget.onTapOutside,
        onEditingComplete: widget.onEditingComplete,
        onSubmitted: widget.onSubmitted,
      );
    },
    ),
  );
}
