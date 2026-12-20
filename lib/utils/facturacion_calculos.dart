// Cálculos puros de líneas de factura: subtotal, descuento e IVA.
//
// Antes de esta extracción, facturacion_screen.dart reimplementaba esta
// misma aritmética (con variaciones menores) en al menos 6 lugares
// distintos (_calcularValorTotal, _agregarItem, _recalcularItemDesdeTotal,
// la precarga de pedido de asesor y la edición de borrador) — ver
// docs/AUDITORIA_SIN_FILTROS_V2.md punto 6. Un cambio en la fórmula (ej. el
// redondeo, o cómo se interpreta un descuento en valor vs. porcentaje) tenía
// que replicarse a mano en cada copia.

import '../models/item_pedido_unified.dart';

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

/// Totales de una factura completa: suma de líneas, retenciones, AIU y
/// descuento general.
class TotalesFactura {
  final double subtotal;
  final double totalImpuestos;
  final double totalDescuentos;
  final double retencionValor;
  final double reteIVAValor;
  final double reteICAValor;
  final double aiuValor;
  final double total;

  const TotalesFactura({
    required this.subtotal,
    required this.totalImpuestos,
    required this.totalDescuentos,
    required this.retencionValor,
    required this.reteIVAValor,
    required this.reteICAValor,
    required this.aiuValor,
    required this.total,
  });

  double get totalRetenciones => retencionValor + reteIVAValor + reteICAValor;
}

/// Totales de la factura tal como los muestra la pantalla de facturación.
///
/// Antes estaba copiado en `_guardarYPagar`, `_mostrarVistaPreviaFactura`,
/// `_calcularTotalParaIndicadorMixto` y `TotalesSection`. Las retenciones,
/// el reteIVA y el AIU se calculan sobre el subtotal sin descuentos; el
/// [dctoGeneral] es un valor en pesos.
///
/// Ojo: el backend (`PedidoCalculosService.calcularPedido`) usa otra fórmula
/// para las retenciones (sobre la base gravable, y el reteIVA sobre el IVA)
/// y no suma AIU; solo la aplica al cancelar productos. No cambiar una sin
/// decidir antes cuál es la correcta.
TotalesFactura calcularTotalesFactura({
  required Iterable<ItemPedidoUnified> items,
  double retencionPct = 0,
  double reteIVAPct = 0,
  double reteICAPct = 0,
  double aiuPct = 0,
  double dctoGeneral = 0,
}) {
  var subtotal = 0.0;
  var totalImpuestos = 0.0;
  var totalDctoProductos = 0.0;
  for (final item in items) {
    subtotal += item.subtotal;
    totalImpuestos += item.valorImpuesto;
    totalDctoProductos += item.valorDescuento;
  }

  final retencionValor = subtotal * (retencionPct / 100);
  final reteIVAValor = subtotal * (reteIVAPct / 100);
  final reteICAValor = subtotal * (reteICAPct / 100);
  final aiuValor = subtotal * (aiuPct / 100);
  final totalDescuentos = dctoGeneral + totalDctoProductos;
  final totalRetenciones = retencionValor + reteIVAValor + reteICAValor;

  return TotalesFactura(
    subtotal: subtotal,
    totalImpuestos: totalImpuestos,
    totalDescuentos: totalDescuentos,
    retencionValor: retencionValor,
    reteIVAValor: reteIVAValor,
    reteICAValor: reteICAValor,
    aiuValor: aiuValor,
    total: subtotal + totalImpuestos + aiuValor - totalDescuentos - totalRetenciones,
  );
}
