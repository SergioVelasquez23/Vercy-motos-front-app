import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../utils/motion.dart';

/// Widgets de animacion reutilizables. Todos respetan «reducir movimiento» (`Motion.reducida`):
/// en ese caso el contenido aparece directamente en su sitio.
///
/// Ninguno cambia el tamaño ni la posicion final de lo que envuelven: solo animan la llegada.

/// Hace entrar a [child] con un fundido y una subida corta, una sola vez, al montarse.
///
/// Con [indice] se escalona: el elemento 0 entra enseguida, el 1 un poco despues, etc.
/// Pensado para tarjetas y secciones de una pantalla, no para cada fila de una lista larga.
class EntradaSuave extends StatefulWidget {
  final Widget child;

  /// Posicion en la secuencia escalonada (0 = primero).
  final int indice;

  /// Cuanto sube al entrar, en pixeles.
  final double desplazamiento;

  final Duration duracion;

  const EntradaSuave({
    super.key,
    required this.child,
    this.indice = 0,
    this.desplazamiento = 12,
    this.duracion = Motion.larga,
  });

  @override
  State<EntradaSuave> createState() => _EntradaSuaveState();
}

class _EntradaSuaveState extends State<EntradaSuave> with SingleTickerProviderStateMixin {
  // El retraso del escalonado va dentro de la propia animacion (un tramo quieto al principio),
  // sin temporizadores aparte: asi no queda nada pendiente si la pantalla se cierra antes.
  late final Duration _espera = Motion.escalon * widget.indice;
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _espera + widget.duracion,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(
      _espera.inMicroseconds / (_espera + widget.duracion).inMicroseconds,
      1,
      curve: Motion.entrada,
    ),
  );
  bool _arrancado = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_arrancado) return;
    _arrancado = true;
    if (Motion.reducida(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _t.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, widget.desplazamiento * (1 - _t.value)),
          child: child,
        ),
      ),
    );
  }
}

/// Sacude a [child] de lado a lado cada vez que [disparador] cambia a un valor no nulo.
///
/// Sirve para llamar la atencion sobre un error (por ejemplo, credenciales incorrectas) sin
/// mover nada de sitio: al terminar, [child] queda exactamente donde estaba.
class Sacudida extends StatefulWidget {
  final Widget child;

  /// Cada valor distinto (y no nulo) dispara una sacudida.
  final Object? disparador;

  const Sacudida({super.key, required this.child, required this.disparador});

  @override
  State<Sacudida> createState() => _SacudidaState();
}

class _SacudidaState extends State<Sacudida> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _sacudir());
  }

  @override
  void didUpdateWidget(Sacudida oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.disparador != oldWidget.disparador) _sacudir();
  }

  void _sacudir() {
    if (!mounted || widget.disparador == null || Motion.reducida(context)) return;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        // Tres vaivenes que se apagan: 8 px, luego menos, y vuelve a 0.
        final t = _c.value;
        final dx = 8 * math.sin(t * math.pi * 6) * (1 - t);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
    );
  }
}

/// Muestra un numero entero que «cuenta» desde el valor anterior hasta [valor].
///
/// La primera vez cuenta desde 0. [formato] decide como se escribe (por ejemplo `'$n%'`).
class NumeroAnimado extends StatelessWidget {
  final int valor;
  final String Function(int n) formato;
  final TextStyle? style;

  const NumeroAnimado({
    super.key,
    required this.valor,
    required this.formato,
    this.style,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: valor.toDouble()),
      duration: Motion.o(context, Motion.larga * 1.4),
      curve: Motion.estandar,
      builder: (context, v, _) => Text(formato(v.round()), style: style),
    );
  }
}

/// Levanta un poco a [child] cuando el raton pasa por encima (escritorio). En tactil no hace nada.
class ElevarAlPasar extends StatefulWidget {
  final Widget child;

  /// Cuanto sube, en pixeles.
  final double altura;

  const ElevarAlPasar({super.key, required this.child, this.altura = 3});

  @override
  State<ElevarAlPasar> createState() => _ElevarAlPasarState();
}

class _ElevarAlPasarState extends State<ElevarAlPasar> {
  bool _encima = false;

  @override
  Widget build(BuildContext context) {
    final subir = _encima && !Motion.reducida(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _encima = true),
      onExit: (_) => setState(() => _encima = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: subir ? -widget.altura : 0),
        duration: Motion.corta,
        curve: Motion.estandar,
        child: widget.child,
        builder: (context, dy, child) => Transform.translate(offset: Offset(0, dy), child: child),
      ),
    );
  }
}

/// Hace aparecer a [child] creciendo desde [escalaInicial] hasta su tamaño, con un fundido, una
/// sola vez al montarse. Lo usan los diálogos compartidos (`dialogs_helper.dart`) y sirve para
/// iconos que deben «saltar» al aparecer (con `curva: Curves.easeOutBack`).
class AparecerConEscala extends StatelessWidget {
  final Widget child;
  final double escalaInicial;
  final Curve curva;
  final Duration duracion;

  const AparecerConEscala({
    super.key,
    required this.child,
    this.escalaInicial = 0.9,
    this.curva = Motion.entrada,
    this.duracion = Motion.media,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.o(context, duracion),
      curve: curva,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: escalaInicial + (1 - escalaInicial) * t,
          child: child,
        ),
      ),
    );
  }
}
