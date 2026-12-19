class PricePoint {
  final int? id;
  final int offerId;
  final double price;
  final String currency;
  final DateTime checkedAt;

  const PricePoint({
    this.id,
    required this.offerId,
    required this.price,
    required this.currency,
    required this.checkedAt,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'offer_id': offerId,
        'price': price,
        'currency': currency,
        'checked_at': checkedAt.toIso8601String(),
      };

  static PricePoint fromMap(Map<String, Object?> m) => PricePoint(
        id: m['id'] as int?,
        offerId: m['offer_id'] as int,
        price: (m['price'] as num).toDouble(),
        currency: (m['currency'] as String?) ?? 'TRY',
        checkedAt: DateTime.parse(m['checked_at'] as String),
      );
}
