// Cálculos puros de líneas de factura: subtotal, descuento e IVA.
//
// Antes de esta extracción, facturacion_screen.dart reimplementaba esta
// misma aritmética (con variaciones menores) en al menos 6 lugares
// distintos (_calcularValorTotal, _agregarItem, _recalcularItemDesdeTotal,
// la precarga de pedido de asesor y la edición de borrador) — ver
// docs/AUDITORIA_SIN_FILTROS_V2.md punto 6. Un cambio en la fórmula (ej. el
// redondeo, o cómo se interpreta un descuento en valor vs. porcentaje) tenía
// que replicarse a mano en cada copia.

import '../models/linea_venta.dart';

/// Resultado de aplicar descuento + IVA sobre cantidad × precio unitario.
class CalculoItemFactura {
  final double subtotal;
  final double valorDescuento;
  final double porcentajeDescuento;
  final double valorImpuesto;
  final double total;

  const CalculoItemFactura({
    required this.subtotal,
    required this.valorDescuento,
    required this.porcentajeDescuento,
    required this.valorImpuesto,
    required this.total,
  });
}

/// Extrae el precio neto (sin IVA) de un precio que ya trae el IVA incluido.
/// Se usa para pedidos de asesor/vendedor, donde el precio guardado es
/// siempre el precio final que paga el cliente.
///
/// `porcentajeImpuesto` fuera de (0, 100) no se considera una tasa de IVA
/// válida y se devuelve el precio tal cual (mismo criterio defensivo que ya
/// usaban los sitios que se unificaron aquí).
double extraerPrecioBaseDeGravado(double precioConIva, double porcentajeImpuesto) {
  if (porcentajeImpuesto <= 0 || porcentajeImpuesto >= 100) return precioConIva;
  return precioConIva / (1 + porcentajeImpuesto / 100);
}

/// Calcula subtotal, descuento, IVA y total de una línea de factura a partir
/// de cantidad, precio unitario NETO (sin IVA) y lo ingresado por el cajero.
///
/// [descuentoIngresado] es un valor en pesos si [descuentoEsPorcentaje] es
/// `false`; si es `true` (default), es un porcentaje aplicado sobre el
/// subtotal.
CalculoItemFactura calcularItemFactura({
  required double cantidad,
  required double precioUnitario,
  required double porcentajeImpuesto,
  required double descuentoIngresado,
  bool descuentoEsPorcentaje = true,
}) {
  final subtotal = cantidad * precioUnitario;

  final double valorDescuento;
  final double porcentajeDescuento;
  if (descuentoEsPorcentaje) {
    valorDescuento = subtotal * (descuentoIngresado / 100);
    porcentajeDescuento = descuentoIngresado;
  } else {
    valorDescuento = descuentoIngresado;
    porcentajeDescuento = subtotal > 0 ? (descuentoIngresado / subtotal) * 100 : 0;
  }

  final baseGravable = subtotal - valorDescuento;
  final valorImpuesto = porcentajeImpuesto > 0 && porcentajeImpuesto < 100
      ? baseGravable * (porcentajeImpuesto / 100)
      : 0.0;
  final total = baseGravable + valorImpuesto;

  return CalculoItemFactura(
    subtotal: subtotal,
    valorDescuento: valorDescuento,
    porcentajeDescuento: porcentajeDescuento,
    valorImpuesto: valorImpuesto,
    total: total,
  );
}

/// Precio base e impuesto reconstruidos a partir de un total editado a mano.
class RecalculoDesdeTotal {
  final double precioUnitario;
  final double valorDescuento;
  final double valorImpuesto;

  const RecalculoDesdeTotal({
    required this.precioUnitario,
    required this.valorDescuento,
    required this.valorImpuesto,
  });
}

/// Reconstruye precio base e impuesto a partir de un TOTAL editado
/// manualmente, manteniendo fijos cantidad, %impuesto y %descuento:
///   total = subtotalBase × (1 - %dcto/100) × (1 + %iva/100)
///   subtotalBase = total / [(1 - %dcto/100) × (1 + %iva/100)]
RecalculoDesdeTotal recalcularBaseDesdeTotal({
  required double nuevoTotal,
  required double cantidad,
  required double porcentajeImpuesto,
  required double porcentajeDescuento,
}) {
  final factorDescuento = 1 - (porcentajeDescuento / 100);
  final factorImpuesto = 1 + (porcentajeImpuesto / 100);
  final denominador = factorDescuento * factorImpuesto;

  final nuevoSubtotalBase = denominador > 0 ? nuevoTotal / denominador : nuevoTotal;
  final nuevoPrecioUnitario =
      cantidad > 0 ? nuevoSubtotalBase / cantidad : nuevoSubtotalBase;
  final nuevoValorDescuento = nuevoSubtotalBase * (porcentajeDescuento / 100);
  final baseGravable = nuevoSubtotalBase - nuevoValorDescuento;
  final nuevoValorImpuesto = baseGravable * (porcentajeImpuesto / 100);

  return RecalculoDesdeTotal(
    precioUnitario: nuevoPrecioUnitario,
    valorDescuento: nuevoValorDescuento,
    valorImpuesto: nuevoValorImpuesto,
  );
}

