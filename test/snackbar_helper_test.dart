import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/utils/snackbar_helper.dart';

Future<BuildContext> _montar(WidgetTester tester) async {
  late BuildContext ctx;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })),
  ));
  return ctx;
}

void main() {
  testWidgets('showLoadingSnackBar muestra el mensaje con un indicador de carga', (tester) async {
    final ctx = await _montar(tester);
    showLoadingSnackBar(ctx, 'Procesando factura...');
    await tester.pump();
    expect(find.text('Procesando factura...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('un aviso nuevo reemplaza al de carga', (tester) async {
    final ctx = await _montar(tester);
    showLoadingSnackBar(ctx, 'Cargando producto...');
    await tester.pump();
    showSuccessSnackBar(ctx, 'Listo');
    await tester.pumpAndSettle();
    expect(find.text('Cargando producto...'), findsNothing);
    expect(find.text('Listo'), findsOneWidget);
  });

  testWidgets('showWarningSnackBar respeta la duración pedida', (tester) async {
    final ctx = await _montar(tester);
    showWarningSnackBar(ctx, 'Stock insuficiente', duration: const Duration(seconds: 5));
    await tester.pump();
    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.duration, const Duration(seconds: 5));
  });
}
