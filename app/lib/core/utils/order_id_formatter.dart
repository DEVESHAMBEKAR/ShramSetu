/// Formats raw database booking UUIDs / mock booking IDs into a unified,
/// human-readable ShramSetu Order ID (`SS-ORD-XXXXXX`).
class OrderIdFormatter {
  const OrderIdFormatter._();

  static const String prefix = 'SS-ORD';

  /// Returns a canonical formatted order code such as `SS-ORD-649281`.
  /// Deterministic for any input string so Customer, Worker, Admin, Payments,
  /// Invoices, and Lifecycle notifications always reference the exact same ID.
  static String format(String? rawId) {
    final trimmed = rawId?.trim() ?? '';
    if (trimmed.isEmpty) {
      return '$prefix-000000';
    }

    final upper = trimmed.toUpperCase();
    if (RegExp(r'^SS-ORD-[A-Z0-9]{6,}$').hasMatch(upper)) {
      return upper;
    }

    // Preserve short sequential mock IDs like `BK-101` or pure numeric IDs
    final simpleMatch = RegExp(r'^(?:BK[-_]?)?(\d{1,6})$').firstMatch(upper);
    if (simpleMatch != null) {
      final padded = simpleMatch.group(1)!.padLeft(6, '0');
      return '$prefix-$padded';
    }

    // FNV-1a 32-bit deterministic hash mapped to 100000..999999 for UUIDs
    int hash = 0x811c9dc5;
    for (final unit in trimmed.toLowerCase().codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    final serial = (hash % 900000) + 100000;
    return '$prefix-$serial';
  }

  /// Convenience `#SS-ORD-XXXXXX` display format.
  static String display(String? rawId) => '#${format(rawId)}';
}
