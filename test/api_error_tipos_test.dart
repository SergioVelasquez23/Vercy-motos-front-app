import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:vercy_motos/utils/api_error.dart';

void main() {
  group('isNetworkError / isTimeoutError', () {
    test('detecta por tipo, no por texto', () {
      expect(isNetworkError(TimeoutException('x')), isTrue);
      expect(isNetworkError(const SocketException('x')), isTrue);
      // En web el navegador lanza ClientException con texto variable.
      expect(isNetworkError(http.ClientException('Failed to fetch')), isTrue);
      expect(isNetworkError(http.ClientException('XMLHttpRequest error.')), isTrue);
      expect(isNetworkError(const NetworkException('sin red')), isTrue);
    });

    test('un error de negocio o un Exception cualquiera no es de red', () {
      expect(isNetworkError(Exception('Connection de negocio')), isFalse);
      expect(isNetworkError(FormatException('x')), isFalse);
    });

    test('isTimeoutError distingue timeout de otros fallos de red', () {
      expect(isTimeoutError(TimeoutException('x')), isTrue);
      expect(isTimeoutError(const NetworkException('t', isTimeout: true)), isTrue);
      expect(isTimeoutError(const NetworkException('sin red')), isFalse);
      expect(isTimeoutError(const SocketException('x')), isFalse);
    });
  });

  group('isSessionExpired', () {
    test('SessionExpiredException y BackendException 401', () {
      expect(isSessionExpired(const SessionExpiredException()), isTrue);
      expect(isSessionExpired(parseBackendException('{}', 401)), isTrue);
      expect(isSessionExpired(parseBackendException('{}', 500)), isFalse);
      expect(isSessionExpired(Exception('401')), isFalse);
    });
  });

  group('wrapOrThrow', () {
    test('conserva el tipo de los errores de red y el mensaje', () {
      expect(
        () => wrapOrThrow(TimeoutException('lento'), context: 'Pagar'),
        throwsA(isA<NetworkException>()
            .having((e) => e.isTimeout, 'isTimeout', isTrue)
            .having((e) => e.toString(), 'mensaje', startsWith('Pagar: '))),
      );
      expect(
        () => wrapOrThrow(http.ClientException('Failed to fetch')),
        throwsA(isA<NetworkException>()),
      );
    });

    test('BackendException pasa sin envolver', () {
      final be = parseBackendException('{"message":"no"}', 409);
      expect(() => wrapOrThrow(be), throwsA(same(be)));
    });

    test('otros errores siguen siendo Exception con el contexto', () {
      expect(
        () => wrapOrThrow(StateError('x'), context: 'Ctx'),
        throwsA(isA<Exception>()
            .having((e) => e.toString(), 'mensaje', contains('Ctx: '))),
      );
    });
  });

  group('isConflictError (abrir una caja cuando ya hay otra abierta)', () {
    test('un 409 del backend es conflicto, diga lo que diga el mensaje', () {
      final e = parseBackendException(
        '{"message":"Ya existe una caja LOCAL abierta","code":"CONFLICT"}',
        409,
      );
      expect(isConflictError(e), isTrue);
      // Aunque el backend cambie la redacción, sigue siendo conflicto.
      expect(isConflictError(parseBackendException('{"message":"otro texto"}', 409)), isTrue);
    });

    test('otros errores no son conflicto', () {
      expect(isConflictError(parseBackendException('{"message":"x"}', 400)), isFalse);
      expect(isConflictError(parseBackendException('{"message":"x"}', 500)), isFalse);
      expect(isConflictError(Exception('Ya existe una caja')), isFalse);
    });
  });

  test('el código BAD_REQUEST del backend se reconoce como error de validación', () {
    final e = parseBackendException(
      '{"message":"La caja ya está cerrada","code":"BAD_REQUEST"}',
      400,
    );
    expect(e.errorCode, BackendErrorCode.validationError);
    expect(e.isValidation, isTrue);
  });
}
