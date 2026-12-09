import 'package:cake_wallet/view_model/transaction_details_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('rbfRecommendedFeeRate', () {
    test('rounds the old rate up before adding one', () {
      // 421 sats at 141 vB is 2.99 sat/vB, so 3 would add only 2 sats.
      expect(rbfRecommendedFeeRate(currentFee: 421, vsize: 141, priorityRate: 1), 4);
    });

    test('an exact old rate goes one above', () {
      expect(rbfRecommendedFeeRate(currentFee: 141, vsize: 141, priorityRate: 1), 2);
    });

    test('uses the priority rate when it is higher', () {
      expect(rbfRecommendedFeeRate(currentFee: 141, vsize: 141, priorityRate: 10), 10);
    });
  });
}
