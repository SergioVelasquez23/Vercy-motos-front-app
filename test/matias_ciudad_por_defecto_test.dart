import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/services/matias_service.dart';

/// Pedido mínimo: `buildCustomerFromPedido` solo lee `datosAdicionales` y `cliente`.
class _PedidoFalso {
  final Map<String, dynamic>? datosAdicionales;
  final String? cliente;
  _PedidoFalso({this.datosAdicionales, this.cliente});
}

void main() {
  // Regresión: el cliente del POS electrónico salía con city_id 836, que en el catálogo de Matías es Dosquebradas.
  test('la ciudad por defecto es Manizales (319), no Dosquebradas (836)', () {
    expect(kMatiasCiudadPorDefecto, '319');
    expect(kMatiasCiudadPorDefecto, isNot('836'));
  });

  test('consumidor final: city_id es el de Manizales', () {
    final customer = MatiasService.buildCustomerFromPedido(_PedidoFalso(cliente: 'CONSUMIDOR FINAL'));
    expect(customer['city_id'], '319');
  });

  test('cliente real sin ciudad conocida en el front: city_id es el de Manizales', () {
    final customer = MatiasService.buildCustomerFromPedido(_PedidoFalso(
      cliente: 'Maria Lopez',
      datosAdicionales: {'clienteNombreCompleto': 'Maria Lopez', 'clienteNit': '900123456'},
    ));
    expect(customer['city_id'], '319');
    expect(customer['company_name'], 'Maria Lopez');
  });
}
