part of "address_lookup_bloc.dart";

sealed class AddressLookupState {
  const AddressLookupState();
}

final class LookupIdle extends AddressLookupState {
  const LookupIdle();
}

final class LookupLoading extends AddressLookupState {
  const LookupLoading();
}

final class LookupDone extends AddressLookupState {
  LookupDone(this.result, {int? selectedIndex})
    : selectedIndex = selectedIndex ?? (result.optionCount == 1 ? 0 : null);

  final LookupResult result;
  final int? selectedIndex;

  LookupSelection? get selection {
    final index = selectedIndex;
    return index == null ? null : result.selectionAt(index);
  }

  LookupDone selecting(int index) => LookupDone(result, selectedIndex: index);
}

final class LookupFailed extends AddressLookupState {
  const LookupFailed();
}
