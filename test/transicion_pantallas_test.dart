import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/theme/app_theme.dart';

/// La transicion entre pantallas de toda la app (TransicionFadeThrough, en el tema).
void main() {
  final ruta = PageRouteBuilder<void>(pageBuilder: (_, __, ___) => const SizedBox());

  Widget montar({
    required double entrada,
    double salida = 0,
    bool reducir = false,
  }) =>
      MediaQuery(
        data: MediaQueryData(disableAnimations: reducir),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) => const TransicionFadeThrough().buildTransitions<void>(
              ruta,
              context,
              AlwaysStoppedAnimation(entrada),
              AlwaysStoppedAnimation(salida),
              const Text('pantalla'),
            ),
          ),
        ),
      );

  double opacidad(WidgetTester tester) => tester
      .widget<Opacity>(find.ancestor(of: find.text('pantalla'), matching: find.byType(Opacity)))
      .opacity;

  double escala(WidgetTester tester) => tester
      .widget<Transform>(
        find.ancestor(of: find.text('pantalla'), matching: find.byType(Transform)).first,
      )
      .transform
      .getMaxScaleOnAxis();

  testWidgets('al principio la pantalla nueva no se ve', (tester) async {
    await tester.pumpWidget(montar(entrada: 0));
    expect(opacidad(tester), 0);
  });

  testWidgets('a mitad de camino se esta viendo pero aun no del todo', (tester) async {
    await tester.pumpWidget(montar(entrada: 0.6));
    expect(opacidad(tester), greaterThan(0));
    expect(opacidad(tester), lessThan(1));
  });

  testWidgets('al terminar queda visible y a su tamaño real', (tester) async {
    await tester.pumpWidget(montar(entrada: 1));
    expect(opacidad(tester), 1);
    expect(escala(tester), closeTo(1, 1e-9));
  });

  testWidgets('cuando otra pantalla se pone encima, esta se desvanece', (tester) async {
    await tester.pumpWidget(montar(entrada: 1, salida: 1));
    expect(opacidad(tester), 0);
  });

  testWidgets('con reducir movimiento no anima nada', (tester) async {
    await tester.pumpWidget(montar(entrada: 0, reducir: true));
    expect(find.text('pantalla'), findsOneWidget);
    expect(
      find.ancestor(of: find.text('pantalla'), matching: find.byType(Opacity)),
      findsNothing,
    );
  });
}
