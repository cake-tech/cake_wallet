import "package:cake_wallet/entities/seed_type.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/monero/monero.dart";
import "package:cake_wallet/src/screens/restore/wallet_restore_from_seed_form.dart";
import "package:cake_wallet/src/widgets/validable_annotated_editable_text.dart";
import "package:cake_wallet/view_model/seed_settings_view_model.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:mobx/mobx.dart" hide when;
import "package:mocktail/mocktail.dart";
import "package:polyseed/polyseed.dart";

const _seedFieldKey = ValueKey("wallet_restore_from_seed_wallet_seeds_textfield_key");

class _MockMonero extends Mock implements Monero {}

/// Seed settings backed by a real MobX observable, so the form's reaction
/// fires exactly as it does against the persisted setting.
class _FakeSeedSettingsViewModel extends Mock implements SeedSettingsViewModel {
  _FakeSeedSettingsViewModel(MoneroSeedType initial) : _seedType = Observable(initial);

  final Observable<MoneroSeedType> _seedType;

  @override
  MoneroSeedType get moneroSeedType => _seedType.value;

  @override
  void setMoneroSeedType(MoneroSeedType seedType) =>
      runInAction(() => _seedType.value = seedType);
}

Future<GlobalKey<WalletRestoreFromSeedFormState>> _pumpForm(
  WidgetTester tester, {
  required SeedSettingsViewModel seedSettingsViewModel,
  List<String>? languageChanges,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final formKey = GlobalKey<WalletRestoreFromSeedFormState>();
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.delegate.supportedLocales,
      locale: const Locale("en", ""),
      home: Scaffold(
        body: SingleChildScrollView(
          child: WalletRestoreFromSeedForm(
            key: formKey,
            displayLanguageSelector: true,
            displayBlockHeightSelector: false,
            displayWalletPassword: false,
            type: WalletType.monero,
            seedSettingsViewModel: seedSettingsViewModel,
            onLanguageChange: languageChanges?.add,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return formKey;
}

/// Spans the seed field renders with its invalid style, i.e. words shown in
/// red because they are not in the active word list.
List<TextSpan> _invalidSpans(WidgetTester tester) {
  final field = tester.widget<ValidatableAnnotatedEditableText>(find.byKey(_seedFieldKey));
  final state = tester.state<ValidatableAnnotatedEditableTextState>(find.byKey(_seedFieldKey));
  final children = state.buildTextSpan().children ?? const <InlineSpan>[];

  return children
      .whereType<TextSpan>()
      .where((span) =>
          span.style?.color == field.invalidStyle.color && (span.text?.trim().isNotEmpty ?? false))
      .toList();
}

/// Enters [text] into the seed field as keyboard input would.
///
/// tester.enterText cannot be used here: its showKeyboard step looks for a
/// descendant (or the root itself) matching find.byType(EditableText), and
/// byType matches the exact runtime type only. The seed field is a
/// ValidatableAnnotatedEditableText, an EditableText subclass, so that finder
/// is empty and state() throws "Bad state: No element" even though the keyed
/// field is in the tree and onstage. Instead, focus the field so it opens its
/// text input connection and drive that connection through testTextInput, the
/// route the enterText docs prescribe for custom EditableText-like widgets.
/// The text then reaches the controller exactly as typed or pasted input
/// does, firing the same change listeners.
Future<void> _enterSeedText(WidgetTester tester, String text) async {
  final seedField = find.byKey(_seedFieldKey);
  expect(seedField, findsOneWidget);

  final field = tester.widget<ValidatableAnnotatedEditableText>(seedField);
  field.focusNode.requestFocus();
  await tester.pump();
  expect(field.focusNode.hasFocus, isTrue);

  tester.testTextInput.enterText(text);
  await tester.pump();

  // Guard against a silently unconnected input leaving the field empty,
  // which would let the language and span assertions pass vacuously.
  expect(field.controller.text, text);
}

void main() {
  late Monero? previousMonero;

  setUpAll(() {
    S.current = const S();
  });

  setUp(() {
    previousMonero = monero;
    final mockMonero = _MockMonero();
    // Mirror CWMonero.getMoneroWordList for Polyseed languages. Legacy
    // languages return no words: "abandon" is a Polyseed/BIP39 word that is
    // not in the legacy English list, and an empty legacy list keeps a
    // regression to plain "English" from passing by accident.
    when(() => mockMonero.getMoneroWordList(any())).thenAnswer((invocation) {
      final language = invocation.positionalArguments.first as String;
      if (language.startsWith("POLYSEED_")) {
        return PolyseedLang.getByEnglishName(language.replaceAll("POLYSEED_", "")).words;
      }
      return const <String>[];
    });
    monero = mockMonero;
  });

  tearDown(() {
    monero = previousMonero;
  });

  group("encodeSeedLanguage", () {
    final cases = <(MoneroSeedType, String, String)>[
      (MoneroSeedType.polyseed, "English", "POLYSEED_English"),
      (MoneroSeedType.polyseed, "Spanish", "POLYSEED_Spanish"),
      (MoneroSeedType.polyseed, "Korean", "POLYSEED_Korean"),
      // Dutch has no Polyseed word list: clamp instead of encoding a
      // combination that would validate against the wrong list.
      (MoneroSeedType.polyseed, "Dutch", "POLYSEED_English"),
      (MoneroSeedType.legacy, "English", "English"),
      (MoneroSeedType.legacy, "Spanish", "Spanish"),
      (MoneroSeedType.legacy, "Dutch", "Dutch"),
      // Korean has no legacy word list.
      (MoneroSeedType.legacy, "Korean", "English"),
      (MoneroSeedType.bip39, "English", "POLYSEED_English"),
      // BIP39 restore only validates English, so Spanish must clamp and the
      // words show as invalid instead of matching the Polyseed list.
      (MoneroSeedType.bip39, "Spanish", "POLYSEED_English"),
      // Deprecated Wownero 14-word seed: plain English, current behaviour
      // kept until its word list is verified against a real seed.
      (MoneroSeedType.wowneroSeed, "English", "English"),
      (MoneroSeedType.wowneroSeed, "Spanish", "English"),
      (MoneroSeedType.polyseed, "Klingon", "POLYSEED_English"),
      (MoneroSeedType.legacy, "Klingon", "English"),
    ];

    for (final (type, baseLanguage, expected) in cases) {
      test("$type + $baseLanguage encodes as $expected", () {
        expect(WalletRestoreFromSeedFormState.encodeSeedLanguage(type, baseLanguage), expected);
      });
    }
  });

  group("sanitizeSeedType", () {
    final cases = <(MoneroSeedType, WalletType, MoneroSeedType)>[
      (MoneroSeedType.legacy, WalletType.monero, MoneroSeedType.legacy),
      (MoneroSeedType.polyseed, WalletType.monero, MoneroSeedType.polyseed),
      (MoneroSeedType.bip39, WalletType.monero, MoneroSeedType.bip39),
      (MoneroSeedType.legacy, WalletType.wownero, MoneroSeedType.legacy),
      (MoneroSeedType.polyseed, WalletType.wownero, MoneroSeedType.polyseed),
      (MoneroSeedType.wowneroSeed, WalletType.wownero, MoneroSeedType.wowneroSeed),
      // Types persisted while restoring another wallet fall back to the
      // default instead of leaking into this form.
      (MoneroSeedType.bip39, WalletType.wownero, MoneroSeedType.defaultSeedType),
      (MoneroSeedType.wowneroSeed, WalletType.monero, MoneroSeedType.defaultSeedType),
      (MoneroSeedType.polyseed, WalletType.bitcoin, MoneroSeedType.legacy),
      (MoneroSeedType.bip39, WalletType.haven, MoneroSeedType.legacy),
      (MoneroSeedType.legacy, WalletType.haven, MoneroSeedType.legacy),
    ];

    for (final (type, walletType, expected) in cases) {
      test("$type for $walletType sanitizes to $expected", () {
        expect(WalletRestoreFromSeedFormState.sanitizeSeedType(type, walletType), expected);
      });
    }
  });

  testWidgets("typing a Polyseed-only word shows no invalid span from the start",
      (tester) async {
    final languageChanges = <String>[];
    final formKey = await _pumpForm(
      tester,
      seedSettingsViewModel: _FakeSeedSettingsViewModel(MoneroSeedType.polyseed),
      languageChanges: languageChanges,
    );
    await tester.pump(Duration.zero);

    // The encoded language is set before the first build and synced to the
    // parent once mounted.
    expect(formKey.currentState!.language, "POLYSEED_English");
    expect(languageChanges, ["POLYSEED_English"]);

    await _enterSeedText(tester, "abandon");

    expect(formKey.currentState!.language, "POLYSEED_English");
    expect(_invalidSpans(tester), isEmpty);
  });

  testWidgets("pasting a Spanish Polyseed seed keeps the detected language", (tester) async {
    final seedSettingsViewModel = _FakeSeedSettingsViewModel(MoneroSeedType.legacy);
    final formKey = await _pumpForm(tester, seedSettingsViewModel: seedSettingsViewModel);
    await tester.pump(Duration.zero);
    expect(formKey.currentState!.language, "English");

    final spanishSeed = Polyseed.create().encode(
      PolyseedLang.getByEnglishName("Spanish"),
      PolyseedCoin.POLYSEED_MONERO,
    );
    await _enterSeedText(tester, spanishSeed);
    // Let the MobX reaction to the persisted type change run: it must not
    // reset the autodetected Spanish back to English.
    await tester.pump(Duration.zero);
    await tester.pump();

    expect(seedSettingsViewModel.moneroSeedType, MoneroSeedType.polyseed);
    expect(formKey.currentState!.language, "POLYSEED_Spanish");
    expect(_invalidSpans(tester), isEmpty);
  });
}
