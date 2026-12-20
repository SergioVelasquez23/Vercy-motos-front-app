/// Lectura tolerante de números que llegan del backend en JSON.
///
/// El backend a veces manda números como int, a veces como double y a veces
/// como String. Usar estas funciones en los `fromJson` en vez de crear un
/// `_parseToDouble` / `_parseToInt` local en cada modelo.
library;

/// num o String numérico → double. Nulo o inválido → [fallback].
double jsonDouble(dynamic value, {double fallback = 0.0}) {
  if (value == null) return fallback;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

/// num o String numérico → int (redondeando decimales). Nulo o inválido → [fallback].
int jsonInt(dynamic value, {int fallback = 0}) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is String) {
    return int.tryParse(value) ?? double.tryParse(value)?.round() ?? fallback;
  }
  return fallback;
}

/// Cantidad de un ítem: como [jsonInt], pero si falta o es inválida vale 1.
int jsonCantidad(dynamic value) => jsonInt(value, fallback: 1);
