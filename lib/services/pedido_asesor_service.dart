import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../utils/api_error.dart';
import '../models/pedido_asesor.dart';
import '../models/item_pedido.dart';
import '../utils/logger.dart';
import '../utils/token_storage.dart';
import 'pagina_servidor.dart';

class PedidoAsesorService {
  final ApiConfig _apiConfig = ApiConfig();
  static const _timeout = Duration(seconds: 30);

  String get baseUrl => '${_apiConfig.baseUrl}/api/pedidos-asesor';

  Future<Map<String, String>> _getHeaders() async {
    final token = await readJwtToken();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (token != null) {
      headers['Authorization'] = 'Bearer $token';
    }

    return headers;
  }

  // Crear pedido de asesor
  Future<PedidoAsesor> crearPedido(PedidoAsesor pedido) async {
    try {
      final headers = await _getHeaders();
      
      final pedidoJson = pedido.toJson();

      // Guardar los orígenes originales (workaround backend)
      final origenesOriginales = <String, String>{};
      for (var item in pedidoJson['items']) {
        final productoId = item['productoId'].toString();
        origenesOriginales[productoId] = item['origen'].toString();
      }

      // 🔍 DEBUG: Ver qué se envía al backend
      appLog('📤 Creando pedido asesor:');
      appLog('   Items: ${pedidoJson['items'].length}');
      for (var item in pedidoJson['items']) {
        appLog('   - ${item['productoNombre']}: origen = ${item['origen']}');
      }
      
      final response = await http.post(
        Uri.parse(baseUrl),
        headers: headers,
        body: json.encode(pedidoJson),
      ).timeout(_timeout);

      if (response.statusCode == 200 || response.statusCode == 201) {
        final decoded = json.decode(response.body);
        final data = decoded is Map && decoded['data'] != null 
            ? decoded['data'] 
            : decoded;
        
        // 🔍 DEBUG: Ver qué devuelve el backend
        appLog('📥 Respuesta del backend al crear pedido:');
        if (data is Map && data['items'] != null) {
          appLog('   Items recibidos: ${(data['items'] as List).length}');

          // WORKAROUND: Restaurar orígenes si el backend los perdió
          for (var item in data['items']) {
            final productoId = item['productoId'].toString();
            appLog(
              '   - ${item['productoNombre']}: origen = ${item['origen'] ?? 'NULL'}',
            );

            if (item['origen'] == null &&
                origenesOriginales.containsKey(productoId)) {
              item['origen'] = origenesOriginales[productoId];
              appLog(
                '   ⚠️ Restaurado origen desde frontend: ${item['origen']}',
              );
            }
          }
        }
        
        return PedidoAsesor.fromJson(data);
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al crear pedido');
      }
    } on TimeoutException {
      // El cliente dejó de esperar la respuesta, pero el POST sí pudo haber
      // llegado al backend y guardarse (un write en Mongo es rápido; lo lento
      // suele ser la red entre el navegador y el servidor, no el backend en
      // sí) — no hay forma de saber desde acá si se guardó o no. Avisar
      // explícitamente en vez de dejar pasar el TimeoutException crudo, para
      // que no se reintente a ciegas y se termine duplicando el pedido (y el
      // traslado de bodega, si lo hubo).
      throw Exception(
        'El servidor tardó demasiado en responder. El pedido puede haberse '
        'guardado igual — revisá "Mis Pedidos" antes de volver a intentarlo '
        'para no duplicarlo.',
      );
    } catch (e) {
      rethrow;
    }
  }

  /// Una página de pedidos, filtrada y ordenada (más recientes primero) por el
  /// servidor. Con un backend sin `/pagina` usa [listarPedidos] y devuelve la
  /// lista completa con `esPaginado: false` (la pantalla filtra como antes).
  Future<PaginaServidor<PedidoAsesor>> obtenerPedidosPagina({
    required int page,
    required int size,
    String? estado,
    String? asesorId,
  }) async {
    final filtroEstado = (estado == null || estado == 'TODOS') ? null : estado;
    final pagina = await pedirPaginaServidor(
      Uri.parse('$baseUrl/pagina').replace(
        queryParameters: parametrosPagina(page, size, {
          'estado': filtroEstado,
          'asesorId': asesorId,
        }),
      ),
      PedidoAsesor.fromJson,
      contextoError: 'Error al cargar pedidos',
      timeout: _timeout,
    );
    if (pagina != null) return pagina;
    return PaginaServidor.completa(
      await listarPedidos(estado: filtroEstado, asesorId: asesorId),
    );
  }

