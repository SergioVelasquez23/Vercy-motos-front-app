import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vercy_motos/models/factura.dart';
import 'package:vercy_motos/models/pedido.dart';
import 'package:vercy_motos/services/documentos_cache.dart';
import 'package:vercy_motos/services/pedido_service.dart';

Pedido _pedido(int n) => Pedido(
      id: 'p$n',
      fecha: DateTime(2026, 1, 1).add(Duration(minutes: n)),
      tipo: TipoPedido.normal,
      mesa: 'LOCAL',
      mesero: 'test',
      items: const [],
      total: 1000.0 + n,
      estado: EstadoPedido.pagado,
    );

/// Backend falso que respeta `page`/`size` (tope 200, como el real) sobre
/// [totalEnServidor] pedidos, y registra cada petición.
class _Backend {
  _Backend(this.totalEnServidor, {this.paginado = true});

  final int totalEnServidor;
  final bool paginado;
  final peticiones = <({int page, int size})>[];
  int facturasPedidas = 0;
  Object? falla;
  Completer<void>? compuerta;

  Future<PaginaDocumentos> pagina({
    required int page,
    required int size,
    DateTime? desde,
    bool incluirLocales = false,
  }) async {
    peticiones.add((page: page, size: size));
    if (compuerta != null) await compuerta!.future;
    if (falla != null) throw falla!;
    if (!paginado) {
      // Backend viejo: ignora page/size y devuelve todo.
      final todos = List.generate(totalEnServidor, _pedido);
      return PaginaDocumentos(todos, todos.length, false);
    }
    final efectivo = size > 200 ? 200 : size;
    final desdeIdx = page * efectivo;
    final hastaIdx = (desdeIdx + efectivo).clamp(0, totalEnServidor);
    final items = desdeIdx >= totalEnServidor
        ? <Pedido>[]
        : List.generate(hastaIdx - desdeIdx, (i) => _pedido(desdeIdx + i));
    return PaginaDocumentos(items, totalEnServidor, true);
  }

  Future<List<Factura>> facturas() async {
    facturasPedidas++;
    return const [];
  }

  DocumentosCache cache() => DocumentosCache.paraPruebas(
        traerPagina: pagina,
        traerFacturas: facturas,
      );
}

