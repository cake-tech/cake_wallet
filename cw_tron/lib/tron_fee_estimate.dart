class TronFeeEstimate {
  const TronFeeEstimate({
    required this.feeLimit,
    required this.estimatedBurn,
    required this.energyToBurn,
    required this.burnWhenRenting,
  });

  const TronFeeEstimate.zero()
      : feeLimit = 0,
        estimatedBurn = 0,
        energyToBurn = 0,
        burnWhenRenting = 0;

  factory TronFeeEstimate.calculate({
    required int energyUsed,
    required int availableEnergy,
    required int energyPrice,
    required int bandwidthUsed,
    required bool isBandwidthBurned,
    required int bandwidthPrice,
    required int availableBandwidth,
    int memoFee = 0,
  }) {
    final energyToBurn = energyUsed > availableEnergy ? energyUsed - availableEnergy : 0;
    final bandwidthToBurn = isBandwidthBurned ? bandwidthUsed : 0;

    final isPaymentFree = availableBandwidth >= _rentalPaymentBandwidth;
    final bandwidthLeft =
        isPaymentFree ? availableBandwidth - _rentalPaymentBandwidth : availableBandwidth;
    final paymentBandwidthToBurn = isPaymentFree ? 0 : _rentalPaymentBandwidth;
    final sendBandwidthToBurn = bandwidthLeft >= bandwidthUsed ? 0 : bandwidthUsed;

    return TronFeeEstimate(
      feeLimit: energyUsed * energyPrice * 120 ~/ 100, // the 20% covers any dynamic energy increase that can happen
      estimatedBurn: energyToBurn * energyPrice + bandwidthToBurn * bandwidthPrice + memoFee,
      energyToBurn: energyToBurn,
      burnWhenRenting:
          (paymentBandwidthToBurn + sendBandwidthToBurn) * bandwidthPrice + memoFee,
    );
  }

  // A TRX transfer takes 272 to 274 bytes, depending on the amount.
  static const _rentalPaymentBandwidth = 275;

  final int feeLimit;
  final int estimatedBurn;
  final int energyToBurn;
  final int burnWhenRenting;
}
