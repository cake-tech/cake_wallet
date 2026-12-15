import "package:flutter/foundation.dart";
import "package:flutter/material.dart";

class ErrorFlashOverlay extends StatefulWidget {
  const ErrorFlashOverlay({required this.child, super.key});

  static const isEnabled = kDebugMode || kProfileMode;

  static final _flashes = ValueNotifier<int>(0);

  final Widget child;

  static void flash() {
    if (!isEnabled) {
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _flashes.value++)
      ..scheduleFrame();
  }

  @override
  State<ErrorFlashOverlay> createState() => _ErrorFlashOverlayState();
}

class _ErrorFlashOverlayState extends State<ErrorFlashOverlay> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  // two pulses, ending transparent
  late final _opacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 2),
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 2),
  ]).animate(_controller);

  @override
  void initState() {
    super.initState();
    ErrorFlashOverlay._flashes.addListener(_flash);
  }

  @override
  void dispose() {
    ErrorFlashOverlay._flashes.removeListener(_flash);
    _controller.dispose();
    super.dispose();
  }

  void _flash() => _controller.forward(from: 0);

  @override
  Widget build(BuildContext context) => !ErrorFlashOverlay.isEnabled
      ? widget.child
      : Stack(
          fit: StackFit.passthrough,
          textDirection: TextDirection.ltr,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: SafeArea(
                    child: FadeTransition(
                      opacity: _opacity,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.fromBorderSide(BorderSide(color: Colors.red, width: 6)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
}
