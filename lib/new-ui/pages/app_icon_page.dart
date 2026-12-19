import "package:cake_wallet/entities/app_icon.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/app_icon/app_icon_bloc.dart";
import "package:cake_wallet/new-ui/widgets/modal_page_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";
import "package:flutter_bloc/flutter_bloc.dart";

class AppIconPage extends StatelessWidget {
  const AppIconPage({super.key});

  static const _columns = 4;

  @override
  Widget build(BuildContext context) {
    final icons = AppIcon.available;

    return ModalPageWrapper(
      topBar: ModalTopBar(
        title: S.of(context).app_icon,
        leadingIcon: const Icon(Icons.arrow_back_ios_new),
        leadingSemanticLabel: S.of(context).seed_alert_back,
        onLeadingPressed: () => Navigator.of(context).pop(),
      ),
      content: BlocBuilder<AppIconBloc, AppIconState>(
        builder: (context, state) => switch (state) {
          AppIconNotLoaded() => const SizedBox.shrink(),
          AppIconLoaded(:final current) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
            decoration: ShapeDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
            ),
            child: Column(
              spacing: 24,
              children: [
                for (var start = 0; start < icons.length; start += _columns)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var col = 0; col < _columns; col++)
                        Expanded(
                          child: start + col < icons.length
                              ? _AppIconOption(
                                  icon: icons[start + col],
                                  isSelected: icons[start + col] == current,
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        },
      ),
    );
  }
}

class _AppIconOption extends StatelessWidget {
  const _AppIconOption({required this.icon, required this.isSelected});

  static const _size = 60.0;
  static const _cornerRadius = 11.68;
  static const _selectedScale = 52 / 60;
  static const _duration = Duration(milliseconds: 350);
  static const _curve = Curves.easeInOut;

  final AppIcon icon;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => context.read<AppIconBloc>().add(AppIconSelected(icon)),
        child: Column(
          spacing: 10,
          children: [
            AnimatedContainer(
              duration: _duration,
              curve: _curve,
              width: _size,
              height: _size,
              foregroundDecoration: BoxDecoration(
                border: Border.all(color: isSelected ? primary : Colors.transparent, width: 1.5),
                borderRadius: BorderRadius.circular(_cornerRadius),
              ),
              child: AnimatedScale(
                duration: _duration,
                curve: _curve,
                scale: isSelected ? _selectedScale : 1,
                child: CakeImageWidget(imageUrl: icon.iconPath, width: _size, height: _size),
              ),
            ),
            Text(
              icon.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10, color: isSelected ? primary : null),
            ),
          ],
        ),
      ),
    );
  }
}
