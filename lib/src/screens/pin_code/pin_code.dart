import 'package:flutter/widgets.dart';
import 'package:cake_wallet/src/screens/pin_code/pin_code_widget.dart';

class PinCode extends PinCodeWidget {
  PinCode(void Function(String pin, PinCodeState state) onFullPin,
      void Function(String pin) onChangedPin, int initialPinLength, bool hasLengthSwitcher, Key key,
      {String? title, Color? titleColor})
      : super(
            key: key,
            title: title,
            titleColor: titleColor,
            onFullPin: onFullPin,
            onChangedPin: onChangedPin,
            hasLengthSwitcher: hasLengthSwitcher,
            initialPinLength: initialPinLength);

  @override
  PinCodeState createState() => PinCodeState();
}
