import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'dialogs_helper.dart';
import '../widgets/common/animaciones.dart';

/// Forma común de los avisos: flotantes y con esquinas redondeadas.
final ShapeBorder _forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));

/// Contenido de un aviso: un icono que aparece con un pequeño salto y el mensaje.
Widget _conIcono(IconData icono, String message, {Color color = Colors.white}) {
  return Row(
    children: [
      AparecerConEscala(
        escalaInicial: 0.4,
        curva: Curves.easeOutBack,
        child: Icon(icono, color: color, size: 20),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(message, style: TextStyle(color: color))),
    ],
  );
}

void showSuccessSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 3),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: _conIcono(Icons.check_circle, message),
      backgroundColor: AppTheme.success,
      behavior: SnackBarBehavior.floating,
      shape: _forma,
      duration: duration,
    ));
}

/// Muestra un error. Usa un diálogo compacto centrado (ver
/// [showErrorDialog]) en vez de un SnackBar: se nota más y el usuario
/// puede leer el mensaje completo con calma antes de cerrarlo.
void showErrorSnackBar(BuildContext context, String message) {
  showErrorDialog(context, message);
}

void showWarningSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 3),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: _conIcono(Icons.warning_amber_rounded, message),
      backgroundColor: AppTheme.warning,
      behavior: SnackBarBehavior.floating,
      shape: _forma,
      duration: duration,
    ));
}

void showInfoSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 3),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Builder(
        builder: (context) => _conIcono(
          Icons.info_outline,
          message,
          color: Theme.of(context).colorScheme.onInverseSurface,
        ),
      ),
      behavior: SnackBarBehavior.floating,
      shape: _forma,
      duration: duration,
    ));
}

/// Aviso con indicador de carga para una operación que tarda (subir una
/// imagen, procesar una factura). Se cierra solo al pasar [duration], o antes
/// al mostrar otro aviso con estos helpers (todos ocultan el anterior), o con
/// `ScaffoldMessenger.of(context).hideCurrentSnackBar()`.
void showLoadingSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 30),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: const TextStyle(color: Colors.white))),
        ],
      ),
      backgroundColor: AppTheme.primary,
      behavior: SnackBarBehavior.floating,
      shape: _forma,
      duration: duration,
    ));
}
