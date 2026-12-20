import 'package:flutter/widgets.dart';

/// Duraciones y curvas de animacion de toda la app, en un solo lugar.
///
/// Siguen la guia de movimiento de Material 3 (las mismas que traen `Durations` y `Easing` de
/// Flutter). Regla de la casa: entre 150 y 400 ms; es un punto de venta y nada debe hacer esperar
/// al cajero. Antes de escribir un `Duration(milliseconds: ...)` suelto para una animacion, usa
/// uno de estos.
abstract final class Motion {
  /// Cambios pequeños: un icono que aparece, el color de un boton.
  static const Duration corta = Duration(milliseconds: 150);

  /// Lo normal: un bloque que entra, un aviso, un cambio de estado.
  static const Duration media = Duration(milliseconds: 300);

  /// Cosas que recorren mas espacio: una pantalla, una barra que se llena.
  static const Duration larga = Duration(milliseconds: 500);

  /// Retraso entre elementos de una entrada escalonada (tarjetas, secciones).
  static const Duration escalon = Duration(milliseconds: 60);

  /// Para lo que entra a la pantalla: arranca rapido y frena suave.
  static const Curve entrada = Cubic(0.05, 0.7, 0.1, 1.0);

  /// Para lo que sale de la pantalla: arranca suave y se va rapido.
  static const Curve salida = Cubic(0.3, 0.0, 0.8, 0.15);

  /// Para lo que cambia sin entrar ni salir (una barra que se llena, un numero).
  static const Curve estandar = Cubic(0.2, 0.0, 0.0, 1.0);

  /// `true` si el equipo pide reducir el movimiento: entonces todo debe aparecer en su sitio,
  /// sin animar. Usalo en cualquier animacion nueva.
  static bool reducida(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// La duracion pedida, o cero si el equipo pide reducir el movimiento.
  static Duration o(BuildContext context, Duration duracion) =>
      reducida(context) ? Duration.zero : duracion;
}
