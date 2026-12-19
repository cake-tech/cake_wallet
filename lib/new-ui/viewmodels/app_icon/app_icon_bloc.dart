import "dart:io";

import "package:bloc/bloc.dart";
import "package:bloc_concurrency/bloc_concurrency.dart";
import "package:cake_wallet/entities/app_icon.dart";
import "package:cake_wallet/main.dart";
import "package:cw_core/app_icon_native.dart";
import "package:meta/meta.dart";

part "app_icon_event.dart";
part "app_icon_state.dart";

class AppIconBloc extends Bloc<AppIconEvent, AppIconState> {
  AppIconBloc() : super(const AppIconNotLoaded()) {
    on<_Init>(_onInit);
    on<AppIconSelected>(_onAppIconSelected, transformer: droppable());

    add(const _Init());
  }

  Future<void> _onInit(_Init event, Emitter<AppIconState> emit) async =>
      emit(AppIconLoaded(AppIcon.fromNativeName(await getAppIconNative())));

  Future<void> _onAppIconSelected(AppIconSelected event, Emitter<AppIconState> emit) async {
    if (state case AppIconLoaded(:final current) when current == event.icon) {
      return;
    }

    if (await setAppIconNative(event.icon.nativeName)) {
      emit(AppIconLoaded(event.icon));

      // Android removes the quick actions together with the launcher entry they were set for
      if (Platform.isAndroid) {
        await setQuickActionItems();
      }
    }
  }
}