  // Listar pedidos (con filtros opcionales)
  Future<List<PedidoAsesor>> listarPedidos({
    String? estado,
    String? asesorId,
  }) async {
    try {
      final headers = await _getHeaders();
      String url = baseUrl;

      List<String> params = [];
      if (estado != null && estado != 'TODOS') {
        params.add('estado=$estado');
      }
      if (asesorId != null && asesorId.isNotEmpty) {
        params.add('asesorId=$asesorId');
      }

      if (params.isNotEmpty) {
        url += '?${params.join('&')}';
      }

      final response = await http.get(Uri.parse(url), headers: headers).timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);

        // 🔍 DEBUG: Ver estructura de respuesta
        appLog('🔍 Respuesta del backend (pedidos asesores):');
        if (decoded is Map && decoded['data'] != null) {
          appLog('   Estructura con data wrapper');
        }

        // Manejar diferentes estructuras de respuesta
        List<dynamic> data;
        if (decoded is List) {
          data = decoded;
        } else if (decoded is Map) {
          if (decoded['data'] != null) {
            final dataField = decoded['data'];
            if (dataField is List) {
              data = dataField;
            } else if (dataField is Map && dataField['content'] != null) {
              data = dataField['content'] as List;
            } else {
              data = [];
            }
          } else if (decoded['content'] != null) {
            data = decoded['content'] as List;
          } else {
            data = [];
          }
        } else {
          data = [];
        }
        
        // 🔍 DEBUG: Ver items en la lista de pedidos
        appLog('📥 Recibidos ${data.length} pedidos del backend');

        final pedidos = data.map((pedidoJson) {
          final pedido = PedidoAsesor.fromJson(pedidoJson);

          // Log de los items del primer pedido para debug
          if (data.indexOf(pedidoJson) == 0 && pedido.items.isNotEmpty) {
            appLog('   Primer pedido - Items:');
            for (var item in pedido.items) {
              appLog('     - ${item.productoNombre}: origen = ${item.origen}');
            }
          }

          return pedido;
        }).toList();

        return pedidos;
      } else {
        // Intentar obtener el mensaje de error del backend
        String errorMsg = 'Error al cargar pedidos: ${response.statusCode}';
        try {
          final errorBody = json.decode(response.body);
          if (errorBody['message'] != null) {
            errorMsg = errorBody['message'];
          }
        } catch (e) {
          appLog('⚠️ Respuesta de error no es JSON: $e');
        }
        throw Exception(errorMsg);
      }
    } catch (e) {
      // Antes devolvía una lista vacía: con la red lenta la pantalla decía
      // "no hay pedidos" en vez de avisar que no cargaron.
      wrapOrThrow(e, context: 'Error al cargar pedidos');
    }
  }

  // Obtener un pedido específico
  Future<PedidoAsesor> obtenerPedido(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http.get(
        Uri.parse('$baseUrl/$id'),
        headers: headers,
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data = decoded is Map && decoded['data'] != null
            ? decoded['data']
            : decoded;

        // 🔍 DEBUG: Ver qué devuelve el backend para pedido individual
        appLog('📥 Pedido obtenido (ID: $id):');
        if (data is Map && data['items'] != null) {
          for (var item in data['items']) {
            appLog(
              '   - ${item['productoNombre']}: origen = ${item['origen'] ?? 'NULL (usará default ALMACÉN)'}',
            );
          }
        }
        
        return PedidoAsesor.fromJson(data);
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al obtener pedido');
      }
    } catch (e) {
        
      rethrow;
    }
  }

  // Agregar items a un pedido PENDIENTE existente (no reemplaza los que ya
  // tiene, como sí hace actualizarPedido/PUT — el backend los suma).
  // Permite a un asesor seguir agregando productos al mismo pedido para que
  // caja facture todo de una sola vez.
  Future<PedidoAsesor> agregarItems(
    String id,
    String usuario,
    List<ItemPedido> items,
  ) async {
    try {
      final headers = await _getHeaders();
      final uri = Uri.parse(
        '$baseUrl/$id/items',
      ).replace(queryParameters: {'usuario': usuario});

      final response = await http
          .post(
            uri,
            headers: headers,
            body: json.encode(items.map((item) => item.toJson()).toList()),
          )
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data = decoded is Map && decoded['data'] != null
            ? decoded['data']
            : decoded;
        return PedidoAsesor.fromJson(data);
      } else {
        throwBackendError(
          response.body,
          response.statusCode,
          prefix: 'Error al agregar productos al pedido',
        );
      }
    } catch (e) {
      rethrow;
    }
  }

  // Actualizar pedido
  Future<PedidoAsesor> actualizarPedido(String id, PedidoAsesor pedido) async {
    try {
      final headers = await _getHeaders();
      final response = await http.put(
        Uri.parse('$baseUrl/$id'),
        headers: headers,
        body: json.encode(pedido.toJson()),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data = decoded is Map && decoded['data'] != null
            ? decoded['data']
            : decoded;
        return PedidoAsesor.fromJson(data);
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al actualizar pedido');
      }
    } catch (e) {
        
      rethrow;
    }
  }

  // Marcar como facturado
  // tipoCaja: 'LOCAL' o 'ENVIOS' — el backend lo exige (ver
  // PedidoAsesorController.facturarPedido) para saber si la factura es
  // local o de envíos.
  Future<PedidoAsesor> marcarComoFacturado(
    String id,
    String facturadoPor, {
    String? facturaId,
    String tipoCaja = 'LOCAL',
  }) async {
    try {
      final headers = await _getHeaders();
      final body = <String, dynamic>{
        'facturadoPor': facturadoPor,
        'tipoCaja': tipoCaja,
      };
      if (facturaId != null && facturaId.isNotEmpty) {
        body['facturaId'] = facturaId;
      }
      final response = await http.put(
        Uri.parse('$baseUrl/$id/facturar'),
        headers: headers,
        body: json.encode(body),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data = decoded is Map && decoded['data'] != null
            ? decoded['data']
            : decoded;
        return PedidoAsesor.fromJson(data);
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al facturar pedido');
      }
    } catch (e) {
        
      rethrow;
    }
  }

  // Cancelar pedido
  Future<PedidoAsesor> cancelarPedido(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http.put(
        Uri.parse('$baseUrl/$id/cancelar'),
        headers: headers,
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data = decoded is Map && decoded['data'] != null
            ? decoded['data']
            : decoded;
        return PedidoAsesor.fromJson(data);
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al cancelar pedido');
      }
    } catch (e) {
        
      rethrow;
    }
  }

  // Eliminar pedido
  Future<void> eliminarPedido(String id) async {
    try {
      final headers = await _getHeaders();
      final response = await http.delete(
        Uri.parse('$baseUrl/$id'),
        headers: headers,
      ).timeout(_timeout);

      if (response.statusCode != 200 && response.statusCode != 204) {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al eliminar pedido');
      }
    } catch (e) {

      rethrow;
    }
  }

  /// Elimina varios pedidos de una vez (solo SUPERADMIN). Devuelve cuántos se
  /// eliminaron y los que no se pudieron (por ejemplo, facturados) con su motivo.
  Future<({int eliminados, List<String> fallidos})> eliminarPedidosEnLote(List<String> ids) async {
    final headers = await _getHeaders();
    final response = await http.post(
      Uri.parse('$baseUrl/eliminar-lote'),
      headers: headers,
      body: json.encode({'ids': ids}),
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throwBackendError(response.body, response.statusCode, prefix: 'Error al eliminar pedidos');
    }

    final data = json.decode(response.body) as Map<String, dynamic>;
    final eliminados = (data['eliminados'] as List?)?.length ?? 0;
    final fallidos = ((data['fallidos'] as List?) ?? [])
        .map((f) => '${f['id']}: ${f['motivo']}')
        .toList();
    return (eliminados: eliminados, fallidos: fallidos);
  }
}
