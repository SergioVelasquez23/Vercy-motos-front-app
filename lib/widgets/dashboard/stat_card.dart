import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../utils/motion.dart';
import '../common/animaciones.dart';

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final String objective;
  final int percentage;
  final Color color;
  final String? periodo;
  final void Function(String periodo, String title)? onEditObjective;

  const StatCard({
    super.key,
    required this.title,
    required this.value,
    required this.objective,
    required this.percentage,
    required this.color,
    this.periodo,
    this.onEditObjective,
  });

  @override
  Widget build(BuildContext context) {
    // Al entrar, el porcentaje cuenta y la barra y el anillo se llenan desde cero; si cambia el
    // periodo, pasan del valor anterior al nuevo. Con el raton encima, la tarjeta sube un poco.
    final fraccion = (percentage / 100).clamp(0.0, 1.0);
    return ElevarAlPasar(
      child: Container(
      padding: EdgeInsets.all(
        context.isMobile ? AppTheme.spacingMedium : AppTheme.spacingLarge,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: Offset(0, 2),
            spreadRadius: 0,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: color.withValues(alpha: 0.8),
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Botón para editar objetivo
                  if (periodo != null && onEditObjective != null)
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                      onTap: () => onEditObjective!(periodo!, title),
                      child: Container(
                        padding: EdgeInsets.all(AppTheme.spacingXSmall),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSmall,
                          ),
                          border: Border.all(
                            color: color.withValues(alpha: 0.3),
                            width: 1,
                          ),
                        ),
                        child: Icon(Icons.edit, size: 14, color: color),
                      ),
                    ),
                    ),
                  if (periodo != null && onEditObjective != null) SizedBox(width: AppTheme.spacingSmall),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.3),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: NumeroAnimado(
                      valor: percentage,
                      formato: (n) => '$n%',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: AppTheme.spacingMedium),
          AnimatedSwitcher(
            duration: Motion.o(context, Motion.media),
            switchInCurve: Motion.entrada,
            switchOutCurve: Motion.salida,
            layoutBuilder: (actual, anteriores) => Stack(
              alignment: Alignment.centerLeft,
              children: [...anteriores, if (actual != null) actual],
            ),
            child: Text(
            value,
            key: ValueKey(value),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w800,
              fontSize: context.isMobile ? 28 : 32,
              letterSpacing: -0.5,
            ),
          ),
          ),
          SizedBox(height: AppTheme.spacingXSmall),
          Text(
            objective,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
              fontSize: 12,
            ),
          ),
          SizedBox(height: AppTheme.spacingMedium),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: color.withValues(alpha: 0.15),
                        border: Border.all(
                          color: color.withValues(alpha: 0.2),
                          width: 0.5,
                        ),
                      ),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: fraccion),
                        duration: Motion.o(context, Motion.larga * 1.4),
                        curve: Motion.estandar,
                        builder: (context, f, child) => FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: f,
                          child: child,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: AppTheme.spacingMedium),
              Container(
                width: context.isMobile ? 60 : 70,
                height: context.isMobile ? 60 : 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [color.withValues(alpha: 0.1), Colors.transparent],
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: context.isMobile ? 60 : 70,
                      height: context.isMobile ? 60 : 70,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: percentage / 100),
                        duration: Motion.o(context, Motion.larga * 1.4),
                        curve: Motion.estandar,
                        builder: (context, v, _) => CircularProgressIndicator(
                        value: v,
                        strokeWidth: context.isMobile ? 5 : 6,
                        backgroundColor: Colors.grey.withValues(alpha: 0.2),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                        strokeCap: StrokeCap.round,
                      ),
                      ),
                    ),
                    Icon(
                      Icons.trending_up,
                      color: color,
                      size: context.isMobile ? 20 : 24,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}