void main() {
  group('size <= 200: una sola petición', () {
    test('pasa page y size tal cual', () async {
      final b = _Backend(500);
      final c = b.cache();
      await c.cargar(page: 2, size: 50);
      expect(b.peticiones, [(page: 2, size: 50)]);
      expect(c.pedidosPagados.length, 50);
      expect(c.totalPedidos, 500);
      expect(c.esPaginado, isTrue);
    });

    test('size == 200 (el tope) no recorre páginas', () async {
      final b = _Backend(500);
      final c = b.cache();
      await c.cargar(page: 0, size: 200);
      expect(b.peticiones.length, 1);
      expect(c.pedidosPagados.length, 200);
    });
  });

  group('size > 200 (modo "traer todo"): recorre páginas de 200', () {
    test('450 pedidos → páginas 0,1,2 y los junta todos', () async {
      final b = _Backend(450);
      final c = b.cache();
      await c.cargar(page: 0, size: 100000);
      expect(b.peticiones, [
        (page: 0, size: 200),
        (page: 1, size: 200),
        (page: 2, size: 200),
      ]);
      expect(c.pedidosPagados.length, 450);
      expect(c.totalPedidos, 450);
      expect(c.esPaginado, isTrue);
      // Orden y sin duplicados: el pedido más viejo (p449) sí llega.
      expect(c.pedidosPagados.first.id, 'p0');
      expect(c.pedidosPagados.last.id, 'p449');
      expect(c.pedidosPagados.map((p) => p.id).toSet().length, 450);
    });

    test('total múltiplo de 200 no pide una página de más', () async {
      final b = _Backend(400);
      final c = b.cache();
      await c.cargar(page: 0, size: 1000);
      expect(b.peticiones.length, 2);
      expect(c.pedidosPagados.length, 400);
    });

    test('menos de 200 pedidos: una sola petición', () async {
      final b = _Backend(37);
      final c = b.cache();
      await c.cargar(page: 0, size: 1000);
      expect(b.peticiones.length, 1);
      expect(c.pedidosPagados.length, 37);
      expect(c.totalPedidos, 37);
    });

    test('servidor vacío: termina sin ciclo infinito', () async {
      final b = _Backend(0);
      final c = b.cache();
      await c.cargar(page: 0, size: 1000);
      expect(b.peticiones.length, 1);
      expect(c.pedidosPagados, isEmpty);
    });

    test('backend que no pagina: usa lo que devolvió y no sigue pidiendo', () async {
      final b = _Backend(350, paginado: false);
      final c = b.cache();
      await c.cargar(page: 0, size: 1000);
      expect(b.peticiones.length, 1);
      expect(c.pedidosPagados.length, 350);
      expect(c.esPaginado, isFalse);
    });
  });

  group('errores', () {
    test('si falla la carga de pedidos no lanza y deja la lista vacía', () async {
      final b = _Backend(10)..falla = Exception('sin red');
      final c = b.cache();
      await c.cargar(page: 0, size: 50);
      expect(c.pedidosPagados, isEmpty);
      expect(c.totalPedidos, 0);
      expect(c.esPaginado, isFalse);
    });

    test('si falla a mitad del recorrido, no deja una lista parcial', () async {
      var llamadas = 0;
      final c = DocumentosCache.paraPruebas(
        traerPagina: ({required page, required size, desde, incluirLocales = false}) async {
          llamadas++;
          if (page == 1) throw Exception('timeout');
          return PaginaDocumentos(List.generate(200, _pedido), 450, true);
        },
        traerFacturas: () async => const [],
      );
      await c.cargar(page: 0, size: 1000);
      expect(llamadas, 2);
      expect(c.pedidosPagados, isEmpty,
          reason: 'mostrar 200 de 450 como si fueran todos sería engañoso');
    });
  });

  group('caché', () {
    test('la segunda carga igual no vuelve a la red', () async {
      final b = _Backend(30);
      final c = b.cache();
      await c.cargar(page: 0, size: 50);
      await c.cargar(page: 0, size: 50);
      expect(b.peticiones.length, 1);
      expect(b.facturasPedidas, 1);
    });

    test('forzar y cambiar de página sí piden de nuevo', () async {
      final b = _Backend(30);
      final c = b.cache();
      await c.cargar(page: 0, size: 10);
      await c.cargar(page: 0, size: 10, forzar: true);
      expect(b.peticiones.length, 2);
      await c.cargar(page: 1, size: 10);
      expect(b.peticiones.length, 3);
    });

    test('invalidar() obliga a recargar', () async {
      final b = _Backend(30);
      final c = b.cache();
      await c.cargar(page: 0, size: 10);
      c.invalidar();
      expect(c.pedidosPagados, isEmpty);
      await c.cargar(page: 0, size: 10);
      expect(b.peticiones.length, 2);
    });

    test('llamadas concurrentes a la misma página comparten una petición', () async {
      final b = _Backend(30)..compuerta = Completer<void>();
      final c = b.cache();
      final f1 = c.cargar(page: 0, size: 10);
      final f2 = c.cargar(page: 0, size: 10);
      b.compuerta!.complete();
      await Future.wait([f1, f2]);
      expect(b.peticiones.length, 1);
    });

    test('las facturas solo se piden en la página 0', () async {
      final b = _Backend(30);
      final c = b.cache();
      await c.cargar(page: 1, size: 10);
      expect(b.facturasPedidas, 0);
      await c.cargar(page: 0, size: 10);
      expect(b.facturasPedidas, 1);
    });
  });
}
