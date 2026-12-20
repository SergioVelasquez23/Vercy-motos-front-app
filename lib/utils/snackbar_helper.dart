import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'dialogs_helper.dart';

void showSuccessSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 3),
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message, style: const TextStyle(color: Colors.white)),
      backgroundColor: AppTheme.success,
      behavior: SnackBarBehavior.floating,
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
      content: Text(message, style: const TextStyle(color: Colors.white)),
      backgroundColor: AppTheme.warning,
      behavior: SnackBarBehavior.floating,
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
      content: Text(message),
      behavior: SnackBarBehavior.floating,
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
      duration: duration,
    ));
}
