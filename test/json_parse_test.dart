import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/utils/json_parse.dart';

void main() {
  group('jsonDouble', () {
    test('acepta int, double y String numérico', () {
      expect(jsonDouble(5), 5.0);
      expect(jsonDouble(2.5), 2.5);
      expect(jsonDouble('1234.5'), 1234.5);
    });

    test('nulo, inválido o tipo raro dan el fallback (0 por defecto)', () {
      expect(jsonDouble(null), 0.0);
      expect(jsonDouble('abc'), 0.0);
      expect(jsonDouble(true), 0.0);
      expect(jsonDouble(null, fallback: 7), 7.0);
    });
  });

  group('jsonInt', () {
    test('redondea decimales y lee Strings con decimales', () {
      expect(jsonInt(2.6), 3);
      expect(jsonInt('4'), 4);
      expect(jsonInt('4.6'), 5);
    });

    test('nulo o inválido dan el fallback', () {
      expect(jsonInt(null), 0);
      expect(jsonInt('x', fallback: 9), 9);
    });
  });

  group('jsonCantidad (cantidad de un ítem)', () {
    test('si falta o es inválida vale 1, como antes en ItemPedido', () {
      expect(jsonCantidad(null), 1);
      expect(jsonCantidad('abc'), 1);
      expect(jsonCantidad(3), 3);
      expect(jsonCantidad('2.0'), 2);
    });
  });
}
