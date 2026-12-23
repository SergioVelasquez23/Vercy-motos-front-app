import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vercy_motos/models/cliente.dart';
import 'package:vercy_motos/services/cliente_service.dart';

Map<String, dynamic> _cliente(String id) => {
      'id': id,
      'tipoPersona': 'natural',
      'tipoIdentificacion': 'CC',
      'numeroIdentificacion': id,
      'nombres': 'Cliente $id',
      'diasCredito': 0,
    };

void main() {
  setUp(ClienteService.invalidarCache);

  group('obtenerClientesPagina', () {
    test('pide la página con sus filtros y lee el total del servidor', () async {
      late Uri pedida;
      final cliente = MockClient((req) async {
        pedida = req.url;
        return http.Response(
          json.encode({
            'content': [_cliente('1'), _cliente('2')],
            'page': 2,
            'size': 50,
            'totalElements': 451,
            'totalPages': 10,
          }),
          200,
        );
      });

      final pagina = await http.runWithClient(
        () => ClienteService().obtenerClientesPagina(
          page: 2,
          size: 50,
          q: '  juan perez ',
          estado: 'activo',
        ),
        () => cliente,
      );

      expect(pedida.path, endsWith('/api/clientes/pagina'));
      expect(pedida.queryParameters, {
        'page': '2',
        'size': '50',
        'q': 'juan perez',
        'estado': 'activo',
      });
      expect(pagina.esPaginado, isTrue);
      expect(pagina.total, 451);
      expect(pagina.items.map((c) => c.id), ['1', '2']);
    });

    test('sin texto ni estado no manda esos parámetros', () async {
      late Uri pedida;
      final cliente = MockClient((req) async {
        pedida = req.url;
        return http.Response(
            json.encode({'content': [], 'totalElements': 0}), 200);
      });

      await http.runWithClient(
        () => ClienteService()
            .obtenerClientesPagina(page: 0, size: 50, q: '   '),
        () => cliente,
      );

      expect(pedida.queryParameters, {'page': '0', 'size': '50'});
    });

    test('si el backend aún no tiene el endpoint (404) trae la lista completa',
        () async {
      final rutas = <String>[];
      final cliente = MockClient((req) async {
        rutas.add(req.url.path);
        if (req.url.path.endsWith('/pagina')) {
          return http.Response('{"message":"Cliente no encontrado"}', 404);
        }
        return http.Response(
            json.encode([_cliente('1'), _cliente('2'), _cliente('3')]), 200);
      });

      final pagina = await http.runWithClient(
        () => ClienteService().obtenerClientesPagina(page: 0, size: 50),
        () => cliente,
      );

      expect(pagina.esPaginado, isFalse);
      expect(pagina.total, 3);
      expect(rutas.last, endsWith('/api/clientes'));
    });
  });

  group('caché de obtenerClientes', () {
    late int llamadas;
    late MockClient cliente;

    setUp(() {
      llamadas = 0;
      cliente = MockClient((req) async {
        if (req.method == 'GET') {
          llamadas++;
          return http.Response(json.encode([_cliente('1')]), 200);
        }
        return http.Response(json.encode(_cliente('9')), 201);
      });
    });

    test('dos lecturas seguidas hacen una sola petición', () async {
      await http.runWithClient(() async {
        final servicio = ClienteService();
        await servicio.obtenerClientes();
        await ClienteService().obtenerClientes();
        expect(servicio, isNotNull);
      }, () => cliente);
      expect(llamadas, 1);
    });

    test('dos lecturas simultáneas comparten la petición', () async {
      await http.runWithClient(
        () => Future.wait(
            [ClienteService().obtenerClientes(), ClienteService().obtenerClientes()]),
        () => cliente,
      );
      expect(llamadas, 1);
    });

    test('forzar va al servidor aunque haya copia', () async {
      await http.runWithClient(() async {
        await ClienteService().obtenerClientes();
        await ClienteService().obtenerClientes(forzar: true);
      }, () => cliente);
      expect(llamadas, 2);
    });

    test('crear un cliente invalida la copia', () async {
      await http.runWithClient(() async {
        final servicio = ClienteService();
        await servicio.obtenerClientes();
        await servicio.crearCliente(Cliente.fromJson(_cliente('9')));
        await servicio.obtenerClientes();
      }, () => cliente);
      expect(llamadas, 2);
    });

    test('quien modifica la lista devuelta no ensucia la copia', () async {
      await http.runWithClient(() async {
        final primera = await ClienteService().obtenerClientes();
        primera.clear();
        final segunda = await ClienteService().obtenerClientes();
        expect(segunda, hasLength(1));
      }, () => cliente);
    });
  });
}