/// Totales de un documento de venta (factura, POS, deuda, cotización).
class TotalesFactura {
  /// Suma de cantidad × precio, sin impuestos ni descuentos.
  final double subtotal;
  final double descuentoProductos;
  final double descuentoGeneral;
  final double totalDescuentos;

  /// Subtotal menos descuentos: base de la retención en la fuente y del
  /// reteICA.
  final double baseGravable;
  final double totalImpuestos;
  final double retencionValor;
  final double reteIVAValor;
  final double reteICAValor;

  /// Base gravable + IVA - retenciones: lo que se cobra.
  final double total;

  const TotalesFactura({
    required this.subtotal,
    required this.descuentoProductos,
    required this.descuentoGeneral,
    required this.totalDescuentos,
    required this.baseGravable,
    required this.totalImpuestos,
    required this.retencionValor,
    required this.reteIVAValor,
    required this.reteICAValor,
    required this.total,
  });

  double get totalRetenciones => retencionValor + reteIVAValor + reteICAValor;
}

/// Redondea a centavos para quitar la basura de punto flotante
/// (220000.00050000002). Igual que el backend.
double redondearCentavos(double valor) => (valor * 100).roundToDouble() / 100;

/// La única fórmula de totales de venta del front. Es la misma de
/// `CalculadoraTotalesVenta` en el backend; si cambias una, cambia la otra y
/// los casos de `test/facturacion_calculos_test.dart`, que repiten los del
/// backend (`CalculadoraTotalesVentaTest`).
///
/// - Descuentos = descuentos de línea + descuento general (en pesos).
/// - Base gravable = subtotal - descuentos (nunca negativa).
/// - Retención en la fuente y reteICA: % sobre la base gravable.
/// - ReteIVA: % sobre el IVA.
/// - Total = base gravable + IVA - retenciones (nunca negativo).
///
/// [totalImpuestos] es la suma del IVA de las líneas, que ya se calcula sobre
/// el precio con el descuento de línea (ver [calcularItemFactura]). El AIU no
/// forma parte del total: ni el backend ni la DIAN lo usan.
TotalesFactura calcularTotalesVenta({
  required double subtotal,
  required double totalImpuestos,
  double descuentoProductos = 0,
  double descuentoGeneral = 0,
  double retencionPct = 0,
  double reteIVAPct = 0,
  double reteICAPct = 0,
}) {
  final totalDescuentos = descuentoProductos + descuentoGeneral;
  final baseGravable = subtotal - totalDescuentos > 0 ? subtotal - totalDescuentos : 0.0;
  // Cada retención se redondea antes de restarla, para que el total cuadre
  // al centavo con las filas que se imprimen.
  final retencionValor = redondearCentavos(baseGravable * retencionPct / 100);
  final reteIVAValor = redondearCentavos(totalImpuestos * reteIVAPct / 100);
  final reteICAValor = redondearCentavos(baseGravable * reteICAPct / 100);
  final total = baseGravable + totalImpuestos - retencionValor - reteIVAValor - reteICAValor;

  return TotalesFactura(
    subtotal: subtotal,
    descuentoProductos: descuentoProductos,
    descuentoGeneral: descuentoGeneral,
    totalDescuentos: totalDescuentos,
    baseGravable: baseGravable,
    totalImpuestos: totalImpuestos,
    retencionValor: retencionValor,
    reteIVAValor: reteIVAValor,
    reteICAValor: reteICAValor,
    total: total > 0 ? redondearCentavos(total) : 0.0,
  );
}

/// [calcularTotalesVenta] a partir de las líneas de un pedido, factura o
/// cotización.
TotalesFactura calcularTotalesFactura({
  required Iterable<LineaVenta> items,
  double retencionPct = 0,
  double reteIVAPct = 0,
  double reteICAPct = 0,
  double dctoGeneral = 0,
}) {
  var subtotal = 0.0;
  var totalImpuestos = 0.0;
  var descuentoProductos = 0.0;
  for (final item in items) {
    subtotal += item.subtotal;
    totalImpuestos += item.valorImpuesto;
    descuentoProductos += item.valorDescuento;
  }
  return calcularTotalesVenta(
    subtotal: subtotal,
    totalImpuestos: totalImpuestos,
    descuentoProductos: descuentoProductos,
    descuentoGeneral: dctoGeneral,
    retencionPct: retencionPct,
    reteIVAPct: reteIVAPct,
    reteICAPct: reteICAPct,
  );
}

/// Valor del AIU que se guarda con el pedido. Es informativo: no suma al
/// total (ver [calcularTotalesVenta]).
double valorAiuInformativo(double subtotal, double aiuPct) => subtotal * aiuPct / 100;
