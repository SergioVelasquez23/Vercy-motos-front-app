import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/models/cotizacion.dart';
import 'package:vercy_motos/models/item_cotizacion.dart';
import 'package:vercy_motos/models/item_pedido.dart';
import 'package:vercy_motos/utils/facturacion_calculos.dart';

void main() {
  test('el IVA de la línea se calcula sobre el precio con descuento', () {
    final item = ItemCotizacion(
      productoId: 'p1',
      cantidad: 2,
      precioUnitario: 50000,
      porcentajeImpuesto: 19,
      porcentajeDescuento: 10,
    )..recalcularMontos();

    expect(item.valorDescuento, 10000);
    expect(item.valorImpuesto, closeTo(17100, 0.001)); // 19 % de 90.000
  });

  test('cotización y factura dan el mismo total con los mismos datos', () {
    final cotizacion = Cotizacion(
      clienteId: 'c1',
      items: [
        ItemCotizacion(
          productoId: 'p1',
          cantidad: 1,
          precioUnitario: 100000,
          porcentajeImpuesto: 19,
          porcentajeDescuento: 5,
        ),
      ],
      retencion: 2,
      reteIVA: 15,
      reteICA: 0.5,
      descuentoGeneral: 3000,
    )..calcularTotales();

    final factura = calcularTotalesFactura(
      items: const [
        ItemPedido(
          productoId: 'p1',
          cantidad: 1,
          precioUnitario: 100000,
          valorDescuento: 5000,
          valorImpuesto: 18050, // 19 % de 95.000
        ),
      ],
      retencionPct: 2,
      reteIVAPct: 15,
      reteICAPct: 0.5,
      dctoGeneral: 3000,
    );

    expect(cotizacion.totalFinal, factura.total);
    expect(cotizacion.totalRetenciones, factura.totalRetenciones);
  });

  test('descuento general en porcentaje se convierte a pesos sobre el subtotal', () {
    final cotizacion = Cotizacion(
      clienteId: 'c1',
      items: [ItemCotizacion(productoId: 'p1', precioUnitario: 100000)],
      tipoDescuentoGeneral: 'Porcentaje',
      descuentoGeneral: 10,
    )..calcularTotales();

    expect(cotizacion.totalDescuentos, 10000);
    expect(cotizacion.totalFinal, 90000);
  });
}
