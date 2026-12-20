import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/user_provider.dart';
import '../providers/datos_cache_provider.dart';
import '../config/constants.dart';

/// Pantalla de arranque de la app (mientras se restaura la sesion y se decide a que ruta ir).
///
/// Se ve IGUAL que el cargador del navegador de web/index.html (mismo fondo, logo, texto y puntos,
/// en la misma posicion): el navegador lo muestra mientras descarga Flutter y, cuando esta pantalla
/// dibuja su primer cuadro, retira el suyo con un fundido. El rebote de entrada del logo solo esta
/// en el HTML: aqui el logo ya estaba en pantalla y no debe desaparecer y volver a aparecer.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 400), _initializeApp);
  }

  Future<void> _initializeApp() async {
    if (!mounted) return;

    final userProvider = Provider.of<UserProvider>(context, listen: false);

    // Inicialización y animación mínima en paralelo
    await Future.wait([
      userProvider.initializeFromStorage(),
      Future.delayed(const Duration(milliseconds: 700)),
    ]);

    if (!mounted) return;

    if (userProvider.isAuthenticated) {
      final cacheProvider =
          Provider.of<DatosCacheProvider>(context, listen: false);
      await cacheProvider.initialize();
      cacheProvider.warmupProductos();

      // El refresh inicial y el auto-refresh de notificaciones se arrancan
      // en AppShell.initState() (cubre también el caso de recargar el
      // navegador ya logueado en una ruta protegida, que salta este splash).
    }

    if (!mounted) return;

    if (userProvider.isAuthenticated) {
      // Este correo es de uso exclusivo de la pantalla simplificada de stock
      // (ver editar_stock_simple_screen.dart) — nunca debe caer en pedidos ni
      // en el dashboard normal, ni siquiera al recargar el navegador.
      if (userProvider.userEmail?.trim().toLowerCase() == 'francia@gmail.com') {
        context.go('/editar-stock');
      } else if (userProvider.isOnlyAsesor) {
        context.go('/asesor-pedidos');
      } else {
        context.go('/dashboard');
      }
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) => const SplashView();
}

/// Parte visual de la pantalla de arranque (sin logica de sesion), para poder probarla aparte.
///
/// Logo en un circulo blanco con un destello que lo cruza, dos ondas que salen de el y tres
/// puntos que saltan. Si el equipo pide reducir el movimiento
/// (`MediaQuery.disableAnimations`), todo queda quieto.
class SplashView extends StatefulWidget {
  const SplashView({super.key});

  static const Color fondo = Color(0xFF050A16);
  static const Color fondoClaro = Color(0xFF172554);
  static const Color azul = Color(0xFF3B82F6);
  static const Color violeta = Color(0xFF8B5CF6);

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> with TickerProviderStateMixin {
  // Mismos tiempos que las animaciones de web/index.html.
  late final AnimationController _ondas = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final AnimationController _brillo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  late final AnimationController _puntos = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  List<AnimationController> get _todos => [_ondas, _brillo, _puntos];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    for (final c in _todos) {
      if (quieto) {
        c.stop();
        c.value = 0;
      } else if (!c.isAnimating) {
        c.repeat();
      }
    }
  }

  @override
  void dispose() {
    for (final c in _todos) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Scaffold(
      backgroundColor: SplashView.fondo,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.1),
            radius: 1.0,
            colors: [SplashView.fondoClaro, SplashView.fondo],
            stops: [0.0, 0.65],
          ),
        ),
        child: Semantics(
          label: 'Cargando $kNombreApp',
          liveRegion: true,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 220,
                    height: 220,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (!quieto) ...[
                          _Onda(progreso: _ondas, desfase: 0, color: SplashView.azul),
                          _Onda(progreso: _ondas, desfase: 0.5, color: SplashView.violeta),
                        ],
                        _LogoConDestello(brillo: _brillo, quieto: quieto),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                // El espaciado de letras deja un hueco tras la ultima letra: se compensa a la izquierda.
                const Padding(
                  padding: EdgeInsets.only(left: 4.16),
                  child: Text(
                    'PREPARANDO TU TALLER',
                    style: TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 4.16,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ExcludeSemantics(
                  child: _Puntos(progreso: _puntos, quieto: quieto),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Aro que crece desde el logo y se desvanece.
class _Onda extends StatelessWidget {
  final Animation<double> progreso;

  /// Fraccion del ciclo en que arranca (0.5 = media vuelta despues de la otra onda).
  final double desfase;
  final Color color;

  const _Onda({required this.progreso, required this.desfase, required this.color});

  static const _curva = Cubic(0.05, 0.7, 0.1, 1);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progreso,
      builder: (context, _) {
        final t = _curva.transform((progreso.value + desfase) % 1.0);
        return Opacity(
          opacity: 0.55 * (1 - t),
          child: Transform.scale(
            scale: 0.9 + 0.8 * t,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 2),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Logo sobre un circulo blanco (el logo es oscuro y con fondo transparente), con un resplandor
/// azul y un destello que lo cruza de izquierda a derecha.
class _LogoConDestello extends StatelessWidget {
  final Animation<double> brillo;
  final bool quieto;

  const _LogoConDestello({required this.brillo, required this.quieto});

  static const double _diametro = 188;
  static const double _anchoDestello = _diametro * 0.4;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _diametro,
      height: _diametro,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: SplashView.azul.withValues(alpha: 0.45),
            blurRadius: 60,
          ),
        ],
      ),
      child: ClipOval(
        child: Stack(
          children: [
            Center(
              child: Image.asset(
                'assets/images/logo_cuadrado.png',
                width: 156,
                height: 156,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Icon(
                  Icons.two_wheeler,
                  color: SplashView.azul,
                  size: 72,
                ),
              ),
            ),
            if (!quieto)
              AnimatedBuilder(
                animation: brillo,
                builder: (context, _) {
                  final t = Curves.easeInOut.transform(brillo.value);
                  // De -160% a 260% de su propio ancho, como el translateX del HTML.
                  final izquierda = _anchoDestello * (-1.6 + 4.2 * t);
                  return Positioned(
                    left: izquierda,
                    top: 0,
                    bottom: 0,
                    width: _anchoDestello,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.skewX(-20 * math.pi / 180),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0),
                              Colors.white.withValues(alpha: 0.75),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Tres puntos que saltan uno tras otro.
class _Puntos extends StatelessWidget {
  final Animation<double> progreso;
  final bool quieto;

  const _Puntos({required this.progreso, required this.quieto});

  static const _colores = [Color(0xFF60A5FA), Color(0xFF818CF8), Color(0xFFA78BFA)];

  /// 0 = punto abajo y tenue, 1 = arriba y encendido. Sube hasta el 40% del ciclo, baja hasta
  /// el 80% y descansa el resto (mismos fotogramas clave que el HTML).
  static double _altura(double ciclo) {
    if (ciclo < 0.4) return Curves.easeInOut.transform(ciclo / 0.4);
    if (ciclo < 0.8) return Curves.easeInOut.transform(1 - (ciclo - 0.4) / 0.4);
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progreso,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _colores.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Builder(builder: (context) {
              // 0.15 s de retraso entre puntos sobre un ciclo de 1.2 s.
              // Quieto: encendidos y en su sitio, como el HTML con reducir movimiento.
              final k = quieto ? 1.0 : _altura((progreso.value - i * 0.125) % 1.0);
              return Transform.translate(
                offset: Offset(0, quieto ? 0 : -4 * k),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _colores[i].withValues(alpha: 0.25 + 0.75 * k),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
