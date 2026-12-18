import 'package:cw_core/get_height_by_date_btc.dart';
import 'package:cw_core/utils/checkpoint_height_table.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const table = CheckpointHeightTable([
    HeightCheckpoint(1000, 100),
    HeightCheckpoint(2000, 200),
    HeightCheckpoint(3000, 300),
  ]);

  DateTime utcSeconds(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

  group('CheckpointHeightTable', () {
    test('returns 1 for a time before or on the first checkpoint', () {
      expect(table.getBlockHeightByTime(utcSeconds(10)), 1);
      expect(table.getBlockHeightByTime(utcSeconds(1000)), 1);
    });

    test('returns the checkpoint height exactly on a later checkpoint', () {
      expect(table.getBlockHeightByTime(utcSeconds(2000)), 200);
    });

    test('interpolates between checkpoints', () {
      expect(table.getBlockHeightByTime(utcSeconds(1500)), 150);
      expect(table.getBlockHeightByTime(utcSeconds(2250)), 225);
    });

    test('extrapolates past the last checkpoint with the last block time', () {
      expect(table.getBlockHeightByTime(utcSeconds(3500)), 350);
    });

    test('maps heights back to times', () {
      expect(table.getTimeByBlockHeight(1), utcSeconds(1000));
      expect(table.getTimeByBlockHeight(200), utcSeconds(2000));
      expect(table.getTimeByBlockHeight(150), utcSeconds(1500));
      expect(table.getTimeByBlockHeight(350), utcSeconds(3500));
    });

    test('an empty table yields 0 and the epoch', () {
      const empty = CheckpointHeightTable([]);

      expect(empty.getBlockHeightByTime(utcSeconds(5)), 0);
      expect(empty.getTimeByBlockHeight(5), utcSeconds(0));
    });
  });

  group('BitcoinHeight', () {
    test('height 840000 maps to its checkpoint time and back', () {
      expect(BitcoinHeight.getTimeByBlockHeight(840000), utcSeconds(1713571767));
      expect(BitcoinHeight.getBlockHeightByTime(utcSeconds(1713571767)), 840000);
    });

    test('covers dates before 2023', () {
      final height = BitcoinHeight.getBlockHeightByTime(DateTime.utc(2015, 1, 1));

      expect(height, greaterThan(0));
      expect(height, lessThan(400000));
    });

    test('extrapolates past 970000', () {
      expect(
        BitcoinHeight.getBlockHeightByTime(utcSeconds(1791197130 + 6000)),
        greaterThan(970000),
      );
    });
  });
}
