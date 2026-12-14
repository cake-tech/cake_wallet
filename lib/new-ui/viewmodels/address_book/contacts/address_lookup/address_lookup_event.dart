part of "address_lookup_bloc.dart";

sealed class AddressLookupEvent {
  const AddressLookupEvent();
}

final class LookupQueryChanged extends AddressLookupEvent {
  const LookupQueryChanged(this.query);

  final String query;
}

final class LookupOptionSelected extends AddressLookupEvent {
  const LookupOptionSelected(this.index);

  final int index;
}
