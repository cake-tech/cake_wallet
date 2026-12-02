import 'package:mobx/mobx.dart';

part 'authentication_store.g.dart';

class AuthenticationStore = AuthenticationStoreBase with _$AuthenticationStore;

enum AuthenticationState { uninitialized, installed, allowed, allowedCreate, _reset }

abstract class AuthenticationStoreBase with Store {
  @observable
  int canaryField = 0;
  AuthenticationStoreBase() : state = AuthenticationState.uninitialized;

  @observable
  AuthenticationState state;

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
}
