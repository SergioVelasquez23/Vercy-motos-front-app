import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../utils/motion.dart';

/// Botón de acción primaria con fondo en degradado (Container con gradiente
/// + ElevatedButton.icon transparente encima) — el mismo bloque que antes se
/// repetía casi igual en varias pantallas (abrir caja, cerrar caja,
/// traslados). Pensado para CTAs grandes, no para botones compactos de
/// barra de acciones (para eso sigue siendo razonable un InkWell a medida).
///
/// Por defecto usa [AppTheme.primaryGradient] / [AppTheme.primaryShadow];
/// pasar [gradient]/[boxShadow] para variantes de otro color (ej. warning).
class GradientActionButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Gradient? gradient;
  final List<BoxShadow>? boxShadow;
  final bool isLoading;
  final bool expand;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double fontSize;
  final double iconSize;
  final double? letterSpacing;

  const GradientActionButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.gradient,
    this.boxShadow,
    this.isLoading = false,
    this.expand = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    this.borderRadius = AppTheme.radiusMedium,
    this.fontSize = 16,
    this.iconSize = 24,
    this.letterSpacing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: expand ? double.infinity : null,
      decoration: BoxDecoration(
        gradient: gradient ?? AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: boxShadow ?? AppTheme.primaryShadow,
      ),
      child: ElevatedButton.icon(
        onPressed: isLoading ? null : onPressed,
        icon: ContenidoCargando(
          cargando: isLoading,
          child: icon != null ? Icon(icon, size: iconSize) : const SizedBox.shrink(),
        ),
        label: Text(
          label,
          style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.bold, letterSpacing: letterSpacing),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          padding: padding,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(borderRadius)),
        ),
      ),
    );
  }
}

/// Contenido de un botón de guardar/cobrar/pagar que pasa con un fundido entre su contenido
/// normal ([child]) y el indicador de carga, en vez de cambiar de golpe.
///
/// Uso típico, en lugar de `cargando ? SizedBox(child: CircularProgressIndicator()) : Text(...)`:
///
///   child: ContenidoCargando(cargando: _guardando, child: Text('Guardar')),
///
/// El bloqueo del doble clic sigue siendo cosa de `SubmitGuard`/`runGuarded` y de deshabilitar
/// el botón (`onPressed: cargando ? null : ...`); esto es solo lo que se ve.
class ContenidoCargando extends StatelessWidget {
  final bool cargando;
  final Widget child;

  /// Texto opcional junto al indicador (por ejemplo «Guardando...»).
  final String? texto;
  final Color color;
  final double tamano;

  const ContenidoCargando({
    super.key,
    required this.cargando,
    required this.child,
    this.texto,
    this.color = Colors.white,
    this.tamano = 20,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Motion.o(context, Motion.media),
      switchInCurve: Motion.entrada,
      switchOutCurve: Motion.salida,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1).animate(anim),
          child: child,
        ),
      ),
      child: cargando
          ? Row(
              key: const ValueKey('cargando'),
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: tamano,
                  height: tamano,
                  child: CircularProgressIndicator(strokeWidth: 2, color: color),
                ),
                if (texto != null) ...[
                  const SizedBox(width: 10),
                  Text(texto!, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                ],
              ],
            )
          : KeyedSubtree(key: const ValueKey('normal'), child: child),
    );
  }
}
