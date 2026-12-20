import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/controllers/facturacion_controller.dart';
import 'package:vercy_motos/models/cliente.dart';
import 'package:vercy_motos/utils/currency_utils.dart';

void main() {
  const c = FacturacionController();

  group('validarPagoMixto', () {
    test('acepta una suma igual al total', () {
      expect(c.validarPagoMixto(suma: 100000, total: 100000), isNull);
    });

    test('acepta una diferencia de hasta \$10 por redondeo', () {
      expect(c.validarPagoMixto(suma: 99990, total: 100000), isNull);
      expect(c.validarPagoMixto(suma: 100010, total: 100000), isNull);
    });

    test('avisa cuánto falta si la suma no alcanza', () {
      expect(
        c.validarPagoMixto(suma: 80000, total: 100000),
        'El pago mixto no alcanza el total a pagar. Faltan ${CurrencyUtils.format(20000)}.',
      );
    });

    test('avisa cuánto sobra si la suma se pasa', () {
      expect(
        c.validarPagoMixto(suma: 105000, total: 100000),
        'El pago mixto supera el total a pagar. Sobran ${CurrencyUtils.format(5000)}.',
      );
    });
  });

  group('montosPorMetodo', () {
    test('un método simple lleva todo el total y el resto queda en 0', () {
      final montos = c.montosPorMetodo(metodo: 'nequi', total: 50000);
      expect(montos['nequi'], 50000);
      expect(montos.keys, FacturacionController.metodosConMonto);
      expect(
        montos.entries.where((e) => e.key != 'nequi').every((e) => e.value == 0),
        isTrue,
      );
    });

    test('datáfono lleva el total cuando es el método elegido', () {
      final montos = c.montosPorMetodo(metodo: 'datafono', total: 30000);
      expect(montos['datafono'], 30000);
      expect(montos['efectivo'], 0);
    });

    test('pago mixto toma lo que escribió el cajero en cada campo', () {
      final montos = c.montosPorMetodo(
        metodo: 'multiple',
        total: 100000,
        montosMixtos: {'efectivo': 40000, 'transferencia': 60000},
      );
      expect(montos['efectivo'], 40000);
      expect(montos['transferencia'], 60000);
      expect(montos['tarjeta'], 0);
    });

    test('pago mixto nunca le pone monto al datáfono', () {
      final montos = c.montosPorMetodo(
        metodo: 'multiple',
        total: 100000,
        montosMixtos: {'datafono': 100000},
      );
      expect(montos['datafono'], 0);
    });

    test('los montos mixtos se ignoran si el método no es mixto', () {
      final montos = c.montosPorMetodo(
        metodo: 'efectivo',
        total: 70000,
        montosMixtos: {'transferencia': 70000},
      );
      expect(montos['efectivo'], 70000);
      expect(montos['transferencia'], 0);
    });

    test('un método desconocido deja todo en 0', () {
      final montos = c.montosPorMetodo(metodo: 'cheque', total: 70000);
      expect(montos.values.every((v) => v == 0), isTrue);
    });
  });

  group('desglosePagosParciales', () {
    test('solo incluye formas de pago con monto, en el orden de la factura', () {
      final desglose = c.desglosePagosParciales({
        'transferencia': 60000,
        'efectivo': 40000,
        'tarjeta': 0,
        'bold': 5000,
      });
      expect(desglose, [
        {'formaPago': 'Efectivo', 'monto': 40000},
        {'formaPago': 'Transferencia', 'monto': 60000},
        {'formaPago': 'Bold', 'monto': 5000},
      ]);
    });

    test('sin montos devuelve una lista vacía', () {
      expect(c.desglosePagosParciales(const {}), isEmpty);
    });
  });

  group('datos del cliente', () {
    test('NIT con dígito de verificación', () {
      final cliente = Cliente(
        tipoPersona: 'Persona jurídica',
        tipoIdentificacion: 'NIT',
        numeroIdentificacion: '900123456',
        digitoVerificacion: '7',
        razonSocial: 'Repuestos SAS',
      );
      expect(c.nitCliente(cliente), 'NIT 900123456-7');
    });

    test('cédula sin dígito de verificación', () {
      final cliente = Cliente(
        tipoPersona: 'Persona natural',
        tipoIdentificacion: 'CC',
        numeroIdentificacion: '1020304050',
        nombres: 'Ana',
        apellidos: 'Pérez',
        ciudad: 'Medellín',
      );
      final datos = c.datosAdicionalesCliente(cliente);
      expect(datos['clienteNombreCompleto'], 'Ana Pérez');
      expect(datos['clienteNit'], 'CC 1020304050');
      expect(datos['clienteCiudad'], 'Medellín');
      expect(datos['clienteTipoId'], 'CC');
    });
  });
}
