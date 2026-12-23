import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/constants.dart';
import '../models/user.dart';
import '../models/role.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: uri_does_not_exist
import 'dart:html'
    if (dart.library.io) 'package:vercy_motos/utils/html_stub.dart'
    as html;
import '../utils/api_error.dart';

class UserService {
  static String get baseUrl => kDynamicBackendUrl;
  static const _timeout = Duration(seconds: 30);
  final storage = FlutterSecureStorage();

  // Obtener token del storage
  Future<String?> _getToken() async {
    try {
      if (kIsWeb) {
        return html.window.localStorage['jwt_token'];
      } else {
        return await storage.read(key: 'jwt_token');
      }
    } catch (e) {
        
      return null;
    }
  }

  // Obtener roles de un usuario por su ID
  Future<List<Role>> getRolesByUserId(String userId) async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final response = await http.get(
        Uri.parse('$baseUrl/api/usersroles/user/$userId'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(_timeout);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data = decoded is Map ? decoded['data'] : decoded;
        if (data is List) {
          return data.map((json) => Role.fromJson(json)).toList();
        } else {
          throw Exception('Respuesta inesperada del backend: $decoded');
        }
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al obtener roles');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error de conexión');
    }
  }

  // Obtener todos los usuarios
  Future<List<User>> getUsers() async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final response = await http.get(
        Uri.parse('$baseUrl/api/users'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(_timeout);
      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        if (decoded is List) {
          return decoded.map((json) => User.fromJson(json)).toList();
        } else if (decoded is Map) {
          if (decoded.containsKey('data') && decoded['data'] is List) {
            return (decoded['data'] as List)
                .map((json) => User.fromJson(json))
                .toList();
          } else if (decoded.containsKey('error')) {
            throw Exception('Error del backend: ${decoded['error']}');
          } else {
            throw Exception('Respuesta inesperada del backend: $decoded');
          }
        } else {
          throw Exception('Respuesta inesperada del backend: $decoded');
        }
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al cargar usuarios');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error de conexión');
    }
  }

  // Obtener usuario por ID
  Future<User?> getUserById(String id) async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final response = await http.get(
        Uri.parse('$baseUrl/api/users/$id'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(_timeout);
      if (response.statusCode == 200) {
        return User.fromJson(json.decode(response.body));
      } else if (response.statusCode == 404) {
        return null;
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al obtener usuario');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error de conexión');
    }
  }

  // Crear nuevo usuario. Devuelve true si se creó al instante (lo pide un SUPERADMIN) y false si quedó como
  // solicitud pendiente: un SUPERADMIN debe autorizarla desde la campana y hasta entonces el usuario no existe.
  Future<bool> createUser(User user) async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final response = await http.post(
        Uri.parse('$baseUrl/api/users'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode(user.toJsonCreate()),
      ).timeout(_timeout);
      if (response.statusCode == 201 || response.statusCode == 200) {
        return true;
      } else if (response.statusCode == 202) {
        return false;
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al crear usuario');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error al crear usuario');
    }
  }

  // Actualizar usuario
  Future<User> updateUser(User user) async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final payload = user.toJsonUpdate();
                        final response = await http.put(
        Uri.parse('$baseUrl/api/users/${user.id}'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode(payload),
      ).timeout(_timeout);
      if (response.statusCode == 200) {
        return User.fromJson(json.decode(response.body));
      } else {
        throwBackendError(response.body, response.statusCode, prefix: 'Error al actualizar usuario');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error al actualizar usuario');
    }
  }

  // Eliminar usuario. El backend lo DESACTIVA (no borra el registro) y exige rol ADMIN/SUPERADMIN;
  // si falla se lanza el error para que la pantalla lo muestre en vez de dar el éxito por hecho.
  Future<void> deleteUser(String id) async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final response = await http.delete(
        Uri.parse('$baseUrl/api/users/$id'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(_timeout);
      if (response.statusCode != 200 && response.statusCode != 204) {
        throwBackendError(response.body, response.statusCode, prefix: 'No se pudo eliminar el usuario');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error al eliminar usuario');
    }
  }

  // Reactivar un usuario desactivado (PUT /api/users/{id}/reactivar, solo ADMIN/SUPERADMIN).
  Future<void> reactivateUser(String id) async {
    try {
      final token = await _getToken();
      if (token == null) {
        throw Exception('Token no encontrado');
      }
      final response = await http.put(
        Uri.parse('$baseUrl/api/users/$id/reactivar'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(_timeout);
      if (response.statusCode != 200) {
        throwBackendError(response.body, response.statusCode, prefix: 'No se pudo reactivar el usuario');
      }
    } catch (e) {
      wrapOrThrow(e, context: 'Error al reactivar usuario');
    }
  }

}
