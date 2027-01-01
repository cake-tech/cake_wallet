import 'package:cw_monero/bip39_seed.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group("Exodus Style bip39", () {
    group("Test Wallet 1", () {
      final bip39Seed =
          'meadow tip best belt boss eyebrow control affair eternal piece very shiver';
      final expectedLegacySeed0 =
          "tasked eight afraid laboratory tail feline rift reinvest vane cafe bailed foggy dormant paper jigsaw king hazard suture king dapper dummy jolted dating dwindling king";
      final expectedLegacySeed1 =
          "palace pairing axes mohawk rekindle excess awful juvenile shipped talent nibs efficient dapper biggest swung fight pact innocent emerge issued titans affair nearby noises emerge";

      test("Get legacy Seed from bip39", () {
        final legacySeed = getLegacySeedFromBip39(bip39Seed);
        expect(legacySeed, expectedLegacySeed0);
      });

      test("Get legacy Seed from bip39 with account index", () {
        final legacySeed = getLegacySeedFromBip39(bip39Seed, accountIndex: 1);
        expect(legacySeed, expectedLegacySeed1);
      });
    });

    group("Test Wallet 2", () {
      final bip39Seed =
          "color ranch color remove subway public water embrace before begin liberty fault";
      final expectedLegacySeed0 =
          "somewhere problems gauze gigantic intended foxes upcoming saved waffle pipeline lurk bogeys empty wipeout abbey italics novelty tucks rafts elite lunar obnoxious awful bugs elite";
      final expectedLegacySeed1 =
          "playful toxic wildly eluded mesh fainted february mugged maps repent vigilant hitched seventh threaten clue fetches sample diet number alkaline future cottage tuition vegan alkaline";

      test("Get legacy Seed from bip39", () {
        final legacySeed = getLegacySeedFromBip39(bip39Seed);
        expect(legacySeed, expectedLegacySeed0);
      });

      test("Get legacy Seed from bip39 with account index", () {
        final legacySeed = getLegacySeedFromBip39(bip39Seed, accountIndex: 1);
        expect(legacySeed, expectedLegacySeed1);
      });
    });
  });

  // Trezor's own test vectors, the expected seeds encode the spend keys behind them:
  // https://github.com/trezor/trezor-firmware/blob/main/tests/device_tests/monero/test_getwatchkey.py
  group("Trezor Style bip39 (SLIP-0010)", () {
    final bip39Seed =
        "alcohol woman abuse must during monitor noble actual mixed trade anger aisle";
    final expectedLegacySeeds = [
      "washing beer ailments ruined sleepless ladder nodes avoid across knuckle fonts icon superior object dating tutor olive baffles null dodge dwarf worry cistern damp washing",
      "royal jamming hope anxiety kitchens betting aquarium tilt bulb puddle gown hectare diode five avoid agony pairing toxic domestic gecko itself tanks organs pram agony",
      "ongoing duties hiker pierce mirror budget addicted lofty fugitive plotting baptism whole waist error efficient espionage repent fuming ravine lending gopher puppy goggles goldfish goggles",
    ];

    for (var i = 0; i < expectedLegacySeeds.length; i++) {
      test("Get legacy Seed from bip39 for account $i", () {
        final legacySeed = getLegacySeedFromBip39Slip10(bip39Seed, accountIndex: i);
        expect(legacySeed, expectedLegacySeeds[i]);
      });
    }

    test("Get legacy Seed from bip39 with passphrase", () {
      final legacySeed = getLegacySeedFromBip39Slip10(bip39Seed, passphrase: "TREZOR");
      expect(legacySeed,
          "wounded aphid vortex merger laboratory tattoo fruit suddenly hounded argue ceiling asked addicted knapsack renting lymph dads shackles foggy gags buying palace orbit people lymph");
    });
  });

  group("Derivations of a bip39 seed", () {
    test("The primary address tells the derivations apart", () {
      final derivations = getBip39Derivations(
          "alcohol woman abuse must during monitor noble actual mixed trade anger aisle");

      expect(derivations.map((derivation) => derivation.derivationPath),
          [moneroBip39DerivationPath, moneroSlip10DerivationPath]);
      // Trezor's own test vector for m/44'/128'/0':
      // https://github.com/trezor/trezor-firmware/blob/main/tests/device_tests/monero/test_getaddress.py
      expect(derivations.last.address,
          "4Ahp23WfMrMFK3wYL2hLWQFGt87ZTeRkufS6JoQZu6MEFDokAQeGWmu9MA3GFq1yVLSJQbKJqVAn9F9DLYGpRzRAEXqAXKM");
    });

    test("The first derivation is the one Cake Wallet has always used", () {
      final derivations = getBip39Derivations(
          "color ranch color remove subway public water embrace before begin liberty fault");

      expect(derivations.first.address,
          "49MggvPosJugF8Zq7WAKbsSchz6vbyL6YiUxM4ryfGQDXphs6wiWiXLFWCSshnLPcceGTWUaKfWWMHQAAKESV3TQJVQsL9a");
    });
  });
}
