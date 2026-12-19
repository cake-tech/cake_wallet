part of "app_icon_bloc.dart";

@immutable
sealed class AppIconState {
  const AppIconState();
}

final class AppIconNotLoaded extends AppIconState {
  const AppIconNotLoaded();
}

final class AppIconLoaded extends AppIconState {
  const AppIconLoaded(this.current);

  final AppIcon? current;
}
