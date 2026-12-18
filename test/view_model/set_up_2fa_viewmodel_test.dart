import "package:cake_wallet/core/auth_service.dart";
import "package:cake_wallet/entities/cake_2fa_preset_options.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/store/settings_store.dart";
import "package:cake_wallet/view_model/set_up_2fa_viewmodel.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mocktail/mocktail.dart";
import "package:shared_preferences/shared_preferences.dart";

class _MockAuthService extends Mock implements AuthService {}

class _MockSharedPreferences extends Mock implements SharedPreferences {}

class _FakeSettingsStore extends Fake implements SettingsStore {
  @override
  Cake2FAPresetsOptions selectedCake2FAPreset = Cake2FAPresetsOptions.normal;

  @override
  bool shouldRequireTOTP2FAForAccessingWallet = false;

  @override
  bool shouldRequireTOTP2FAForSendsToContact = false;

  @override
  bool shouldRequireTOTP2FAForSendsToNonContact = false;

  @override
  bool shouldRequireTOTP2FAForSendsToInternalWallets = false;

  @override
  bool shouldRequireTOTP2FAForExchangesToInternalWallets = false;

  @override
  bool shouldRequireTOTP2FAForExchangesToExternalWallets = false;

  @override
  bool shouldRequireTOTP2FAForAddingContacts = false;

  @override
  bool shouldRequireTOTP2FAForCreatingNewWallets = false;

  @override
  bool shouldRequireTOTP2FAForAllSecurityAndBackupSettings = false;

  Set<VerboseControlSettings> get requiredControls => {
    if (shouldRequireTOTP2FAForAccessingWallet) VerboseControlSettings.accessWallet,
    if (shouldRequireTOTP2FAForSendsToContact) VerboseControlSettings.sendsToContacts,
    if (shouldRequireTOTP2FAForSendsToNonContact) VerboseControlSettings.sendsToNonContacts,
    if (shouldRequireTOTP2FAForSendsToInternalWallets)
      VerboseControlSettings.sendsToInternalWallets,
    if (shouldRequireTOTP2FAForExchangesToInternalWallets)
      VerboseControlSettings.exchangesToInternalWallets,
    if (shouldRequireTOTP2FAForExchangesToExternalWallets)
      VerboseControlSettings.exchangesToExternalWallets,
    if (shouldRequireTOTP2FAForAddingContacts) VerboseControlSettings.addingContacts,
    if (shouldRequireTOTP2FAForCreatingNewWallets) VerboseControlSettings.creatingNewWallets,
    if (shouldRequireTOTP2FAForAllSecurityAndBackupSettings)
      VerboseControlSettings.securityAndBackupSettings,
  };
}

void main() {
  late _FakeSettingsStore settingsStore;

  setUpAll(() => S.current = const S());

  setUp(() => settingsStore = _FakeSettingsStore());

  Setup2FAViewModel createViewModel() =>
      Setup2FAViewModel(settingsStore, _MockSharedPreferences(), _MockAuthService());

  group("selectCakePreset", () {
    test("Custom keeps the requirements that are on", () {
      final viewModel = createViewModel();
      final normalControls = viewModel.presetsMap[Cake2FAPresetsOptions.normal]!.toSet();
      expect(settingsStore.requiredControls, normalControls);

      viewModel.selectCakePreset(Cake2FAPresetsOptions.custom);

      expect(settingsStore.selectedCake2FAPreset, Cake2FAPresetsOptions.custom);
      expect(settingsStore.requiredControls, normalControls);
    });

    test("Custom keeps the requirements of a user who had the removed Narrow preset", () {
      const narrowControls = {
        VerboseControlSettings.sendsToNonContacts,
        VerboseControlSettings.addingContacts,
        VerboseControlSettings.creatingNewWallets,
        VerboseControlSettings.securityAndBackupSettings,
      };
      settingsStore
        ..selectedCake2FAPreset = Cake2FAPresetsOptions.deserialize(raw: 0)
        ..shouldRequireTOTP2FAForSendsToNonContact = true
        ..shouldRequireTOTP2FAForAddingContacts = true
        ..shouldRequireTOTP2FAForCreatingNewWallets = true
        ..shouldRequireTOTP2FAForAllSecurityAndBackupSettings = true;
      final viewModel = createViewModel();
      expect(viewModel.selectedCake2FAPreset, Cake2FAPresetsOptions.custom);
      expect(settingsStore.requiredControls, narrowControls);

      viewModel.selectCakePreset(Cake2FAPresetsOptions.custom);

      expect(settingsStore.requiredControls, narrowControls);
    });

    test("Normal and Strict replace the requirements with their own", () {
      settingsStore
        ..selectedCake2FAPreset = Cake2FAPresetsOptions.custom
        ..shouldRequireTOTP2FAForAddingContacts = true;
      final viewModel = createViewModel();

      for (final preset in [Cake2FAPresetsOptions.strict, Cake2FAPresetsOptions.normal]) {
        viewModel.selectCakePreset(preset);

        expect(settingsStore.selectedCake2FAPreset, preset);
        expect(settingsStore.requiredControls, viewModel.presetsMap[preset]!.toSet());
      }
    });

    test("turning on one more requirement after Custom keeps the others", () {
      final viewModel = createViewModel();
      final before = settingsStore.requiredControls;
      viewModel.selectCakePreset(Cake2FAPresetsOptions.custom);

      viewModel.switchShouldRequireTOTP2FAForAccessingWallet(true);

      expect(settingsStore.selectedCake2FAPreset, Cake2FAPresetsOptions.custom);
      expect(settingsStore.requiredControls, {...before, VerboseControlSettings.accessWallet});
    });
  });
}
