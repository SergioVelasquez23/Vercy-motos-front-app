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

  group('buscador de clientes (sugerirClientes)', () {
    bool porDocumento(Cliente c, String q) =>
        c.numeroIdentificacion.toLowerCase().contains(q);

    test('si la lista local tiene al cliente no va al servidor', () async {
      var llamadas = 0;
      final cliente = MockClient((req) async {
        llamadas++;
        return http.Response('[]', 200);
      });
      final locales = [Cliente.fromJson(_cliente('1053'))];

      final r = await http.runWithClient(
        () => ClienteService().sugerirClientes('105', locales, porDocumento),
        () => cliente,
      );

      expect(r.map((c) => c.id), ['1053']);
      expect(llamadas, 0);
    });

    test('lista vacía (no cargó): busca la cédula en /pagina con límite',
        () async {
      late Uri pedida;
      final cliente = MockClient((req) async {
        pedida = req.url;
        return http.Response(
            json.encode({'content': [_cliente('1053')], 'totalElements': 1}),
            200);
      });

      final r = await http.runWithClient(
        () => ClienteService().sugerirClientes(' 1053 ', const [], porDocumento),
        () => cliente,
      );

      expect(pedida.path, endsWith('/api/clientes/pagina'));
      expect(pedida.queryParameters, {'page': '0', 'size': '15', 'q': '1053'});
      expect(r.map((c) => c.id), ['1053']);
    });

    test('backend viejo (404 en /pagina): usa /buscar y recorta al límite',
        () async {
      final rutas = <String>[];
      final cliente = MockClient((req) async {
        rutas.add(req.url.path);
        if (req.url.path.endsWith('/pagina')) {
          return http.Response('{"message":"Cliente no encontrado"}', 404);
        }
        return http.Response(
            json.encode(List.generate(40, (i) => _cliente('105$i'))), 200);
      });

      final r = await http.runWithClient(
        () => ClienteService().sugerirClientes('105', const [], porDocumento),
        () => cliente,
      );

      expect(rutas.last, endsWith('/api/clientes/buscar'));
      expect(r, hasLength(15));
    });

    test('con menos de 3 letras no va al servidor', () async {
      var llamadas = 0;
      final cliente = MockClient((req) async {
        llamadas++;
        return http.Response('[]', 200);
      });

      final r = await http.runWithClient(
        () => ClienteService().sugerirClientes('10', const [], porDocumento),
        () => cliente,
      );

      expect(r, isEmpty);
      expect(llamadas, 0);
    });

    test('un error del servidor da lista vacía en vez de romper el campo',
        () async {
      final cliente = MockClient((req) async => http.Response('boom', 500));

      final r = await http.runWithClient(
        () => ClienteService().sugerirClientes('1053', const [], porDocumento),
        () => cliente,
      );

      expect(r, isEmpty);
    });
  });

  group('cliente escrito a mano (resolverClienteEscrito)', () {
    test('soloDocumento reconoce cédulas y NIT, no nombres', () {
      expect(ClienteService.soloDocumento('1104700225'), '1104700225');
      expect(ClienteService.soloDocumento(' 1.104.700.225 '), '1104700225');
      expect(ClienteService.soloDocumento('CC 1104700225'), '1104700225');
      expect(ClienteService.soloDocumento('NIT 900123456-7'), '900123456');
      expect(ClienteService.soloDocumento('Juan Pérez'), isNull);
      expect(ClienteService.soloDocumento('1234'), isNull);
      expect(ClienteService.soloDocumento('CONSUMIDOR FINAL'), isNull);
    });

    test('una cédula se busca exacta por documento', () async {
      final rutas = <String>[];
      final cliente = MockClient((req) async {
        rutas.add(req.url.path);
        return http.Response(
            json.encode({..._cliente('1104700225'), 'nombres': 'Juan'}), 200);
      });

      final c = await http.runWithClient(
        () => ClienteService().resolverClienteEscrito('1.104.700.225'),
        () => cliente,
      );

      expect(rutas, [endsWith('/api/clientes/documento/1104700225')]);
      expect(c?.nombres, 'Juan');
    });

    test('cédula sin cliente: no acepta el primero que contenga los dígitos',
        () async {
      final cliente = MockClient((req) async {
        if (req.url.path.contains('/documento/')) {
          return http.Response('{"message":"no"}', 404);
        }
        // /buscar devuelve a alguien cuyo teléfono contiene esos dígitos.
        return http.Response(
            json.encode([
              {..._cliente('555'), 'telefono': '3001104700225'}
            ]),
            200);
      });

      final c = await http.runWithClient(
        () => ClienteService().resolverClienteEscrito('1104700225'),
        () => cliente,
      );

      expect(c, isNull);
    });

    test('un nombre usa la coincidencia exacta', () async {
      final cliente = MockClient((req) async => http.Response(
          json.encode([
            {..._cliente('1'), 'nombres': 'Ana María'},
            {..._cliente('2'), 'nombres': 'Ana'},
          ]),
          200));

      final c = await http.runWithClient(
        () => ClienteService().resolverClienteEscrito('ana'),
        () => cliente,
      );

      expect(c?.id, '2');
    });

    test('CONSUMIDOR FINAL o vacío no busca', () async {
      var llamadas = 0;
      final cliente = MockClient((req) async {
        llamadas++;
        return http.Response('[]', 200);
      });
      await http.runWithClient(() async {
        expect(await ClienteService().resolverClienteEscrito('CONSUMIDOR FINAL'),
            isNull);
        expect(await ClienteService().resolverClienteEscrito('  '), isNull);
      }, () => cliente);
      expect(llamadas, 0);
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
