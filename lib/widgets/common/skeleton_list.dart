import 'package:flutter/material.dart';

/// Marcador de posición para listados mientras cargan: filas grises con un
/// brillo que las cruza de izquierda a derecha. Se siente más rápido que un
/// spinner centrado y evita que la pantalla "salte" cuando llegan los datos.
///
/// No usa paquetes externos. Respeta el tema (claro/oscuro) y no anima si el
/// sistema pide reducir movimiento. Funciona tanto en un espacio con alto fijo
/// (`Expanded`) como dentro de un scroll (ocupa solo lo que miden sus filas).
class SkeletonList extends StatefulWidget {
  /// Cantidad de filas a dibujar.
  final int itemCount;

  /// Alto de cada fila.
  final double itemHeight;

  /// Padding exterior de la lista.
  final EdgeInsetsGeometry padding;

  const SkeletonList({
    super.key,
    this.itemCount = 8,
    this.itemHeight = 56,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final base = onSurface.withValues(alpha: 0.08);
    final brillo = onSurface.withValues(alpha: 0.16);
    final reducir = MediaQuery.of(context).disableAnimations;

    // Las filas se pintan una sola vez; el brillo es un degradado que se desliza encima.
    final filas = ListView.separated(
      padding: widget.padding,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: widget.itemCount,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _fila(base, i),
    );

    return Semantics(
      label: 'Cargando',
      child: reducir
          ? filas
          : AnimatedBuilder(
              animation: _controller,
              child: filas,
              builder: (context, child) => ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (rect) => LinearGradient(
                  colors: [base, brillo, base],
                  stops: const [0.35, 0.5, 0.65],
                  transform: _Deslizar(_controller.value),
                ).createShader(rect),
                child: child,
              ),
            ),
    );
  }

  Widget _fila(Color color, int i) {
    // Anchos que varían por fila para que no parezca una rejilla artificial.
    final factor = 0.45 + 0.35 * ((i * 37) % 10) / 10;
    return SizedBox(
      height: widget.itemHeight,
      child: Row(
        children: [
          Container(
            width: widget.itemHeight * 0.8,
            height: widget.itemHeight * 0.8,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(
                  widthFactor: factor,
                  child: Container(
                    height: 12,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                  ),
                ),
                const SizedBox(height: 8),
                FractionallySizedBox(
                  widthFactor: factor * 0.6,
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Mueve el degradado del brillo de fuera por la izquierda a fuera por la derecha.
class _Deslizar extends GradientTransform {
  final double t;

  const _Deslizar(this.t);

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (2 * t - 1), 0, 0);
}
