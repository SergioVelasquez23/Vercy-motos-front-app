import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../models/cliente.dart';
import '../config/endpoints_config.dart';
import '../utils/api_error.dart';
import '../utils/logger.dart';
import 'base_api_service.dart';

/// Una página de clientes del servidor.
///
/// [esPaginado] es `false` cuando el backend todavía no tiene
/// `GET /api/clientes/pagina` (respondió 404): entonces [items] trae todos los
/// clientes, [total] es `items.length` y la pantalla sigue filtrando y
/// paginando en el navegador, como antes.
class PaginaClientes {
  final List<Cliente> items;
  final int total;
  final bool esPaginado;
  const PaginaClientes(this.items, this.total, this.esPaginado);
}

class ClienteService {
  final EndpointsConfig _config = EndpointsConfig();
  final BaseApiService _api = BaseApiService();

  String get baseUrl => '${_config.currentBaseUrl}/api/clientes';
  static const _timeout = Duration(seconds: 30);

  /// Lista completa en memoria, compartida por todas las instancias: seis
  /// pantallas (facturación, cotización, pedidos, reportes…) la pedían cada una
  /// al abrirse y son ~3000 clientes por viaje. Se invalida al crear, editar,
  /// bloquear, activar o deshabilitar un cliente.
  static List<Cliente>? _cacheTodos;
  static DateTime? _cacheTodosEn;
  static Future<List<Cliente>>? _cargaEnCurso;
  static const _vigenciaCache = Duration(minutes: 5);

  /// Olvida la lista en memoria; la próxima lectura va al servidor.
  static void invalidarCache() {
    _cacheTodos = null;
    _cacheTodosEn = null;
  }

  /// Headers con Authorization (Bearer) desde BaseApiService
  Future<Map<String, String>> get _headers => _api.getHeaders();

  /// Headers para multipart: con token pero sin Content-Type,
  /// porque MultipartRequest define su propio boundary
  Future<Map<String, String>> get _headersMultipart async {
    final headers = await _api.getHeaders();
    headers.remove('Content-Type');
    headers['Accept'] = 'application/json';
    return headers;
  }

  // CRUD

  /// Obtener todos los clientes. Sirve la copia en memoria si tiene menos de
  /// 5 minutos (pasa [forzar] para ir al servidor). Dos pantallas que piden a
  /// la vez comparten la misma petición.
  Future<List<Cliente>> obtenerClientes({bool forzar = false}) async {
    final cache = _cacheTodos;
    final cacheEn = _cacheTodosEn;
    if (!forzar &&
        cache != null &&
        cacheEn != null &&
        DateTime.now().difference(cacheEn) < _vigenciaCache) {
      return List.of(cache);
    }
    final enCurso = _cargaEnCurso;
    if (enCurso != null) return List.of(await enCurso);

    final carga = _traerTodos();
    _cargaEnCurso = carga;
    try {
      final clientes = await carga;
      _cacheTodos = clientes;
      _cacheTodosEn = DateTime.now();
      return List.of(clientes);
    } finally {
      if (identical(_cargaEnCurso, carga)) _cargaEnCurso = null;
    }
  }

  /// Una página de clientes filtrada en el servidor.
  ///
  /// [estado]: `activo`, `bloqueado` o `null` para todos. [q]: palabras a
  /// buscar en nombre, apellidos, razón social, documento, correo y teléfono.
  Future<PaginaClientes> obtenerClientesPagina({
    required int page,
    required int size,
    String? q,
    String? estado,
    bool forzar = false,
  }) async {
    final pagina = await _pedirPagina(page: page, size: size, q: q, estado: estado);
    if (pagina != null) return pagina;
    // Backend sin el endpoint nuevo (desplegado antes que este front):
    // se cae a la lista completa para que la pantalla siga funcionando.
    final todos = await obtenerClientes(forzar: forzar);
    return PaginaClientes(todos, todos.length, false);
  }

  /// Clientes que coinciden con [texto] (documento, nombre, razón social,
  /// correo o teléfono), buscados en el servidor: como mucho [limite].
  ///
  /// Para los buscadores de cliente (facturación, cotización, pedidos,
  /// reportes), que dependían de bajar los ~3000 clientes primero: si esa
  /// descarga fallaba, una cédula escrita no encontraba a nadie. Con el backend
  /// viejo (sin `/pagina`) usa `GET /api/clientes/buscar`, que no limita.
  Future<List<Cliente>> buscarClientesEnServidor(String texto,
      {int limite = 15}) async {
    final q = texto.trim();
    if (q.isEmpty) return [];
    final pagina = await _pedirPagina(page: 0, size: limite, q: q);
    if (pagina != null) return pagina.items;
    return (await buscarClientes(q)).take(limite).toList();
  }

