import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vercy_motos/utils/currency_utils.dart';

/// Simula al usuario pegando/tecleando [texto] en un campo con
/// [MilesInputFormatter] y devuelve lo que queda en el campo.
String _teclear(String texto, {int decimalDigits = 2}) {
  final f = MilesInputFormatter(decimalDigits: decimalDigits);
  return f
      .formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(text: texto),
      )
      .text;
}

void main() {
  group('Montos opcionales (precios de venta 1 a 5, valor de nota)', () {
    test('el bug original: double.tryParse leía "1.500" como 1,5', () {
      expect(double.tryParse('1.500'), 1.5);
      expect(CurrencyUtils.parseDecimal('1.500'), 1500);
      // Con varios puntos, tryParse devolvía null y el precio se perdía.
      expect(double.tryParse('1.500.000'), isNull);
      expect(CurrencyUtils.parseDecimal('1.500.000'), 1500000);
    });

    test('parseDecimalOrNull: vacío es null, el resto se lee con miles', () {
      expect(CurrencyUtils.parseDecimalOrNull(''), isNull);
      expect(CurrencyUtils.parseDecimalOrNull('   '), isNull);
      expect(CurrencyUtils.parseDecimalOrNull('0'), 0.0);
      expect(CurrencyUtils.parseDecimalOrNull('25.000'), 25000);
      expect(CurrencyUtils.parseDecimalOrNull('1.500.000'), 1500000);
      expect(CurrencyUtils.parseDecimalOrNull('1.500.50'), 1500.5);
    });

    test('parseDecimalOrDefault: vacío usa el valor por defecto', () {
      expect(CurrencyUtils.parseDecimalOrDefault('', 99000), 99000);
      expect(CurrencyUtils.parseDecimalOrDefault('  ', 99000), 99000);
      expect(CurrencyUtils.parseDecimalOrDefault('1.500', 99000), 1500);
      expect(CurrencyUtils.parseDecimalOrDefault('0', 99000), 0);
    });

    test('formatForMilesInputOrEmpty: null queda vacío', () {
      expect(CurrencyUtils.formatForMilesInputOrEmpty(null), '');
    });

    test('lo precargado se lee de vuelta con el mismo valor', () {
      for (final v in [0.0, 0.5, 999.0, 1500.0, 1500.5, 25000.0, 1000000.0, 12345678.0]) {
        final texto = CurrencyUtils.formatForMilesInputOrEmpty(v);
        expect(CurrencyUtils.parseDecimalOrNull(texto), v, reason: 'valor $v -> "$texto"');
      }
    });

    test('precargar sin formatear (toString) era ambiguo: 1.234 se leería como 1234', () {
      // Por eso los campos precargan con formatForMilesInputOrEmpty.
      expect(CurrencyUtils.parseDecimal(1.234.toString()), 1234);
      expect(CurrencyUtils.parseDecimalOrNull(CurrencyUtils.formatForMilesInputOrEmpty(1.234)), 1.23);
    });
  });

  group('Lo que escribe el usuario con MilesInputFormatter(decimalDigits: 2)', () {
    test('un entero queda con puntos de miles y se lee completo', () {
      expect(_teclear('1500000'), '1.500.000');
      expect(CurrencyUtils.parseDecimal(_teclear('1500000')), 1500000);
    });

    test('un valor pegado con puntos de miles se conserva', () {
      expect(_teclear('1.500.000'), '1.500.000');
      expect(CurrencyUtils.parseDecimal(_teclear('1.500.000')), 1500000);
    });

    test('"1.500" son mil quinientos, no uno coma cinco', () {
      expect(_teclear('1.500'), '1.500');
      expect(CurrencyUtils.parseDecimal(_teclear('1.500')), 1500);
    });

    test('con decimales de verdad (hasta 2 dígitos tras el último punto)', () {
      expect(CurrencyUtils.parseDecimal(_teclear('1500.5')), 1500.5);
      expect(CurrencyUtils.parseDecimal(_teclear('1500.50')), 1500.5);
    });

    test('letras y símbolos se descartan', () {
      expect(_teclear('\$ 25a000'), '25.000');
    });

    test('campo vacío sigue vacío', () {
      expect(_teclear(''), '');
    });
  });

  group('Cupo de crédito y costo/precio del importador PDF', () {
    test('el cupo precargado se lee igual al guardar', () {
      for (final cupo in [0.0, 500000.0, 5000000.0, 12500000.0]) {
        final texto = CurrencyUtils.formatForMilesInputAuto(cupo);
        expect(CurrencyUtils.parseDecimal(texto), cupo, reason: '"$texto"');
      }
    });

    test('un cupo escrito a mano con puntos de miles no se pierde', () {
      // Antes: double.tryParse("5.000.000") = null -> el cupo quedaba en 0.
      expect(double.tryParse('5.000.000'), isNull);
      expect(CurrencyUtils.parseDecimal(_teclear('5000000')), 5000000);
      expect(CurrencyUtils.parseDecimal('5.000.000'), 5000000);
    });

    test('costo del PDF (con decimales) se precarga y se lee igual', () {
      for (final costo in [13460.0, 13460.5, 42500.0, 999.99, 1234567.89]) {
        final texto = CurrencyUtils.formatForMilesInputAuto(costo);
        expect(CurrencyUtils.parseDecimal(texto), costo, reason: '"$texto"');
      }
    });

    test('precio de venta nuevo: "1.500" ya no pasa como 1,5', () {
      // Validación del importador: el precio debe ser > 0 y razonable.
      final nuevoPrecio = CurrencyUtils.parseDecimalOrNull(_teclear('1.500'));
      expect(nuevoPrecio, 1500);
      // Vacío = no cambia el precio actual.
      expect(CurrencyUtils.parseDecimalOrNull(''), isNull);
    });

    test('sin precio escrito, el precio de venta cae al costo', () {
      expect(CurrencyUtils.parseDecimalOrDefault('', 13460), 13460);
      expect(CurrencyUtils.parseDecimalOrDefault(_teclear('18000'), 13460), 18000);
    });
  });
}
