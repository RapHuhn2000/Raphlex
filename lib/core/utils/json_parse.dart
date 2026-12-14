/// Tolerante Konverter für Xtream-JSON.
///
/// Xtream-Server liefern Zahlen mal als `int`, mal als `"123"`, mal als `""`
/// oder `null`. Diese Helfer normalisieren alles ohne Exceptions.
library;

int? asInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is bool) return value ? 1 : 0;
  final s = value.toString().trim();
  if (s.isEmpty) return null;
  return int.tryParse(s) ?? double.tryParse(s)?.round();
}

double? asDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  final s = value.toString().trim().replaceAll(',', '.');
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

String? asString(Object? value) {
  if (value == null) return null;
  final s = value.toString().trim();
  return s.isEmpty || s == 'null' ? null : s;
}

bool asBool(Object? value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  final s = value.toString().trim().toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

/// Unix-Sekunden (String/Int) -> UTC-DateTime.
DateTime? asUnixDate(Object? value) {
  final seconds = asInt(value);
  if (seconds == null || seconds <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

List<Object?> asList(Object? value) {
  if (value is List) return value;
  if (value is Map) return value.values.toList();
  return const [];
}

Map<String, Object?> asMap(Object? value) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

List<String> asStringList(Object? value) {
  if (value is List) {
    return value.map(asString).whereType<String>().toList();
  }
  final s = asString(value);
  if (s == null) return const [];
  return [s];
}
