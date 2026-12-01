part of "app_icon_bloc.dart";

@immutable
sealed class AppIconEvent {
  const AppIconEvent();
}

final class _Init extends AppIconEvent {
  const _Init();
}

final class AppIconSelected extends AppIconEvent {
  const AppIconSelected(this.icon);

  final AppIcon icon;
}
