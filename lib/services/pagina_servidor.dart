import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/api_error.dart';
import 'base_api_service.dart';

/// Una página de una lista que pagina y filtra el servidor.
///
/// [esPaginado] es `false` cuando el backend todavía no tiene el endpoint
/// `/pagina` y se usó la lista completa de antes: entonces [items] trae todo y
/// la pantalla filtra y pagina en el navegador como antes.
class PaginaServidor<T> {
  final List<T> items;
  final int total;
  final bool esPaginado;

  /// Lo demás que mandó el servidor junto a la página (por ejemplo el total
  /// en dinero de lo filtrado o los valores para un desplegable).
  final Map<String, dynamic> extra;

  const PaginaServidor(this.items, this.total, this.esPaginado,
      [this.extra = const {}]);

  /// Lista completa (backend viejo): la pantalla filtra en el navegador.
  PaginaServidor.completa(List<T> todos) : this(todos, todos.length, false);
}

/// Pide una página a un endpoint con la respuesta de `PaginaMongo` del backend
/// (`content`, `totalElements`…), el mismo formato que `/api/clientes/pagina`.
///
/// Devuelve `null` si el backend no tiene el endpoint (404) o este rol no
/// puede usarlo (403): quien llama usa el endpoint viejo, que sigue igual.
Future<PaginaServidor<T>?> pedirPaginaServidor<T>(
  Uri uri,
  T Function(Map<String, dynamic> json) desdeJson, {
  required String contextoError,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final response = await http
      .get(uri, headers: await BaseApiService().getHeaders())
      .timeout(timeout);

  if (response.statusCode == 200) {
    final data = json.decode(response.body);
    if (data is Map && data['content'] is List) {
      final items = (data['content'] as List)
          .map((j) => desdeJson(Map<String, dynamic>.from(j as Map)))
          .toList();
      final total = (data['totalElements'] as num?)?.toInt() ?? items.length;
      const propios = {'content', 'page', 'size', 'totalElements', 'totalPages'};
      final extra = <String, dynamic>{
        for (final e in data.entries)
          if (!propios.contains(e.key)) e.key.toString(): e.value,
      };
      return PaginaServidor(items, total, true, extra);
    }
    throw Exception('$contextoError: estructura de respuesta inesperada');
  }
  if (response.statusCode == 404 || response.statusCode == 403) return null;

  throwBackendError(response.body, response.statusCode, prefix: contextoError);
}

/// Parámetros de consulta sin los vacíos.
Map<String, String> parametrosPagina(int page, int size, Map<String, String?> filtros) {
  return {
    'page': '$page',
    'size': '$size',
    for (final e in filtros.entries)
      if (e.value != null && e.value!.trim().isNotEmpty) e.key: e.value!.trim(),
  };
}
