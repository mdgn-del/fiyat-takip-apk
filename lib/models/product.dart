class Product {
  final int? id;
  final String name;
  final double? targetPrice;
  final bool active;
  final DateTime createdAt;

  const Product({
    this.id,
    required this.name,
    this.targetPrice,
    required this.active,
    required this.createdAt,
  });

  Product copyWith({int? id, String? name, double? targetPrice, bool? active, DateTime? createdAt}) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      targetPrice: targetPrice ?? this.targetPrice,
      active: active ?? this.active,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'target_price': targetPrice,
        'active': active ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
      };

  static Product fromMap(Map<String, Object?> m) => Product(
        id: m['id'] as int?,
        name: m['name'] as String,
        targetPrice: (m['target_price'] as num?)?.toDouble(),
        active: (m['active'] as int) == 1,
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}
