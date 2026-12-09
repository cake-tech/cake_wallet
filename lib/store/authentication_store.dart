import 'package:mobx/mobx.dart';

part 'authentication_store.g.dart';

class AuthenticationStore = AuthenticationStoreBase with _$AuthenticationStore;

enum AuthenticationState { uninitialized, installed, allowed, allowedCreate, _reset }

abstract class AuthenticationStoreBase with Store {
  AuthenticationStoreBase()
      : state = AuthenticationState.uninitialized,
        isLocked = false;

  @observable
  AuthenticationState state;

  @observable
  bool isLocked;

  DateTime? lastAuthTime;

  @action
  void installed() {
    state = AuthenticationState._reset;
    state = AuthenticationState.installed;
  }

  @action
  void allowed() {
    state = AuthenticationState._reset;
    state = AuthenticationState.allowed;
  }

  @action
  void allowedCreate() {
    state = AuthenticationState._reset;
    state = AuthenticationState.allowedCreate;
  }

  @action
  void lock() => isLocked = true;

  @action
  void unlock() {
    isLocked = false;
    lastAuthTime = DateTime.now();
  }

  @action
  void reset() {
    state = AuthenticationState.uninitialized;
    isLocked = false;
    lastAuthTime = null;
  }
}
