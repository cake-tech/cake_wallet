import 'dart:io';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/src/widgets/scrollable_with_bottom_section.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/wallet_type_utils.dart';
import '../../widgets/gradient_background.dart';
import '../../widgets/animated_typing_text.dart';

class CreatePinWelcomePage extends BasePage {
  CreatePinWelcomePage(this.isWalletPasswordDirectInput);

  final bool isWalletPasswordDirectInput;

  static const imageAspectRatio = 1.25;
  static const imageMaxWidth = 600.0;
  final welcomeImageLight = 'assets/images/welcome_light_theme.svg';
  final welcomeImageDark = 'assets/images/welcome_dark_theme.svg';
  final cakeLogoLight = 'assets/images/cake_logo_light.svg';
  final cakeLogoDark = 'assets/images/cake_logo_dark.svg';

  String appTitle(BuildContext context) {
    if (isMoneroOnly) {
      return S.of(context).monero_com;
    }

    return S.of(context).cake_wallet;
  }

  String appDescription(BuildContext context) {
    if (isMoneroOnly) {
      return S.of(context).monero_com_wallet_text;
    }

    return S.of(context).payment_made_easy;
  }

  @override
  bool get gradientBackground => true;

  @override
  Widget Function(BuildContext, Widget) get rootWrapper =>
      (BuildContext context, Widget scaffold) => GradientBackground(scaffold: scaffold);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      resizeToAvoidBottomInset: false,
      body: Builder(
        builder: (BuildContext context) {
          return Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              gradient: LinearGradient(
                colors: [
                  Theme.of(context).colorScheme.surface,
                  currentTheme.customColors.backgroundGradientColor,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: body(context),
          );
        },
      ),
    );
  }

  @override
  Widget body(BuildContext context) {
    String welcomeImage;
    String cakeLogoThemed;

    if (currentTheme.isDark) {
      welcomeImage = welcomeImageDark;
      cakeLogoThemed = cakeLogoDark;
    } else {
      welcomeImage = welcomeImageLight;
      cakeLogoThemed = cakeLogoLight;
    }

    // The headline lives in a Positioned with only `top` set, which Flutter
    // lays out with unbounded width: text there can neither wrap nor shrink,
    // so a long word (Tamil "வரவேற்கிறோம்") is painted past both screen edges
    // with no overflow report. Bound it to the visible width.
    final headlineWidth =
        MediaQuery.sizeOf(context).width.clamp(0.0, imageMaxWidth) - 32;

    return PopScope(
      canPop: false,
      child: SafeArea(
        top: false,
        bottom: Platform.isAndroid,
        child: ScrollableWithBottomSection(
          contentPadding: EdgeInsets.zero,
          content: LayoutBuilder(
            builder: (context, constraints) {
              final availableWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : MediaQuery.sizeOf(context).width;
              final isWide = availableWidth > imageMaxWidth;
              final heroWidth = availableWidth.clamp(0.0, imageMaxWidth);
              final heroHeight = heroWidth / imageAspectRatio;

              Widget heroImage = AspectRatio(
                aspectRatio: imageAspectRatio,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: CakeImageWidget(
                    imageUrl: welcomeImage,
                    fit: BoxFit.contain,
                  ),
                ),
              );

              if (isWide && !currentTheme.isDark) {
                // In light theme the clouds extend to the SVG's horizontal edges,
                // so feather them gently when centered on wide desktop windows.
                heroImage = ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: [0.0, 0.12, 0.88, 1.0],
                  ).createShader(bounds),
                  blendMode: BlendMode.dstIn,
                  child: heroImage,
                );
              }

              return SizedBox(
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: heroHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: currentTheme.isDark
                                ? const [
                                    Color(0xFF142040),
                                    Color(0xFF14234B),
                                    Color(0x001B284A),
                                  ]
                                : const [
                                    Color(0xFF68BEEF),
                                    Color(0x00FFFFFF),
                                  ],
                            stops:
                                currentTheme.isDark ? const [0.0, 0.64, 1.0] : const [0.0, 1.0],
                          ),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: imageMaxWidth),
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          heroImage,
                          Positioned(
                            top: heroHeight * 0.57,
                            // Positioned with only `top` gets unbounded width; `width`
                            // keeps the headline inside the screen.
                            width: headlineWidth,
                            child: Column(
                              children: <Widget>[
                                // A single long word (Tamil "வரவேற்கிறோம்") cannot wrap:
                                // the Text keeps the box width and paints the glyphs
                                // past it, so the word is cut off at both screen
                                // edges without any overflow report. Shrink instead.
                                AutoSizeText(
                                  S.current.welcome,
                                  maxLines: 1,
                                  minFontSize: 24,
                                  wrapWords: false,
                                  style: Theme.of(context).textTheme.displayLarge?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 60,
                                        letterSpacing: 2.5,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                  textAlign: TextAlign.center,
                                ),
                                SizedBox(height: 16),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      S.current.to.toLowerCase(),
                                      style: Theme.of(context).textTheme.titleMedium,
                                      textAlign: TextAlign.center,
                                    ),
                                    SizedBox(width: 8),
                                    if (!isMoneroOnly) ...[
                                      SizedBox(width: 8),
                                      CakeImageWidget(
                                        height: 40,
                                        imageUrl: cakeLogoThemed,
                                        fit: BoxFit.contain,
                                      ),
                                      SizedBox(width: 8),
                                    ],
                                    Text(
                                      appTitle(context),
                                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                                SizedBox(height: 48),
                                if (isMoneroOnly)
                                  Text(
                                    appDescription(context),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(fontWeight: FontWeight.w500),
                                    textAlign: TextAlign.center,
                                  ),
                                // The headline above is width-bounded; keep this
                                // row inside the same box (Tamil "பெறுநர்").
                                if (!isMoneroOnly)
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AnimatedTypingText(
                                          words: [
                                            S.current.payments,
                                            S.current.privacy,
                                            S.current.security,
                                          ],
                                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                                fontWeight: FontWeight.w600,
                                                color: Theme.of(context).colorScheme.primary,
                                              ),
                                          cursorColor: Theme.of(context).colorScheme.primary,
                                          cursorHeight: 28,
                                          cursorWidth: 4,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          S.current.made_easy,
                                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          bottomSection: Column(
            children: [
              RichText(
                textAlign: TextAlign.center,
                text: TextSpan(
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                  children: [
                    TextSpan(
                      text: 'By continuing, you agree to our ',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                    TextSpan(
                      text: 'Terms of Service',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            decoration: TextDecoration.underline,
                            fontWeight: FontWeight.w700,
                          ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = () => Navigator.pushNamed(context, Routes.readDisclaimer),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.only(top: 24),
                child: PrimaryButton(
                  key: ValueKey('create_pin_welcome_page_create_a_pin_button_key'),
                  onPressed: () => Navigator.pushNamed(context, Routes.welcomeWallet),
                  text:
                      isWalletPasswordDirectInput ? S.current.set_up_a_wallet : S.current.set_a_pin,
                  color: Theme.of(context).colorScheme.primary,
                  textColor: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
              SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
