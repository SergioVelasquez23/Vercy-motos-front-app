import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/api_error.dart';
import 'base_api_service.dart';

/// Operaciones del panel de administración (`/api/admin/*`).
///
/// Antes el panel las hacía con `http` directo desde la pantalla y sin el token de sesión, así
/// que el backend las rechazaba todas. Aquí van con los encabezados de [BaseApiService] (con
/// token). Cada método devuelve el cuerpo JSON tal cual lo manda el backend, o lanza una
/// [BackendException] si la respuesta no es 2xx.
class AdminService {
  final BaseApiService _api;

  AdminService({BaseApiService? api}) : _api = api ?? BaseApiService();

  Uri _url(String ruta, [Map<String, String>? query]) =>
      Uri.parse(_api.buildUrl('/api/admin$ruta')).replace(queryParameters: query);

  Map<String, dynamic> _cuerpo(http.Response response, String contexto) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return json.decode(response.body) as Map<String, dynamic>;
    }
    throwBackendError(response.body, response.statusCode, prefix: contexto);
  }

  /// Conteo general de registros.
  Future<Map<String, dynamic>> getStats() async {
    try {
      final r = await _api.httpClient.get(_url('/stats'), headers: await _api.getHeaders());
      return _cuerpo(r, 'Error cargando estadísticas');
    } catch (e) {
      wrapOrThrow(e, context: 'Error cargando estadísticas');
    }
  }

  /// Marca todas las mesas como libres.
  Future<Map<String, dynamic>> resetMesas() async {
    try {
      final r = await _api.httpClient.post(_url('/reset-mesas'), headers: await _api.getHeaders());
      return _cuerpo(r, 'Error reseteando mesas');
    } catch (e) {
      wrapOrThrow(e, context: 'Error reseteando mesas');
    }
  }

  /// Cuántos registros hay entre [inicio] y [fin] (no borra nada).
  Future<Map<String, dynamic>> contarPorFechas(DateTime inicio, DateTime fin) async {
    try {
      final r = await _api.httpClient.get(
        _url('/contar-por-fechas', {
          'fechaInicio': inicio.toIso8601String(),
          'fechaFin': fin.toIso8601String(),
        }),
        headers: await _api.getHeaders(),
      );
      return _cuerpo(r, 'Error contando registros');
    } catch (e) {
      wrapOrThrow(e, context: 'Error contando registros');
    }
  }

  /// Borra TODOS los registros entre [inicio] y [fin]. Irreversible; el backend exige rol ADMIN o
  /// SUPERADMIN.
  Future<Map<String, dynamic>> eliminarPorFechas(
    DateTime inicio,
    DateTime fin, {
    required bool incluirFacturas,
  }) async {
    try {
      final r = await _api.httpClient.delete(
        _url('/eliminar-todo-por-fechas', {
          'fechaInicio': inicio.toIso8601String(),
          'fechaFin': fin.toIso8601String(),
          'incluirFacturas': incluirFacturas.toString(),
        }),
        headers: await _api.getHeaders(),
      );
      return _cuerpo(r, 'Error eliminando registros');
    } catch (e) {
      wrapOrThrow(e, context: 'Error eliminando registros');
    }
  }
}
