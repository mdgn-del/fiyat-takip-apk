class SearchResult {
  final String source;
  final String title;
  final double? price;
  final String currency;
  final String url;
  final String? seller;

  const SearchResult({
    required this.source,
    required this.title,
    required this.price,
    required this.currency,
    required this.url,
    this.seller,
  });
}
