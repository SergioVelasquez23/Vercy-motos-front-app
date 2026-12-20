import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/utils/submit_guard.dart';

class _Pantalla with SubmitGuard {
  int ejecuciones = 0;
  Future<void> registrarPago(Completer<void> espera) => runGuarded(() async {
        ejecuciones++;
        await espera.future;
      });
}

void main() {
  test('un segundo clic mientras corre la acción se descarta', () async {
    final p = _Pantalla();
    final espera = Completer<void>();

    final primero = p.registrarPago(espera);
    expect(p.submitInProgress, isTrue);

    // Doble clic: llega antes de que termine el primero.
    await p.registrarPago(Completer<void>());
    expect(p.ejecuciones, 1, reason: 'el pago no debe registrarse dos veces');

    espera.complete();
    await primero;
    expect(p.submitInProgress, isFalse);
  });

  test('al terminar se puede volver a ejecutar', () async {
    final p = _Pantalla();
    final e1 = Completer<void>()..complete();
    await p.registrarPago(e1);
    final e2 = Completer<void>()..complete();
    await p.registrarPago(e2);
    expect(p.ejecuciones, 2);
  });

  test('si la acción lanza un error, el guardia se libera', () async {
    final p = _Pantalla();
    await expectLater(
      p.runGuarded(() async => throw StateError('falló el backend')),
      throwsStateError,
    );
    expect(p.submitInProgress, isFalse);

    final e = Completer<void>()..complete();
    await p.registrarPago(e);
    expect(p.ejecuciones, 1, reason: 'tras un error se puede reintentar');
  });
}
