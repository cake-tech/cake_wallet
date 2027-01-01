import "dart:math";

import 'package:cake_wallet/utils/device_info.dart';
import 'package:cake_wallet/utils/responsive_layout_util.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import "package:cake_wallet/utils/test_id.dart";
import 'package:another_flushbar/flushbar.dart';
import 'package:flutter/material.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:flutter/services.dart';

class PinCodeWidget extends StatefulWidget {
  PinCodeWidget({
    required Key key,
    required this.onFullPin,
    required this.initialPinLength,
    required this.onChangedPin,
    required this.hasLengthSwitcher,
    this.onChangedPinLength,
  }) : super(key: key);

  final void Function(String pin, PinCodeState state) onFullPin;
  final void Function(String pin) onChangedPin;
  final void Function(int length)? onChangedPinLength;
  final bool hasLengthSwitcher;
  final int initialPinLength;

  @override
  State<StatefulWidget> createState() => PinCodeState();
}

class PinCodeState<T extends PinCodeWidget> extends State<T> {
  PinCodeState()
      : _aspectRatio = 0,
        pinLength = 0,
        pin = '',
        title = '';
  static const defaultPinLength = fourPinLength;
  static const sixPinLength = 6;
  static const fourPinLength = 4;
  static const _mobileKeyAspectRatio = 1.1;
  static const _keyHorizontalMargin = 10.0;
  static const _minKeypadWidth = 3 * (kMinInteractiveDimension + 2 * _keyHorizontalMargin);
  final _gridViewKey = GlobalKey();
  final _key = GlobalKey<ScaffoldState>();
  late final FocusNode _focusNode;

  int pinLength;
  String pin;
  String title;
  double _aspectRatio;
  Flushbar<void>? _progressBar;

  int currentPinLength() => pin.length;

