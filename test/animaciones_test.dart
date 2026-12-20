import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/widgets/common/animaciones.dart';

/// Los widgets de animacion compartidos: terminan donde deben, no dejan nada animando y
/// respetan «reducir movimiento».
void main() {
  Widget montar(Widget hijo, {bool reducir = false}) => MediaQuery(
        data: MediaQueryData(size: const Size(800, 600), disableAnimations: reducir),
        child: Directionality(textDirection: TextDirection.ltr, child: Center(child: hijo)),
      );

  double opacidadDe(WidgetTester tester, Finder f) => tester
      .widget<Opacity>(find.ancestor(of: f, matching: find.byType(Opacity)).first)
      .opacity;

  group('EntradaSuave', () {
    testWidgets('arranca invisible y termina visible en su sitio', (tester) async {
      await tester.pumpWidget(montar(const EntradaSuave(indice: 2, child: Text('hola'))));
      expect(opacidadDe(tester, find.text('hola')), 0);

      await tester.pumpAndSettle();
      expect(opacidadDe(tester, find.text('hola')), 1);
      final t = tester.widget<Transform>(
        find.ancestor(of: find.text('hola'), matching: find.byType(Transform)).first,
      );
      expect(t.transform.getTranslation().y, 0);
    });

    testWidgets('con reducir movimiento aparece directamente', (tester) async {
      await tester.pumpWidget(
        montar(const EntradaSuave(indice: 3, child: Text('hola')), reducir: true),
      );
      await tester.pump();
      expect(opacidadDe(tester, find.text('hola')), 1);
    });

    testWidgets('desmontarlo antes de que entre no deja temporizadores vivos', (tester) async {
      await tester.pumpWidget(montar(const EntradaSuave(indice: 5, child: Text('hola'))));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('Sacudida vuelve exactamente a su sitio', (tester) async {
    await tester.pumpWidget(montar(const Sacudida(disparador: 'error', child: Text('x'))));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    final t = tester.widget<Transform>(
      find.ancestor(of: find.text('x'), matching: find.byType(Transform)).first,
    );
    expect(t.transform.getTranslation().x, 0);
  });

  testWidgets('NumeroAnimado cuenta hasta el valor y luego al nuevo valor', (tester) async {
    await tester.pumpWidget(montar(NumeroAnimado(valor: 75, formato: (n) => '$n%')));
    expect(find.text('0%'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('75%'), findsOneWidget);

    await tester.pumpWidget(montar(NumeroAnimado(valor: 40, formato: (n) => '$n%')));
    await tester.pumpAndSettle();
    expect(find.text('40%'), findsOneWidget);
  });

  testWidgets('NumeroAnimado con reducir movimiento muestra el valor al instante', (tester) async {
    await tester.pumpWidget(
      montar(NumeroAnimado(valor: 75, formato: (n) => '$n%'), reducir: true),
    );
    await tester.pump();
    expect(find.text('75%'), findsOneWidget);
  });
}