  /// Sugerencias para un campo de autocompletar: las de [locales] que pasan
  /// [coincide] y, si no hay ninguna (lista sin cargar o cliente recién
  /// creado en otro equipo) y se escribieron al menos 3 letras, las del
  /// servidor. Un fallo de red da una lista vacía: no se abre un diálogo por
  /// cada tecla.
  Future<Iterable<Cliente>> sugerirClientes(
    String texto,
    List<Cliente> locales,
    bool Function(Cliente cliente, String textoMinusculas) coincide, {
    int limite = 15,
  }) async {
    final q = texto.trim().toLowerCase();
    final enLocal = locales.where((c) => coincide(c, q)).take(limite).toList();
    if (enLocal.isNotEmpty || q.length < 3) return enLocal;
    try {
      return await buscarClientesEnServidor(texto, limite: limite);
    } catch (e) {
      appLog('No se pudo buscar clientes en el servidor', level: LogLevel.warning, error: e);
      return const [];
    }
  }

  /// El cliente al que se refiere un texto escrito a mano en el campo de
  /// cliente (sin elegirlo de la lista): una cédula/NIT o un nombre.
  ///
  /// Una cédula se busca exacta por documento (`GET /documento/{doc}`, sin
  /// puntos, espacios ni guiones); de la búsqueda general solo se acepta un
  /// cliente con ese mismo documento, nunca "el primero que contenga esos
  /// dígitos" (podría ser el teléfono de otro). Un nombre devuelve la
  /// coincidencia exacta o, si no hay, el primer resultado, como antes.
  /// `null` si no hay cliente (o es CONSUMIDOR FINAL).
  Future<Cliente?> resolverClienteEscrito(String texto) async {
    final t = texto.trim();
    if (t.isEmpty || t.toUpperCase() == 'CONSUMIDOR FINAL') return null;

    final documento = soloDocumento(t);
    if (documento != null) {
      final exacto = await obtenerClientePorDocumento(documento);
      if (exacto != null) return exacto;
      final resultados = await buscarClientes(documento);
      for (final c in resultados) {
        if (soloDocumento(c.numeroIdentificacion) == documento) return c;
      }
      return null;
    }

    final resultados = await buscarClientes(t);
    if (resultados.isEmpty) return null;
    final nombre = t.toLowerCase();
    return resultados.firstWhere(
      (c) => c.nombreCompleto.toLowerCase() == nombre,
      orElse: () => resultados.first,
    );
  }

  /// Los dígitos de [texto] si parece un documento ("1.104.700.225",
  /// "CC 1104700225", "900123456-7" → sin el dígito de verificación);
  /// `null` si tiene letras (un nombre).
  static String? soloDocumento(String texto) {
    var t = texto.trim().replaceFirst(
        RegExp(r'^(CC|NIT|CE|TI|PP|Pasaporte)\s*', caseSensitive: false), '');
    final conDv = RegExp(r'^([\d.\s]+)-\s*\d$').firstMatch(t);
    if (conDv != null) t = conDv.group(1)!;
    final digitos = t.replaceAll(RegExp(r'[.\s]'), '');
    return RegExp(r'^\d{5,}$').hasMatch(digitos) ? digitos : null;
  }