  @override
  void initState() {
    super.initState();
    pinLength = widget.initialPinLength;
    pin = '';
    title = S.current.enter_your_pin;
    _aspectRatio = 0;
    _focusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _focusNode.requestFocus();
      _afterLayout();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void setTitle(String title) => setState(() => this.title = title);

  void clear() => setState(() => pin = '');

  void reset() => setState(() {
        pin = '';
        pinLength = widget.initialPinLength;
        title = S.current.enter_your_pin;
      });

  void changePinLength(int length) {
    setState(() {
      pinLength = length;
      pin = '';
    });

    widget.onChangedPinLength?.call(length);
  }

  void setDefaultPinLength() => changePinLength(widget.initialPinLength);

  void calculateAspectRatio() {
    final renderBox = _gridViewKey.currentContext!.findRenderObject() as RenderBox;
    final cellWidth = renderBox.size.width / 3;
    final cellHeight = renderBox.size.height / 4;

    if (cellWidth > 0 && cellHeight > 0) {
      _aspectRatio = cellWidth / cellHeight;
    }

    setState(() {});
  }

  double get _keyAspectRatio =>
      DeviceInfo.instance.isDesktop ? _aspectRatio : _mobileKeyAspectRatio;

  double _keypadWidthToFitFourRows(BoxConstraints constraints) {
    final keyHeightToFitFourRows = constraints.maxHeight / 4;
    return keyHeightToFitFourRows * _keyAspectRatio * 3;
  }

  double _keypadMaxWidth(BoxConstraints constraints) =>
      min(constraints.maxWidth, max(_keypadWidthToFitFourRows(constraints), _minKeypadWidth));

  double _keypadChildAspectRatio(BoxConstraints constraints) {
    final width = _keypadMaxWidth(constraints);
    if (width <= _keypadWidthToFitFourRows(constraints)) {
      return _keyAspectRatio;
    }
    return width / 3 / (constraints.maxHeight / 4);
  }

  void changeProcessText(String text) {
    hideProgressText();
    _progressBar = createBar<void>(text, context, duration: null)..show(_key.currentContext!);
  }

  void close() {
    _progressBar?.dismiss();
    Navigator.of(_key.currentContext!).pop();
  }

  void hideProgressText() {
    _progressBar?.dismiss();
    _progressBar = null;
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(key: _key, body: body(context), resizeToAvoidBottomInset: false);

  Widget body(BuildContext context) {
    final deleteIconImage = Image.asset(
      'assets/images/delete_icon.png',
      color: Theme.of(context).colorScheme.primary,
    );

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (_, keyEvent) {
        if (keyEvent is KeyDownEvent || keyEvent is KeyRepeatEvent) {
          if (keyEvent.logicalKey == LogicalKeyboardKey.backspace ||
              keyEvent.logicalKey.keyLabel == "Backspace") {
            _pop();
            return KeyEventResult.handled;
          }
          final int? number = int.tryParse(keyEvent.character ?? '');
          if (number != null) {
            _push(number);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Container(
        color: Theme.of(context).colorScheme.surface,
        padding: EdgeInsets.only(left: 44.0, right: 44.0, bottom: 60.0),
        child: Column(
          children: <Widget>[
            Spacer(flex: 2),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    fontSize: 20,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
            Spacer(flex: 2),
            Semantics(
              container: true,
              liveRegion: true,
              identifier: "pin_code_progress_key",
              label: S.of(context).pin_digits_entered("${pin.length}", "$pinLength"),
              child: Container(
              width: 180,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(pinLength, (index) {
                  const size = 10.0;
                  final isFilled = pin.length > index ? pin[index] != null : false;

                  return Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: isFilled
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
                      ));
                }),
              ),
            ),
            ),
            Spacer(flex: 3),
            if (widget.hasLengthSwitcher) ...[
              TextButton(
                onPressed: () {
                  changePinLength(pinLength == PinCodeState.fourPinLength
                      ? PinCodeState.sixPinLength
                      : PinCodeState.fourPinLength);
                },
                child: Text(
                  _changePinLengthText(),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                ),
              )
            ],
            Spacer(flex: 1),
            Flexible(
              flex: 24,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: ResponsiveLayoutUtilBase.kDesktopMaxWidthConstraint,
                  ),
                  child: Container(
                    key: _gridViewKey,
                    child: _aspectRatio > 0
                        ? ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                            child: LayoutBuilder(
                              builder: (_, constraints) => ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: _keypadMaxWidth(constraints)),
                                child: GridView.count(
                                  shrinkWrap: true,
                                  crossAxisCount: 3,
                                  childAspectRatio: _keypadChildAspectRatio(constraints),
                                  physics: const NeverScrollableScrollPhysics(),
                                  children: List.generate(12, (index) {
                                    const marginRight = _keyHorizontalMargin;
                                    const marginLeft = _keyHorizontalMargin;

                                    if (index == 9) {
                                      // Empty container
                                      return Container(
                                        margin: EdgeInsets.only(
                                          left: marginLeft,
                                          right: marginRight,
                                        ),
                                      );
                                    } else if (index == 10) {
                                      index = 0;
                                    } else if (index == 11) {
                                      return MergeSemantics(
                                        child: Container(
                                          margin: EdgeInsets.only(
                                            left: marginLeft,
                                            right: marginRight,
                                          ),
                                          child: Semantics(
                                            identifier: "pin_code_delete_button_key",
                                            label: S.of(context).delete,
                                            button: true,
                                            onTap: () => _pop(),
                                            child: TextButton(
                                              onPressed: () => {
                                                _pop(),
                                                HapticFeedback.mediumImpact(),
                                              },
                                              style: TextButton.styleFrom(
                                                backgroundColor: Theme.of(
                                                  context,
                                                ).colorScheme.surfaceContainer,
                                                shape: CircleBorder(),
                                              ),
                                              child: deleteIconImage,
                                            ),
                                          ),
                                        ),
                                      );
                                    } else {
                                      index++;
                                    }

                                    return Container(
                                      margin: EdgeInsets.only(left: marginLeft, right: marginRight),
                                      child: TestId.merge(
                                        "pin_code_button_${index}_key",
                                        child: TextButton(
                                          key: ValueKey('pin_code_button_${index}_key'),
                                          onPressed: () => {
                                            _push(index),
                                            HapticFeedback.mediumImpact(),
                                          },
                                          style: TextButton.styleFrom(
                                            backgroundColor: Theme.of(
                                              context,
                                            ).colorScheme.surfaceContainer,
                                            shape: CircleBorder(),
                                          ),
                                          child: Text(
                                            '$index',
                                            style: Theme.of(context).textTheme.headlineMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 30,
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              ),
            )
          ],
        ),
      ),
    );
  }

  void _push(int num) {
    setState(() {
      if (currentPinLength() >= pinLength) {
        return;
      }

      pin += num.toString();

      widget.onChangedPin(pin);

      if (pin.length == pinLength) {
        widget.onFullPin(pin, this);
      }
    });
  }

  void _pop() {
    if (currentPinLength() == 0) {
      return;
    }

    setState(() => pin = pin.substring(0, pin.length - 1));
  }

  String _changePinLengthText() {
    return S.current.use +
        (pinLength == PinCodeState.fourPinLength
            ? '${PinCodeState.sixPinLength}'
            : '${PinCodeState.fourPinLength}') +
        S.current.digit_pin;
  }

  void _afterLayout() {
    setDefaultPinLength();
    calculateAspectRatio();
  }
}
