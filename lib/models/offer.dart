class Offer {
  final int? id;
  final int productId;
  final String source; // trendyol, hepsiburada, n11, amazon, pazarama
  final String title;
  final String url;
  final String? seller;
  final bool active;
  final double? lastPrice;
  final String currency;
  final DateTime? lastCheckedAt;

  const Offer({
    this.id,
    required this.productId,
    required this.source,
    required this.title,
    required this.url,
    this.seller,
    required this.active,
    this.lastPrice,
    this.currency = 'TRY',
    this.lastCheckedAt,
  });

  Offer copyWith({
    int? id,
    int? productId,
    String? source,
    String? title,
    String? url,
    String? seller,
    bool? active,
    double? lastPrice,
    String? currency,
    DateTime? lastCheckedAt,
  }) {
    return Offer(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      source: source ?? this.source,
      title: title ?? this.title,
      url: url ?? this.url,
      seller: seller ?? this.seller,
      active: active ?? this.active,
      lastPrice: lastPrice ?? this.lastPrice,
      currency: currency ?? this.currency,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'product_id': productId,
        'source': source,
        'title': title,
        'url': url,
        'seller': seller,
        'active': active ? 1 : 0,
        'last_price': lastPrice,
        'currency': currency,
        'last_checked_at': lastCheckedAt?.toIso8601String(),
      };

  static Offer fromMap(Map<String, Object?> m) => Offer(
        id: m['id'] as int?,
        productId: m['product_id'] as int,
        source: m['source'] as String,
        title: m['title'] as String,
        url: m['url'] as String,
        seller: m['seller'] as String?,
        active: (m['active'] as int) == 1,
        lastPrice: (m['last_price'] as num?)?.toDouble(),
        currency: (m['currency'] as String?) ?? 'TRY',
        lastCheckedAt: m['last_checked_at'] == null ? null : DateTime.parse(m['last_checked_at'] as String),
      );
}
