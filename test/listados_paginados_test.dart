import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vercy_motos/services/factura_compra_service.dart';
import 'package:vercy_motos/services/pagina_servidor.dart';
import 'package:vercy_motos/services/pedido_asesor_service.dart';

http.Response _pagina(List<Map<String, dynamic>> content, int total) =>
    http.Response(
      json.encode({
        'content': content,
        'page': 0,
        'size': 50,
        'totalElements': total,
        'totalPages': 1,
      }),
      200,
    );

Map<String, dynamic> _pedidoAsesor(String id) => {
      'id': id,
      'clienteNombre': 'Cliente $id',
      'asesorNombre': 'Asesor',
      'items': [],
      'estado': 'PENDIENTE',
      'fechaCreacion': '2026-12-23T10:00:00',
    };

void main() {
  // PedidoAsesorService lee el token del almacenamiento seguro.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('pedirPaginaServidor', () {
    test('lee los elementos y el total', () async {
      final pagina = await http.runWithClient(
        () => pedirPaginaServidor(
          Uri.parse('http://x/api/algo/pagina'),
          (j) => j['id'] as String,
          contextoError: 'Error',
        ),
        () => MockClient((_) async => _pagina([
              {'id': 'a'},
              {'id': 'b'},
            ], 120)),
      );
      expect(pagina!.items, ['a', 'b']);
      expect(pagina.total, 120);
      expect(pagina.esPaginado, isTrue);
    });

    test('404 (backend sin el endpoint) y 403 (rol sin permiso) dan null', () async {
      for (final codigo in [404, 403]) {
        final pagina = await http.runWithClient(
          () => pedirPaginaServidor(
            Uri.parse('http://x/api/algo/pagina'),
            (j) => j,
            contextoError: 'Error',
          ),
          () => MockClient((_) async => http.Response('', codigo)),
        );
        expect(pagina, isNull, reason: 'código $codigo');
      }
    });

    test('un error del servidor se muestra, no se convierte en lista vacía', () async {
      expect(
        http.runWithClient(
          () => pedirPaginaServidor(
            Uri.parse('http://x/api/algo/pagina'),
            (j) => j,
            contextoError: 'Error',
          ),
          () => MockClient((_) async => http.Response('{"message":"falló"}', 500)),
        ),
        throwsA(anything),
      );
    });

    test('parametrosPagina quita los filtros vacíos', () {
      expect(parametrosPagina(1, 50, {'q': '  ', 'estado': null, 'tipo': ' LOCAL '}), {
        'page': '1',
        'size': '50',
        'tipo': 'LOCAL',
      });
    });
  });

  group('pedidos de asesor', () {
    test('pide la página con estado y asesor; TODOS no filtra', () async {
      final pedidas = <Uri>[];
      final pagina = await http.runWithClient(
        () => PedidoAsesorService().obtenerPedidosPagina(
          page: 1,
          size: 30,
          estado: 'TODOS',
          asesorId: 'u1',
        ),
        () => MockClient((req) async {
          pedidas.add(req.url);
          return _pagina([_pedidoAsesor('p1')], 31);
        }),
      );
      expect(pedidas.single.path, endsWith('/api/pedidos-asesor/pagina'));
      expect(pedidas.single.queryParameters,
          {'page': '1', 'size': '30', 'asesorId': 'u1'});
      expect(pagina.items.single.id, 'p1');
      expect(pagina.total, 31);
    });

    test('con un backend sin /pagina usa la lista completa', () async {
      final pagina = await http.runWithClient(
        () => PedidoAsesorService()
            .obtenerPedidosPagina(page: 0, size: 30, estado: 'PENDIENTE'),
        () => MockClient((req) async {
          if (req.url.path.endsWith('/pagina')) return http.Response('', 404);
          expect(req.url.queryParameters['estado'], 'PENDIENTE');
          return http.Response(
              json.encode([_pedidoAsesor('a'), _pedidoAsesor('b')]), 200);
        }),
      );
      expect(pagina.esPaginado, isFalse);
      expect(pagina.items.length, 2);
    });

    test('un error al listar se muestra, no se vuelve una lista vacía', () async {
      expect(
        http.runWithClient(
          () => PedidoAsesorService().listarPedidos(),
          () => MockClient((_) async => http.Response('{"message":"caído"}', 500)),
        ),
        throwsA(anything),
      );
    });
  });

  group('compras', () {
    test('manda filtros, fechas y orden al servidor', () async {
      late Uri pedida;
      await http.runWithClient(
        () => FacturaCompraService().obtenerComprasPagina(
          page: 0,
          size: 50,
          proveedor: 'motos',
          producto: '',
          desde: DateTime(2026, 12, 1),
          hasta: DateTime(2026, 12, 23, 23, 59, 59),
          soloCredito: true,
          orden: 'mayor',
        ),
        () => MockClient((req) async {
          pedida = req.url;
          return _pagina([], 0);
        }),
      );
      expect(pedida.path, endsWith('/api/facturas-compras/pagina'));
      expect(pedida.queryParameters['proveedor'], 'motos');
      expect(pedida.queryParameters.containsKey('producto'), isFalse);
      expect(pedida.queryParameters['desde'], startsWith('2026-12-01T00:00:00'));
      expect(pedida.queryParameters['hasta'], startsWith('2026-12-23T23:59:59'));
      expect(pedida.queryParameters['soloCredito'], 'true');
      expect(pedida.queryParameters['orden'], 'mayor');
    });
  });
}
