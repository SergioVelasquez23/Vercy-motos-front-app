import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/screens/splash_screen.dart';

/// La pantalla de arranque anima ondas, destello y puntos en bucle, salvo que el equipo pida
/// reducir el movimiento: entonces debe quedar quieta.
void main() {
  Widget montar({required bool reducirMovimiento}) => MediaQuery(
        data: MediaQueryData(
          size: const Size(800, 600),
          disableAnimations: reducirMovimiento,
        ),
        child: const Directionality(
          textDirection: TextDirection.ltr,
          child: SplashView(),
        ),
      );

  testWidgets('con reducir movimiento no queda nada animando', (tester) async {
    await tester.pumpWidget(montar(reducirMovimiento: true));
    // pumpAndSettle falla si queda alguna animacion en bucle.
    await tester.pumpAndSettle();
    expect(find.text('PREPARANDO TU TALLER'), findsOneWidget);
  });

  testWidgets('sin reducir movimiento sigue animando', (tester) async {
    await tester.pumpWidget(montar(reducirMovimiento: false));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.binding.hasScheduledFrame, isTrue);
    expect(find.text('PREPARANDO TU TALLER'), findsOneWidget);

    // Desmontar detiene los controladores sin dejar tickers vivos.
    await tester.pumpWidget(const SizedBox());
  });
}
