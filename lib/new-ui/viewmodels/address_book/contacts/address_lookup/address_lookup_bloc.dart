import "package:bloc/bloc.dart";
import "package:bloc_concurrency/bloc_concurrency.dart";
import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/services/contact_lookup_service.dart";
import "package:rxdart/rxdart.dart";

part "address_lookup_event.dart";

part "address_lookup_state.dart";

const _minQueryLength = 3;
const _debounce = Duration(milliseconds: 400);

class AddressLookupBloc extends Bloc<AddressLookupEvent, AddressLookupState> {
  AddressLookupBloc(this._service) : super(const LookupIdle()) {
    on<LookupQueryChanged>(_onQueryChanged, transformer: _debounceRestartable(_debounce));
    on<LookupOptionSelected>(_onOptionSelected);
  }

  final ContactLookupService _service;

  List<AddressSource> get supportedSources => _service.supportedSources;

  Future<void> _onQueryChanged(LookupQueryChanged event, Emitter<AddressLookupState> emit) async {
    final query = event.query.trim();
    if (query.length < _minQueryLength) return emit(const LookupIdle());

    emit(const LookupLoading());
    try {
      emit(LookupDone(await _service.lookup(query)));
    } catch (_) {
      emit(const LookupFailed());
    }
  }

  void _onOptionSelected(LookupOptionSelected event, Emitter<AddressLookupState> emit) {
    final current = state;
    if (current is! LookupDone) return;
    if (event.index < 0 || event.index >= current.result.optionCount) return;
    emit(current.selecting(event.index));
  }
}

EventTransformer<E> _debounceRestartable<E>(Duration duration) =>
    (events, mapper) => restartable<E>().call(events.debounceTime(duration), mapper);