  /// `null` si el backend no tiene `GET /api/clientes/pagina` (404).
  Future<PaginaClientes?> _pedirPagina({
    required int page,
    required int size,
    String? q,
    String? estado,
  }) async {
    final params = <String, String>{
      'page': '$page',
      'size': '$size',
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (estado != null && estado.isNotEmpty) 'estado': estado,
    };
    final response = await http
        .get(
          Uri.parse('$baseUrl/pagina').replace(queryParameters: params),
          headers: await _headers,
        )
        .timeout(_timeout);

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['content'] is List) {
        final items = (data['content'] as List)
            .map((j) => Cliente.fromJson(j))
            .toList();
        final total = (data['totalElements'] as num?)?.toInt() ?? items.length;
        return PaginaClientes(items, total, true);
      }
      throw Exception('Estructura de respuesta inesperada');
    }
    if (response.statusCode == 404) return null;

    throwBackendError(response.body, response.statusCode,
        prefix: 'Error al obtener clientes');
  }

  Future<List<Cliente>> _traerTodos() async {
    try {

      final response = await http.get(
        Uri.parse(baseUrl),
        headers: await _headers,
      ).timeout(_timeout);

      if (response.statusCode == 200) {
          
        final dynamic responseData = json.decode(response.body);

        // Manejar si viene como lista directa o dentro de un objeto
        List<dynamic> data;
        if (responseData is List) {
          data = responseData;
        } else if (responseData is Map && responseData['data'] != null) {
          data = responseData['data'];
        } else {
            
          throw Exception('Estructura de respuesta inesperada');
        }

          
        return data.map((json) => Cliente.fromJson(json)).toList();
      }

        
      throwBackendError(response.body, response.statusCode, prefix: 'Error al obtener clientes');
    } catch (e) {
        
      rethrow;
    }
  }

  /// Obtener cliente por ID
  Future<Cliente?> obtenerClientePorId(String id) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/$id'), headers: await _headers)
          .timeout(_timeout);

      if (response.statusCode == 200) {
        return Cliente.fromJson(json.decode(response.body));
      }

      if (response.statusCode == 404) {
        return null;
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al obtener cliente');
    } catch (e) {
        
      return null;
    }
  }

  /// Obtener cliente por documento
  Future<Cliente?> obtenerClientePorDocumento(String doc) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/documento/$doc'), headers: await _headers)
          .timeout(_timeout);

      if (response.statusCode == 200) {
        return Cliente.fromJson(json.decode(response.body));
      }

      if (response.statusCode == 404) {
        return null;
      }

      throw Exception(
        'Error al obtener cliente por documento: ${response.statusCode}',
      );
    } catch (e) {
        
      return null;
    }
  }

  /// Crear cliente
  Future<Cliente> crearCliente(Cliente cliente) async {
    try {
      final response = await http.post(
        Uri.parse(baseUrl),
        headers: await _headers,
        body: json.encode(cliente.toJson()),
      ).timeout(_timeout);

      if (response.statusCode == 201 || response.statusCode == 200) {
        invalidarCache();
        return Cliente.fromJson(json.decode(response.body));
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al crear cliente');
    } catch (e) {
      rethrow;
    }
  }

  /// Actualizar cliente
  Future<Cliente> actualizarCliente(String id, Cliente cliente) async {
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/$id'),
        headers: await _headers,
        body: json.encode(cliente.toJson()),
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        invalidarCache();
        return Cliente.fromJson(json.decode(response.body));
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al actualizar cliente');
    } catch (e) {
      wrapOrThrow(e, context: 'Error al actualizar cliente');
    }
  }

  /// Eliminar cliente (soft delete - cambia estado a inactivo)
  Future<bool> eliminarCliente(String id) async {
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/$id'),
        headers: await _headers,
        body: json.encode({'estado': 'inactivo'}),
      );
      if (response.statusCode == 200) invalidarCache();
      return response.statusCode == 200;
    } catch (e) {
        
      return false;
    }
  }

  // Búsquedas

  /// Buscar clientes por término
  Future<List<Cliente>> buscarClientes(String q) async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/buscar?q=${Uri.encodeComponent(q)}'),
        headers: await _headers,
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((json) => Cliente.fromJson(json)).toList();
      }

      return [];
    } catch (e) {
        
      return [];
    }
  }

  /// Obtener clientes activos
  Future<List<Cliente>> obtenerClientesActivos() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/estado/activos'), headers: await _headers)
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((json) => Cliente.fromJson(json)).toList();
      }

      return [];
    } catch (e) {
        
      return [];
    }
  }

  /// Obtener clientes con saldo pendiente
  Future<List<Cliente>> obtenerClientesConSaldo() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/con-saldo'), headers: await _headers)
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final List<dynamic> data = json.decode(response.body);
        return data.map((json) => Cliente.fromJson(json)).toList();
      }

      return [];
    } catch (e) {
        
      return [];
    }
  }

  // Acciones

  /// Bloquear cliente
  Future<Cliente> bloquearCliente(String id, String motivo) async {
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/$id/bloquear'),
        headers: await _headers,
        body: json.encode({'motivo': motivo}),
      );

      if (response.statusCode == 200) {
        invalidarCache();
        return Cliente.fromJson(json.decode(response.body));
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al bloquear cliente');
    } catch (e) {
      wrapOrThrow(e, context: 'Error al bloquear cliente');
    }
  }

  /// Activar cliente
  Future<Cliente> activarCliente(String id) async {
    try {
      final response = await http.put(
        Uri.parse('$baseUrl/$id/activar'),
        headers: await _headers,
      );

      if (response.statusCode == 200) {
        invalidarCache();
        return Cliente.fromJson(json.decode(response.body));
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al activar cliente');
    } catch (e) {
      wrapOrThrow(e, context: 'Error al activar cliente');
    }
  }

  /// Verificar cupo de crédito
  Future<Map<String, dynamic>> verificarCupoCredito(
    String id,
    double monto,
  ) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/$id/verificar-cupo'),
        headers: await _headers,
        body: json.encode({'montoFactura': monto}),
      );

      if (response.statusCode == 200) {
        return json.decode(response.body);
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al verificar cupo');
    } catch (e) {
      wrapOrThrow(e, context: 'Error al verificar cupo');
    }
  }

  /// Obtener estadísticas de clientes
  Future<Map<String, dynamic>> obtenerEstadisticas() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/estadisticas'), headers: await _headers)
          .timeout(_timeout);

      if (response.statusCode == 200) {
        return json.decode(response.body);
      }

      throwBackendError(response.body, response.statusCode, prefix: 'Error al obtener estadísticas');
    } catch (e) {
      wrapOrThrow(e, context: 'Error al obtener estadísticas');
    }
  }

  // ============================================
  // CARGA MASIVA DESDE EXCEL
  // ============================================

  /// Cargar clientes masivamente desde archivo Excel (usando bytes - para web)
  Future<Map<String, dynamic>> cargarClientesMasivosBytes(
    List<int> bytes,
    String fileName,
  ) async {
    try {
        
        
        

      var request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/carga-masiva'),
      );

      // Headers con token, sin Content-Type (multipart define su boundary)
      request.headers.addAll(await _headersMultipart);

      // El backend espera el campo 'file' no 'archivo'
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: fileName,
          contentType: MediaType(
            'application',
            'vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ),
        ),
      );

        
        

      // Enviar con timeout extendido (5 minutos para archivos grandes)
      var streamedResponse = await request.send().timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          throw Exception(
            'Timeout: El servidor tardó demasiado en responder. Intenta con un archivo más pequeño.',
          );
        },
      );

      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        invalidarCache();
        final data = json.decode(response.body);

        // El backend puede devolver errores como número o como lista
        var erroresData = data['errores'];
        List<dynamic> erroresList = [];
        int erroresCount = 0;

        if (erroresData is List) {
          erroresList = erroresData;
          erroresCount = erroresData.length;
        } else if (erroresData is int) {
          erroresCount = erroresData;
        }

        return {
          'success': data['success'] ?? true,
          'message': data['message'] ?? 'Clientes cargados exitosamente',
          'clientesCargados':
              data['creados'] ?? data['clientesCargados'] ?? data['total'] ?? 0,
          'actualizados': data['actualizados'] ?? 0,
          'totalProcesados': data['totalProcesados'] ?? 0,
          'errores': erroresList,
          'erroresCount': erroresCount,
          'tiempoMs': data['tiempoMs'] ?? 0,
        };
      }

      // Intentar parsear el error
      try {
        final errorData = json.decode(response.body);
        throw Exception(errorData['message'] ?? 'Error al cargar clientes');
      } catch (_) {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al cargar clientes');
      }
    } catch (e) {
        
      rethrow;
    }
  }

  /// Cargar clientes masivamente desde archivo Excel (usando path - para desktop/mobile)
  Future<Map<String, dynamic>> cargarClientesMasivosPath(
    String filePath,
  ) async {
    try {
        

      var request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/carga-masiva'),
      );

      // Headers con token, sin Content-Type (multipart define su boundary)
      request.headers.addAll(await _headersMultipart);

      // El backend espera el campo 'file' no 'archivo'
      request.files.add(await http.MultipartFile.fromPath('file', filePath));

        

      var streamedResponse = await request.send();
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200 || response.statusCode == 201) {
        invalidarCache();
        final data = json.decode(response.body);

        // El backend puede devolver errores como número o como lista
        var erroresData = data['errores'];
        List<dynamic> erroresList = [];
        int erroresCount = 0;

        if (erroresData is List) {
          erroresList = erroresData;
          erroresCount = erroresData.length;
        } else if (erroresData is int) {
          erroresCount = erroresData;
        }

        return {
          'success': data['success'] ?? true,
          'message': data['message'] ?? 'Clientes cargados exitosamente',
          'clientesCargados':
              data['creados'] ?? data['clientesCargados'] ?? data['total'] ?? 0,
          'actualizados': data['actualizados'] ?? 0,
          'totalProcesados': data['totalProcesados'] ?? 0,
          'errores': erroresList,
          'erroresCount': erroresCount,
          'tiempoMs': data['tiempoMs'] ?? 0,
        };
      }

      try {
        final errorData = json.decode(response.body);
        throw Exception(errorData['message'] ?? 'Error al cargar clientes');
      } catch (_) {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al cargar clientes');
      }
    } catch (e) {
        
      rethrow;
    }
  }
}
