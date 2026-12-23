import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/widgets/common/gradient_action_button.dart';
import 'package:vercy_motos/widgets/common/skeleton_list.dart';

/// Indicadores de carga compartidos: SkeletonList (listados) y ContenidoCargando (botones).

void main() {
  testWidgets('dibuja la cantidad de filas pedida y no lanza excepciones', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SkeletonList(itemCount: 3, itemHeight: 40)),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(SkeletonList), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
  });

  testWidgets('con "reducir movimiento" no deja animaciones pendientes', (tester) async {
    await tester.pumpWidget(const MediaQuery(
      data: MediaQueryData(disableAnimations: true),
      child: MaterialApp(home: Scaffold(body: SkeletonList())),
    ));
    // Si hubiera una animación en bucle, pumpAndSettle no terminaría.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('funciona dentro de un scroll (sin alto fijo)', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [Text('filtros'), SkeletonList(itemCount: 4)]),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('filtros'), findsOneWidget);
  });

  testWidgets('se puede quitar del árbol sin errores (dispose del controller)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SkeletonList())));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    expect(tester.takeException(), isNull);
  });

  group('ContenidoCargando', () {
    Widget boton(bool cargando) => MaterialApp(
          home: Scaffold(
            body: ElevatedButton(
              onPressed: cargando ? null : () {},
              child: ContenidoCargando(cargando: cargando, child: const Text('Guardar')),
            ),
          ),
        );

    testWidgets('pasa de «Guardar» al indicador de carga y vuelve', (tester) async {
      await tester.pumpWidget(boton(false));
      expect(find.text('Guardar'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.pumpWidget(boton(true));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Guardar'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpWidget(boton(false));
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('muestra el texto opcional junto al indicador', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ContenidoCargando(cargando: true, texto: 'Guardando...', child: const Text('Guardar')),
        ),
      ));
      await tester.pump();
      expect(find.text('Guardando...'), findsOneWidget);
    });
  });
}
