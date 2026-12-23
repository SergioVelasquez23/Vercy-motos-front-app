import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../widgets/common/skeleton_list.dart';
import '../data/facturas_reconstruidas_manual.dart';
import '../models/cliente.dart';
import '../models/factura.dart';
import '../models/pedido.dart';
import '../models/item_pedido.dart';
import '../models/negocio_info.dart';
import '../providers/datos_cache_provider.dart';
import '../services/cliente_service.dart';
import '../services/excel_export_service.dart';
import '../services/pedido_service.dart';
import '../services/pdf_service.dart';
import '../services/negocio_info_service.dart';
import '../services/matias_service.dart';
import '../services/documento_service.dart';
import '../services/documentos_cache.dart';
import '../providers/user_provider.dart';
import '../widgets/facturizacion/confirmacion_dian_dialog.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';
import '../utils/pagination_mixin.dart';
import '../widgets/common/screen_header.dart';
import '../utils/currency_utils.dart';
import '../utils/api_error.dart';
import '../utils/dialogs_helper.dart';
import '../utils/snackbar_helper.dart';
import '../config/constants.dart';

class FacturasListScreen extends StatefulWidget {
  final String? filtroInicial;
  const FacturasListScreen({super.key, this.filtroInicial});

  @override
  _FacturasListScreenState createState() => _FacturasListScreenState();
}

class _FacturasListScreenState extends State<FacturasListScreen> with PaginacionMixin<FacturasListScreen> {
  // Estos documentos son de una sola línea: caben muchos por página y el
  // backend ya filtra a solo documentos DIAN, así que cada página va llena.
  // Arranca en 50/pág para que la primera carga sea más rápida; el dropdown
  // ofrece hasta 200 (tope del backend) para revisar tandas grandes.
  @override
  int get itemsPorPaginaPorDefecto => 50;

  final PedidoService _pedidoService = PedidoService();
  final PDFService _pdfService = PDFService();
  final NegocioInfoService _negocioInfoService = NegocioInfoService();
  final ClienteService _clienteService = ClienteService();

  final TextEditingController _filtroNumeroController = TextEditingController();
  final TextEditingController _filtroClienteController = TextEditingController();
  final TextEditingController _filtroOrdenController = TextEditingController();

  List<Factura> _facturas = [];
  List<Pedido> _pedidosPagados = [];
  List<dynamic> _documentosFiltrados = []; // Puede ser Factura o Pedido
  bool _isLoading = false;

  // Paginación de servidor: true cuando el backend respetó page/size en
  // GET /api/documentos/todos/pagados. Si es false se pagina en cliente
  // sobre la lista completa (comportamiento anterior).
  bool _esPaginado = false;
  int _serverTotal = 0;

  // Modo "traer todo en una página": se activa al abrir con un filtro
  // directo desde Informes (widget.filtroInicial), para que la búsqueda
  // recorra todo el histórico y no solo la página visible.
  late final bool _modoCompleto =
      widget.filtroInicial != null && widget.filtroInicial!.isNotEmpty;
  static const int _sizeCompleto = 100000;

  bool get _hayFiltroActivo =>
      _filtroNumero.isNotEmpty ||
      _filtroCliente.isNotEmpty ||
      _filtroTipo.isNotEmpty ||
      _mostrarLocales;

  // IDs de pedidos con una emisión de factura electrónica en curso: evita
  // doble clic / doble envío a la DIAN mientras la petición está en vuelo.
  final Set<String> _emitiendoFE = {};

  // Contador de documentos consumidos en Matias (-1 = no cargado / error)
  int _cantidadDocumentosMatias = -1;
  bool _cargandoCantidadMatias = false;

  // Filtros
  String _filtroTipo = ''; // 🔥 Mostrar TODOS los documentos por defecto
  String _filtroNumero = '';
  String _filtroCliente = '';
  String _filtroOrden = '';

  // Los Pedidos con tipoFactura == 'LOCAL' son ventas de mostrador que nunca
  // se reportan a la DIAN (ni como FE ni como Documento POS real). Se
  // ocultan por defecto y solo se muestran si el usuario los pide
  // explícitamente con el botón "Mostrar locales".
  bool _mostrarLocales = false;

  @override
  void initState() {
    super.initState();
    // Si viene con filtro desde informes, pre-aplicarlo
    if (widget.filtroInicial != null && widget.filtroInicial!.isNotEmpty) {
      _filtroNumero = widget.filtroInicial!;
      _filtroNumeroController.text = _filtroNumero;
      // Llegamos desde Informes con un ID exacto: no ocultar las ventas LOCAL
      // (antes del corte DIAN o tipo LOCAL), si no el documento "no existe".
      _mostrarLocales = true;
      _cargarPedidoDirecto(widget.filtroInicial!);
    }
    _cargarDocumentos();
    _cargarCantidadMatias();
  }

  // true cuando la lista completa ya llegó: evita que la respuesta rápida del
  // pedido suelto pise a la lista si llega después.
  bool _listaCompletaCargada = false;

  /// Al abrir desde Informes con un ID, traer ese pedido directo (1 petición)
  /// y mostrarlo ya, mientras la lista completa (varias páginas) sigue
  /// cargando en segundo plano.
  Future<void> _cargarPedidoDirecto(String id) async {
    try {
      final pedido = await _pedidoService.getPedidoById(id);
      if (!mounted || pedido == null || _listaCompletaCargada) return;
      setState(() {
        _pedidosPagados = [pedido];
        _isLoading = false;
        _aplicarFiltros();
      });
    } catch (e) {
      appLog('⚠️ _cargarPedidoDirecto: $e');
    }
  }

  Future<void> _cargarCantidadMatias() async {
    if (!mounted) return;
    setState(() => _cargandoCantidadMatias = true);
    try {
      final total = await MatiasService.obtenerCantidadDocumentos();
      if (!mounted) return;
      setState(() {
        _cantidadDocumentosMatias = total;
        _cargandoCantidadMatias = false;
      });
    } catch (e) {
      appLog('❌ _cargarCantidadMatias: $e');
      if (mounted) setState(() => _cargandoCantidadMatias = false);
    }
  }

  @override
  void dispose() {
    _filtroNumeroController.dispose();
    _filtroClienteController.dispose();
    _filtroOrdenController.dispose();
    super.dispose();
  }

  /// Carga la página actual desde [DocumentosCache]. Si esa página ya está
  /// cacheada y fresca, la pantalla aparece al instante; [forzar] la salta y
  /// vuelve a la red (botón "Actualizar" y tras cobrar/emitir un documento).
  Future<void> _cargarDocumentos({bool forzar = false}) async {
    final cache = DocumentosCache.instance;
    final size = _modoCompleto ? _sizeCompleto : itemsPorPagina;
    final page = _modoCompleto ? 0 : paginaActual;

    // Spinner de pantalla completa solo si no hay nada pintado todavía.
    if (_documentosFiltrados.isEmpty || forzar) {
      setState(() => _isLoading = true);
    }
    try {
      await cache.cargar(
        page: page,
        size: size,
        // El backend devuelve solo documentos DIAN (POS + FE) desde esta fecha
        // — lo que esta pantalla muestra — salvo que se pidan también locales.
        desde: _fechaCorteDian,
        incluirLocales: _mostrarLocales,
        forzar: forzar,
      );

      // Las facturas tradicionales solo se muestran en la primera página.
      final facturas = page == 0 ? cache.facturas : const <Factura>[];
      final pedidos = List<Pedido>.from(cache.pedidosPagados)
        ..sort((a, b) {
          final fa = a.fechaPago ?? a.fecha;
          final fb = b.fechaPago ?? b.fecha;
          return fb.compareTo(fa);
        });

      appLog('📄 Facturas: ${facturas.length} · 🎯 pedidos página: ${pedidos.length}');

      if (!mounted) return;
      _listaCompletaCargada = true;
      setState(() {
        _facturas = facturas;
        _pedidosPagados = pedidos;
        // En modo completo se pagina en cliente aunque el backend haya
        // paginado (pedimos todo en una sola página a propósito).
        _esPaginado = cache.esPaginado && !_modoCompleto;
        _serverTotal = cache.totalPedidos;
        _aplicarFiltros();
      });
    } catch (e) {
      appLog('❌ Error cargando documentos: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error al cargar documentos: ${errorMessage(e)}')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// La [PaginacionMixin] llama esto al cambiar de página o de tamaño. Con
  /// paginación de servidor hay que volver a pedir la página; con paginación
  /// cliente-side la lista completa ya está en memoria y no hay nada que hacer
  /// (el setState del mixin redibuja y `paginarLista` corta).
  @override
  void onCambioPagina() {
    if (_esPaginado) _cargarDocumentos();
  }

  /// Muestra u oculta las ventas locales de mostrador. Cambia lo que pide el
  /// backend (`incluirLocales`), así que hay que invalidar el caché, volver a
  /// la página 0 y recargar.
  void _alternarMostrarLocales(bool mostrar) {
    if (_mostrarLocales == mostrar) return;
    setState(() => _mostrarLocales = mostrar);
    DocumentosCache.instance.invalidar();
    resetPagina();
    _cargarDocumentos(forzar: true);
  }

  /// El backend solo empezó a integrar realmente con la DIAN a partir de
  /// esta fecha. Cualquier Pedido anterior, aunque haya quedado marcado como
  /// `tipoFactura == 'FACTURA'`/`'POS'`, nunca llegó de verdad a la DIAN —
  /// se trata como venta local sin importar la etiqueta que tenga.
  static final DateTime _fechaCorteDian = DateTime(2026, 7, 3);

  /// Clasifica un Pedido según `tipoFactura`: 'FACTURA' -> Factura
  /// Electrónica emitida ante la DIAN ('FE'), 'POS' -> Documento POS real
  /// (también ante la DIAN, vía terminal/datafono Matías), cualquier otro
  /// valor (por defecto 'LOCAL') -> venta de mostrador puramente interna,
  /// nunca reportada a la DIAN.
  String _categoriaPedido(Pedido pedido) {
    final fecha = pedido.fechaPago ?? pedido.fecha;
    if (fecha.isBefore(_fechaCorteDian)) {
      return 'LOCAL';
    }
    switch (pedido.tipoFactura) {
      case 'FACTURA':
        return 'FE';
      case 'POS':
        return 'POS';
      default:
        return 'LOCAL';
    }
  }

  void _aplicarFiltros() {
    List<dynamic> documentos = [];

    // Las Factura tradicionales (GET /api/facturas) NO se muestran como filas
    // propias: toda venta FE ya aparece aquí como su Pedido (categoría FE,
    // "PAGADO"), y la Factura gemela que crea crearFacturaDesdeAutoIncrement no
    // trae 'estadoPago' ni 'fechaCreacion' en el payload, así que el front la
    // pintaba siempre como PENDIENTE / Abono $0 / Saldo=Total / Expedición N/A
    // — una copia duplicada y engañosa de una venta ya cobrada.
    // _facturas se sigue cargando: _exportarExcel lo usa como lookup por
    // pedidoId para resolver el número real de FE.

    appLog(
      '🔍 Filtros actuales - Tipo: "$_filtroTipo", Número: "$_filtroNumero", Cliente: "$_filtroCliente"',
    );
    
    // Agregar pedidos pagados filtrados (POS, FE, LOCAL o todos)
    if (_filtroTipo.isEmpty || _filtroTipo == 'POS' || _filtroTipo == 'FE') {
      for (var pedido in _pedidosPagados) {
        final categoria = _categoriaPedido(pedido);
        if (!_mostrarLocales && categoria == 'LOCAL') continue;
        if (_filtroTipo == 'POS' && categoria != 'POS') continue;
        if (_filtroTipo == 'FE' && categoria != 'FE') continue;
        if (_filtroNumero.isNotEmpty) {
          if (!pedido.id.toLowerCase().contains(_filtroNumero.toLowerCase())) {
            continue;
          }
        }
        if (_filtroCliente.isNotEmpty) {
          final cliente = pedido.cliente ?? 'CONSUMIDOR FINAL';
          if (!cliente.toLowerCase().contains(_filtroCliente.toLowerCase())) {
            continue;
          }
        }
        documentos.add(pedido);
      }
    }

    appLog('📋 Documentos finales después de filtros: ${documentos.length}');

    // Ordenar por fecha descendente
    documentos.sort((a, b) {
      DateTime fechaA;
      DateTime fechaB;

      if (a is Factura) {
        fechaA = a.fechaCreacion ?? DateTime(1970);
      } else if (a is Pedido) {
        fechaA = a.fechaPago ?? a.fecha;
      } else {
        fechaA = DateTime(1970);
      }

      if (b is Factura) {
        fechaB = b.fechaCreacion ?? DateTime(1970);
      } else if (b is Pedido) {
        fechaB = b.fechaPago ?? b.fecha;
      } else {
        fechaB = DateTime(1970);
      }

      return fechaB.compareTo(fechaA);
    });

    setState(() {
      _documentosFiltrados = documentos;
    });

    appLog(
      '✅ _documentosFiltrados actualizado con ${_documentosFiltrados.length} elementos',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: _isLoading
                ? const SkeletonList(itemCount: 10)
                // 📱 Antes _buildFiltros() quedaba fijo arriba y solo la
                // tabla scrolleaba dentro de su propio Expanded — en un
                // celular eso tapaba media pantalla con los buscadores todo
                // el tiempo. Ahora todo va en un solo scroll vertical.
                : SingleChildScrollView(
                    child: Column(
                      children: [
                        _buildFiltros(),
                        _buildTable(),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return ScreenHeader(
      icon: Icons.description,
      title: 'Lista documentos',
      actions: [
        _buildContadorMatiasChip(),
        ScreenHeaderAction.primary(
          icon: Icons.refresh,
          label: 'Actualizar',
          mobileLabel: 'Actualizar',
          onPressed: () async {
            await _cargarDocumentos(forzar: true);
            await _cargarCantidadMatias();
            if (!mounted) return;
            showSuccessSnackBar(context, 'Lista actualizada', duration: Duration(seconds: 2));
          },
        ),
        ScreenHeaderAction.iconOnly(
          icon: _mostrarLocales ? Icons.visibility_off : Icons.visibility,
          tooltip: _mostrarLocales ? 'Ocultar locales' : 'Mostrar locales',
          color: AppTheme.secondary,
          onPressed: () => _alternarMostrarLocales(!_mostrarLocales),
        ),
        ScreenHeaderAction.warning(
          icon: Icons.clear,
          label: 'Limpiar filtros',
          mobileLabel: 'Limpiar',
          onPressed: () {
            final teniaLocales = _mostrarLocales;
            setState(() {
              _filtroTipo = '';
              _filtroNumero = '';
              _filtroCliente = '';
              _mostrarLocales = false;
              _aplicarFiltros();
            });
            // Si estaban visibles los locales, el backend traía otro conjunto:
            // hay que recargar sin ellos.
            if (teniaLocales) {
              DocumentosCache.instance.invalidar();
              resetPagina();
              _cargarDocumentos(forzar: true);
            }
            showSuccessSnackBar(context, 'Filtros limpiados', duration: Duration(seconds: 2));
          },
        ),
      ],
    );
  }

  Widget _buildContadorMatiasChip() {
    Widget contenido;
    if (_cargandoCantidadMatias) {
      contenido = const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
      );
    } else if (_cantidadDocumentosMatias < 0) {
      contenido = Icon(Icons.error_outline, color: Colors.white, size: 16);
    } else {
      contenido = Text(
        '$_cantidadDocumentosMatias',
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      );
    }

    return Tooltip(
      message: _cantidadDocumentosMatias < 0
          ? 'No se pudo consultar Matias'
          : 'Documentos usados en Matias',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _cargandoCantidadMatias ? null : _cargarCantidadMatias,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.secondary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.receipt_long, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              const Text(
                'Matias:',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              const SizedBox(width: 6),
              contenido,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFiltros() {
    final campoTipo = DropdownButtonFormField<String>(
      initialValue: _filtroTipo,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Tipo',
        labelStyle: TextStyle(color: Colors.grey),
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
      ),
      dropdownColor: Theme.of(context).colorScheme.surface,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      items: [
        DropdownMenuItem(value: 'POS', child: Text('POS')),
        DropdownMenuItem(value: 'FE', child: Text('FE')),
        DropdownMenuItem(value: '', child: Text('Todos')),
      ],
      onChanged: (value) {
        setState(() {
          _filtroTipo = value ?? '';
          _aplicarFiltros();
        });
      },
    );

    final campoNumero = TextField(
      controller: _filtroNumeroController,
      decoration: InputDecoration(
        labelText: 'N. Pos',
        labelStyle: TextStyle(color: Colors.grey),
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
      ),
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      onChanged: (value) {
        setState(() {
          _filtroNumero = value;
          _aplicarFiltros();
        });
      },
    );

    final campoCliente = TextField(
      controller: _filtroClienteController,
      decoration: InputDecoration(
        labelText: 'Nombre cliente',
        labelStyle: TextStyle(color: Colors.grey),
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
      ),
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      onChanged: (value) {
        setState(() {
          _filtroCliente = value;
          _aplicarFiltros();
        });
      },
    );

    final campoOrden = TextField(
      controller: _filtroOrdenController,
      decoration: InputDecoration(
        labelText: 'Orden',
        labelStyle: TextStyle(color: Colors.grey),
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
      ),
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      onChanged: (value) {
        setState(() {
          _filtroOrden = value;
        });
      },
    );

    final botonOtros = PopupMenuButton<String>(
      onSelected: (value) async {
        if (value == 'exportar_excel') {
          _exportarExcel();
        } else if (value == 'limpiar_filtros') {
          setState(() {
            _filtroNumeroController.clear();
            _filtroClienteController.clear();
            _filtroOrdenController.clear();

            _filtroNumero = '';
            _filtroCliente = '';
            _filtroOrden = '';
            _filtroTipo = '';
            _mostrarLocales = false;
          });
          _cargarDocumentos(); // Recargar si es necesario o _aplicarFiltros()
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'exportar_excel', child: Row(children: [Icon(Icons.grid_on, size: 18, color: AppTheme.success), SizedBox(width: 8), Text('Exportar Excel', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))])),
        PopupMenuItem(value: 'limpiar_filtros', child: Row(children: [Icon(Icons.clear_all, size: 18, color: Theme.of(context).colorScheme.onSurface), SizedBox(width: 8), Text('Limpiar filtros', style: TextStyle(color: Theme.of(context).colorScheme.onSurface))])),
      ],
      color: Theme.of(context).colorScheme.surface,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Text('Otros', style: TextStyle(color: Theme.of(context).colorScheme.onSurface)), SizedBox(width: 4), Icon(Icons.arrow_drop_down, color: Theme.of(context).colorScheme.onSurface)]),
      ),
    );

    // 📱 4 campos + un botón en una sola Row (con "Tipo" a ancho fijo de
    // 120px) no caben en un teléfono — los 3 TextField Expanded quedaban
    // aplastados a casi 0px de ancho, mostrándose como cajas en blanco. En
    // mobile se apilan verticalmente a ancho completo.
    if (context.isMobile) {
      return Container(
        padding: EdgeInsets.all(16),
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            campoTipo,
            SizedBox(height: 12),
            campoNumero,
            SizedBox(height: 12),
            campoCliente,
            SizedBox(height: 12),
            campoOrden,
            SizedBox(height: 12),
            Align(alignment: Alignment.centerRight, child: botonOtros),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(24),
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Row(
        children: [
          // Filtro por tipo
          SizedBox(width: 120, child: campoTipo),
          SizedBox(width: 16),
          Expanded(child: campoNumero),
          SizedBox(width: 16),
          Expanded(child: campoCliente),
          SizedBox(width: 16),
          Expanded(child: campoOrden),
          SizedBox(width: 16),
          botonOtros,
        ],
      ),
    );
  }

  Widget _buildTable() {
    if (_documentosFiltrados.isEmpty) {
      final filtrandoPagina = _esPaginado && _hayFiltroActivo;
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.description_outlined, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text(
              filtrandoPagina
                  ? 'Sin resultados en esta página'
                  : 'No hay documentos para mostrar',
              style: TextStyle(color: Colors.grey, fontSize: 18),
            ),
            if (filtrandoPagina) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  'El filtro solo mira la página cargada. Cambia de página, '
                  'aumenta el tamaño de página o quita el filtro.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ),
              const SizedBox(height: 12),
              buildPaginacion(
                totalItems: _serverTotal,
                accentColor: AppTheme.primary,
              ),
            ],
          ],
        ),
      );
    }

    final isMobile = context.isMobile;
    const double minTableWidth = 1150;
    return Container(
      margin: EdgeInsets.all(isMobile ? 4 : 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final available = constraints.maxWidth;
        final needScroll = available < minTableWidth;
        final tableContent = SizedBox(
          width: needScroll ? minTableWidth : available,
          child: _buildTableContent(),
        );
        return needScroll
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: tableContent,
              )
            : tableContent;
      }),
    );
  }

  // Proporción de cada columna. El encabezado y las filas usan ESTOS mismos
  // valores: antes cada uno tenía los suyos (Acciones valía 8 en el encabezado
  // y 5 en las filas) y las columnas quedaban desalineadas.
  static const int _flexFactura = 2;
  static const int _flexCliente = 3;
  static const int _flexExpedicion = 2;
  static const int _flexTotal = 2;
  static const int _flexAbono = 2;
  static const int _flexSaldo = 2;
  static const int _flexEstado = 2;
  static const int _flexAcciones = 5;

  Widget _buildTableContent() {
    return Column(
        children: [
          // Encabezado de la tabla
          Container(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: _flexFactura,
                  child: Text(
                    'N. Factura',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
                Expanded(
                  flex: _flexCliente,
                  child: Text(
                    'Cliente',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
                Expanded(
                  flex: _flexExpedicion,
                  child: Text(
                    'Expedición',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
                Expanded(
                  flex: _flexTotal,
                  child: Text(
                    'Total',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
                Expanded(
                  flex: _flexAbono,
                  child: Text(
                    'Abono',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
                Expanded(
                  flex: _flexSaldo,
                  child: Text(
                    'Saldo',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
                Expanded(
                  flex: _flexEstado,
                  child: Text(
                    'Estado',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                Expanded(
                  flex: _flexAcciones,
                  child: Text(
                    'Acciones',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),

          // Filas de la tabla
          _documentosFiltrados.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.receipt_long,
                        size: 64,
                        color: Colors.grey.shade600,
                      ),
                      SizedBox(height: 16),
                      Text(
                        'No hay documentos registrados',
                        style: TextStyle(
                          color: Colors.grey.shade400,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                )
              : Builder(builder: (context) {
                  // Con paginación de servidor, _documentosFiltrados YA es la
                  // página actual: se renderiza tal cual y el total para los
                  // controles viene del servidor. Con paginación cliente-side
                  // se corta la lista completa con paginarLista().
                  final visibles = _esPaginado
                      ? _documentosFiltrados
                      : paginarLista(_documentosFiltrados);
                  final totalControles =
                      _esPaginado ? _serverTotal : _documentosFiltrados.length;
                  return Column(
                    children: [
                      if (_esPaginado && _hayFiltroActivo)
                        _buildAvisoFiltroPagina(),
                      // shrinkWrap + NeverScrollableScrollPhysics: esta lista
                      // ya no es la que scrollea (ahora lo hace el
                      // SingleChildScrollView exterior que también incluye
                      // los buscadores), solo se dimensiona a su contenido.
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: visibles.length,
                        itemBuilder: (context, index) {
                          final documento = visibles[index];
                          try {
                            return _buildTableRow(documento, index);
                          } catch (e) {
                            appLog('❌ Error renderizando fila $index: $e');
                            return Container();
                          }
                        },
                      ),
                      buildPaginacion(
                        totalItems: totalControles,
                        accentColor: AppTheme.primary,
                      ),
                    ],
                  );
                }),
        ],
      );
  }

  /// Con paginación de servidor los filtros solo miran la página cargada.
  /// Este aviso evita que el usuario crea que "no hay resultados" cuando en
  /// realidad el documento buscado está en otra página.
  Widget _buildAvisoFiltroPagina() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: AppTheme.warning.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 16, color: AppTheme.warning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'El filtro solo aplica a esta página. Para buscar en todo el '
              'histórico, usa un tamaño de página mayor o quita el filtro.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8),
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTableRow(dynamic documento, int index) {
    final isEven = index % 2 == 0;
    final backgroundColor = isEven ? Theme.of(context).colorScheme.surface : Theme.of(context).colorScheme.surface;
    
    // Extraer datos según el tipo de documento
    String numero;
    String clienteNombre;
    DateTime? fecha;
    double total;
    double abono;
    double saldo;
    bool isPagado;
    bool esPedido = documento is Pedido;
    bool esFEDoc = false;
    String categoria = 'LOCAL';

    if (documento is Factura) {
      numero = documento.numero ?? 'N/A';
      clienteNombre = documento.clienteNombre;
      fecha = documento.fechaCreacion;
      total = documento.total;
      isPagado = documento.estadoPago == 'PAGADO';
      abono = isPagado ? total : 0;
      saldo = isPagado ? 0 : total - (documento.descuento ?? 0);
    } else if (documento is Pedido) {
      final safeId = documento.id.length >= 8
          ? documento.id.substring(0, 8).toUpperCase()
          : documento.id.toUpperCase();
      categoria = _categoriaPedido(documento);
      esFEDoc = categoria == 'FE';
      numero = switch (categoria) {
        'FE' => 'FE-$safeId',
        'POS' => 'POS-$safeId',
        _ => 'LC-$safeId',
      };
      clienteNombre = documento.cliente ?? 'CONSUMIDOR FINAL';
      fecha = documento.fechaPago ?? documento.fecha;
      total = documento.total;
      isPagado = documento.estado == EstadoPedido.pagado;
      abono = total;
      saldo = 0;
    } else {
      return SizedBox.shrink();
    }

    // Último error al intentar emitir este pedido pagado ante Matias/DIAN
    // (null si nunca falló o si el último reintento fue exitoso).
    final String? errorFacturacion =
        documento is Pedido ? documento.errorFacturacionElectronica : null;

    final Color badgeColor = switch (categoria) {
      'FE' => AppTheme.success,
      'POS' => AppTheme.primary,
      _ => AppTheme.secondary,
    };

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        border: Border(
          bottom: BorderSide(color: Colors.grey.shade800, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          // Número de factura
          Expanded(
            flex: _flexFactura,
            child: Row(
              children: [
                if (esPedido) ...[
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    margin: EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      categoria == 'LOCAL' ? 'LC' : categoria,
                      style: TextStyle(
                        color: badgeColor,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    numero,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),

          // Cliente
          Expanded(
            flex: _flexCliente,
            child: Text(
              clienteNombre,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Fecha de expedición
          Expanded(
            flex: _flexExpedicion,
            child: Text(
              fecha != null
                  ? '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}'
                  : 'N/A',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
            ),
          ),

          // Total
          Expanded(
            flex: _flexTotal,
            child: Text(
              CurrencyUtils.format(total),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
              textAlign: TextAlign.right,
            ),
          ),

          // Abono
          Expanded(
            flex: _flexAbono,
            child: Text(
              CurrencyUtils.format(abono),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
              textAlign: TextAlign.right,
            ),
          ),

          // Saldo
          Expanded(
            flex: _flexSaldo,
            child: Text(
              CurrencyUtils.format(saldo),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13),
              textAlign: TextAlign.right,
            ),
          ),

          // Estado
          Expanded(
            flex: _flexEstado,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Hueco simétrico al icono de error (18 + 4 de margen): así la
                // etiqueta queda en el mismo eje en todas las filas, con o sin
                // el aviso de error a su derecha.
                if (errorFacturacion != null) const SizedBox(width: 22),
                Flexible(
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: isPagado
                          ? AppTheme.success.withValues(alpha:0.2)
                          : AppTheme.warning.withValues(alpha:0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isPagado ? Icons.check : Icons.pending,
                          color: isPagado ? AppTheme.success : AppTheme.warning,
                          size: 16,
                        ),
                        SizedBox(width: 4),
                        Text(
                          isPagado ? 'PAGADO' : 'PENDIENTE',
                          style: TextStyle(
                            color: isPagado ? AppTheme.success : AppTheme.warning,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Quedó pagado pero la última emisión electrónica falló: se
                // guardó el motivo real (ver setErrorFacturacionElectronica)
                // para poder revisarlo sin depender de haber visto el diálogo
                // del momento.
                if (errorFacturacion != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Tooltip(
                      message: 'Falló la emisión electrónica:\n$errorFacturacion',
                      child: Icon(Icons.error_outline, color: AppTheme.error, size: 18),
                    ),
                  ),
              ],
            ),
          ),

          // Acciones
          Expanded(
            flex: _flexAcciones,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: Icon(Icons.picture_as_pdf, color: Colors.red.shade400, size: 18),
                  onPressed: () => _verPDF(documento),
                  tooltip: 'Ver PDF',
                ),
                IconButton(
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: Icon(Icons.print, color: AppTheme.primary, size: 18),
                  onPressed: () => _imprimirDocumento(documento),
                  tooltip: 'Imprimir',
                ),
                if (esPedido && !esFEDoc && _emitiendoFE.contains(documento.id))
                  const Padding(
                    padding: EdgeInsets.all(4),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (esPedido && !esFEDoc)
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'emitir_fe') {
                        _emitirFacturaElectronica(documento);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'emitir_fe',
                        child: Row(children: [
                          Icon(Icons.send, color: AppTheme.success, size: 18),
                          SizedBox(width: 8),
                          Text('Emitir Factura Electrónica',
                              style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
                        ]),
                      ),
                    ],
                    color: Theme.of(context).colorScheme.surface,
                    tooltip: 'Más acciones',
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                    icon: Icon(Icons.more_vert, size: 18,
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Buscar el cliente completo desde la API por nombre o documento
  Future<Cliente?> _buscarClienteCompleto(
    String? nombreCliente, {
    String? nit,
  }) async {
    if (nombreCliente == null ||
        nombreCliente.isEmpty ||
        nombreCliente == 'CONSUMIDOR FINAL') {
      return null;
    }
    try {
      appLog('🔍 Buscando cliente: "$nombreCliente" | NIT: "$nit"');


      // 1) Intentar buscar por NIT/documento si está disponible
      if (nit != null && nit.isNotEmpty && nit != '222222222-2') {
        String docLimpio = nit
            .replaceAll(RegExp(r'^(CC|NIT|CE|TI|Pasaporte)\s*'), '')
            .trim();
        if (docLimpio.contains('-')) {
          docLimpio = docLimpio.split('-').first.trim();
        }
        appLog('📋 Buscando por documento: "$docLimpio"');
        final clientePorDoc = await _clienteService.obtenerClientePorDocumento(
          docLimpio,
        );
        if (clientePorDoc != null) {
          appLog(
            '✅ Cliente encontrado por documento: ${clientePorDoc.nombreCompleto}',
          );
          return clientePorDoc;
        }
        appLog('⚠️ No se encontró cliente por documento');
      }

      // El "nombre" guardado es una cédula (se escribió a mano en facturación
      // sin elegir al cliente): buscar exacto por ese documento, no por
      // "contiene" (podría dar el teléfono de otro cliente).
      if (ClienteService.soloDocumento(nombreCliente) != null) {
        return await _clienteService.resolverClienteEscrito(nombreCliente);
      }

      // 2) Buscar por nombre completo
      final nombreLimpio = nombreCliente.trim().replaceAll(RegExp(r'\s+'), ' ');
      appLog('📝 Buscando por nombre: "$nombreLimpio"');
      var resultados = await _clienteService.buscarClientes(nombreLimpio);
      appLog('📊 Resultados encontrados: ${resultados.length}');
      if (resultados.isNotEmpty) {
        // Buscar coincidencia exacta primero
        final exacto = resultados.where(
          (c) => c.nombreCompleto.toLowerCase() == nombreLimpio.toLowerCase(),
        );
        if (exacto.isNotEmpty) {
          appLog(
            '✅ Cliente encontrado (coincidencia exacta): ${exacto.first.nombreCompleto}',
          );
          return exacto.first;
        }
        appLog(
          '✅ Cliente encontrado (primer resultado): ${resultados.first.nombreCompleto}',
        );
        return resultados.first;
      }

      // 3) Si no encontró, buscar por partes del nombre (primer palabra)
      final partes = nombreLimpio.split(' ');
      if (partes.length > 1) {
        appLog(
          '🔄 Intentando búsqueda por partes del nombre: "${partes.first}"',
        );
        // Intentar con el primer nombre
        resultados = await _clienteService.buscarClientes(partes.first);
        appLog('📊 Resultados por primer nombre: ${resultados.length}');
        if (resultados.isNotEmpty) {
          // Buscar el que mejor coincida con el nombre completo
          final coincidencia = resultados.where(
            (c) => c.nombreCompleto.toLowerCase() == nombreLimpio.toLowerCase(),
          );
          if (coincidencia.isNotEmpty) {
            appLog(
              '✅ Cliente encontrado (coincidencia exacta en búsqueda parcial): ${coincidencia.first.nombreCompleto}',
            );
            return coincidencia.first;
          }
          // Si no hay exacta, buscar que contenga el nombre
          final parcial = resultados.where(
            (c) =>
                c.nombreCompleto.toLowerCase().contains(
                  partes.first.toLowerCase(),
                ) &&
                c.nombreCompleto.toLowerCase().contains(
                  partes.last.toLowerCase(),
                ),
          );
          if (parcial.isNotEmpty) {
            appLog(
              '✅ Cliente encontrado (coincidencia parcial): ${parcial.first.nombreCompleto}',
            );
            return parcial.first;
          }
        }
      }

      appLog('❌ No se encontró el cliente: "$nombreCliente"');
    } catch (e) {
      appLog('⚠️ Error buscando cliente completo: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> _crearResumenDocumento(dynamic documento) async {
    // Mapa productoId → código interno para mostrar en PDF
    final codigoPorId = <String, String>{};
    try {
      final cache = Provider.of<DatosCacheProvider>(context, listen: false);
      for (final p in cache.productos ?? []) {
        if (p.codigo != null && p.codigo!.isNotEmpty) {
          codigoPorId[p.id] = p.codigo!;
        }
      }
    } catch (e) {
      appLog('⚠️ Sin códigos de producto para el PDF: $e');
    }

    // Intentar obtener info del negocio, pero no fallar si no existe
    NegocioInfo? negocioInfo;
    try {
      negocioInfo = await _negocioInfoService.getNegocioInfo();
    } catch (e) {
      appLog('⚠️ No se pudo obtener info del negocio: $e');
      // Continuar sin negocioInfo, usar valores por defecto
    }

    // Helper para formatear fecha (formato YYYY-MM-DD)
    String formatearFecha(DateTime? fecha) {
      if (fecha == null) return '';
      return '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}';
    }

    String formatearHora(DateTime? fecha) {
      if (fecha == null) return '';
      return '${fecha.hour.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')}:${fecha.second.toString().padLeft(2, '0')}';
    }

    Map<String, dynamic> resumen;

    if (documento is Pedido) {
      final fechaDoc = documento.fechaPago ?? documento.fecha;

      // Buscar datos completos del cliente SOLO si no están guardados en datosAdicionales
      Cliente? clienteCompleto;
      final datosGuardados = documento.datosAdicionales;

      appLog('📋 DEBUG - Datos guardados en pedido: $datosGuardados');
      appLog('📋 DEBUG - Cliente en pedido: ${documento.cliente}');

      final nombreGuardado =
          (datosGuardados?['clienteNombreCompleto'] ?? documento.cliente)
              ?.toString();
      // Sin nombre real (se guardó la cédula escrita) o sin documento del
      // cliente: también hay que buscarlo, o el PDF sale "Cliente: 1104700225"
      // con el ID genérico 222222222-2.
      final nombreEsDocumento = nombreGuardado != null &&
          ClienteService.soloDocumento(nombreGuardado) != null;
      final sinNit = (datosGuardados?['clienteNit']?.toString() ?? '').isEmpty;
      if (datosGuardados == null ||
          datosGuardados['clienteDepartamento'] == null ||
          datosGuardados['clienteCiudad'] == null ||
          nombreEsDocumento ||
          sinNit) {
        appLog('⚠️ Datos incompletos, buscando cliente en API...');
        clienteCompleto = await _buscarClienteCompleto(nombreGuardado);
      } else {
        appLog('✅ Usando datos guardados del cliente');
      }

      resumen = {
        // Datos del negocio
        'nombreNegocio': negocioInfo?.nombre ?? kNombreAppMayus,
        'nombreRestaurante': negocioInfo?.nombre ?? kNombreAppMayus,
        'nit': negocioInfo?.nit ?? '',
        'email': negocioInfo?.email ?? '',
        'telefonoRestaurante': negocioInfo?.telefono ?? '',
        'direccionRestaurante': negocioInfo?.direccion ?? '',
        'ciudad': negocioInfo?.ciudad ?? 'MANIZALES',
        'departamento': negocioInfo?.departamento ?? 'CALDAS',
        // Datos del documento
        'numeroPedido': documento.id.toString(),
        'numero': documento.id.toString(),
        'fecha': formatearFecha(fechaDoc),
        'hora': formatearHora(fechaDoc),
        'fechaVencimiento': formatearFecha(fechaDoc),
        'cliente': nombreEsDocumento && clienteCompleto != null
            ? clienteCompleto.nombreCompleto
            : (nombreGuardado ?? 'CONSUMIDOR FINAL'),
        'clienteNit': !sinNit
            ? datosGuardados!['clienteNit']
            : (clienteCompleto != null
                ? '${clienteCompleto.tipoIdentificacion} ${clienteCompleto.numeroIdentificacion}${clienteCompleto.digitoVerificacion != null ? "-${clienteCompleto.digitoVerificacion}" : ""}'
                : ''),
        'clienteDireccion':
            datosGuardados?['clienteDireccion'] ??
            clienteCompleto?.direccion ??
            '',
        'clienteTelefono':
            datosGuardados?['clienteTelefono'] ??
            clienteCompleto?.telefono ??
            '',
        'clienteCorreo':
            datosGuardados?['clienteCorreo'] ?? clienteCompleto?.correo ?? '',
        'clienteDepartamento':
            datosGuardados?['clienteDepartamento'] ??
            clienteCompleto?.departamento ??
            '',
        'clienteCiudad':
            datosGuardados?['clienteCiudad'] ?? clienteCompleto?.ciudad ?? '',
        'clienteTipoId':
            datosGuardados?['clienteTipoId'] ??
            clienteCompleto?.tipoIdentificacion ??
            'CC',
        'productos': documento.items
            .map(
              (item) => {
                'codigo': codigoPorId[item.productoId] ?? '',
                'nombre': item.productoNombre,
                'cantidad': item.cantidad,
                'precio': item.precioUnitario,
                'precioUnitario': item.precioUnitario,
                'subtotal': item.cantidad * item.precioUnitario,
                'iva': item.porcentajeImpuesto,
                'valorIva': item.valorImpuesto,
                'descuento': item.porcentajeDescuento,
                'valorDescuento': item.valorDescuento,
              },
            )
            .toList(),
        // ✅ Calcular totales desde los ítems reales, no desde documento.total.
        // Tipado explícito porque en web dart2js a veces pierde la inferencia
        // del fold<double> y falla en runtime con TypeError.
        'subtotal': documento.subtotal > 0
            ? documento.subtotal
            : documento.items.fold<double>(
                0.0,
                (double sum, ItemPedido item) =>
                    sum + (item.cantidad * item.precioUnitario).toDouble(),
              ),
        'iva': documento.totalImpuestos,
        'descuento': documento.totalDescuentos > 0
            ? documento.totalDescuentos
            : documento.descuento,
        'descuentoGeneral': documento.descuentoGeneral,
        'total': documento.totalFinal > 0
            ? documento.totalFinal
            : (documento.total > 0
                  ? documento.total
                  : documento.items.fold<double>(
                      0.0,
                      (double sum, ItemPedido item) =>
                          sum + (item.cantidad * item.precioUnitario).toDouble(),
                    )),
        // 💰 Retenciones
        'retencion': documento.valorRetencion,
        'retencionPct': documento.retencion,
        'reteIVA': documento.valorReteIVA,
        'reteIVAPct': documento.reteIVA,
        'reteICA': documento.valorReteICA,
        'reteICAPct': documento.reteICA,
        // 📊 Conteos
        'cantidadArticulos': documento.items.length,
        'cantidadProductos': documento.items.length,
        'metodoPago': documento.formaPago ?? 'EFECTIVO',
        // ⚠️ Se prefiere detallePago (lo que el usuario eligió realmente, ej.
        // "addi") sobre formaPago (el bucket contable al que se mapea para
        // el cuadre de caja, ej. "sistecredito" — ver mapFormaPagoBackend en
        // payment_mapping.dart). La factura impresa debe mostrar el método
        // de pago real, no la categoría contable interna.
        'formaPago': _formatearFormaPagoPdf(
          documento.detallePago ?? documento.formaPago ?? 'EFECTIVO',
        ),
        'vendedor': documento.mesero,
        'mesero': documento.mesero,
        // Desglose de pagos mixtos
        if (documento.pagosParciales.isNotEmpty)
          'pagosParciales': documento.pagosParciales
              .map(
                (p) => {
                  'formaPago': _formatearFormaPagoPdf(p.detallePago ?? p.formaPago),
                  'monto': p.monto,
                },
              )
              .toList(),
      };
    } else if (documento is Factura) {
      final subtotalCalc = documento.subtotal;
      final ivaCalc = documento.total - documento.subtotal;
      final fechaDoc = documento.fechaCreacion ?? DateTime.now();

      // Buscar datos completos del cliente SOLO si no están guardados en la factura
      Cliente? clienteCompleto;
      if (documento.clienteDepartamento == null ||
          documento.clienteCiudad == null ||
          documento.clienteCorreo == null ||
          ClienteService.soloDocumento(documento.clienteNombre) != null) {
        clienteCompleto = await _buscarClienteCompleto(
          documento.clienteNombre.isNotEmpty ? documento.clienteNombre : null,
          nit: documento.clienteNit,
        );
      }

      resumen = {
        // Datos del negocio
        'nombreNegocio': negocioInfo?.nombre ?? kNombreAppMayus,
        'nombreRestaurante': negocioInfo?.nombre ?? kNombreAppMayus,
        'nit': negocioInfo?.nit ?? '',
        'email': negocioInfo?.email ?? '',
        'telefonoRestaurante': negocioInfo?.telefono ?? '',
        'direccionRestaurante': negocioInfo?.direccion ?? '',
        'ciudad': negocioInfo?.ciudad ?? 'MANIZALES',
        'departamento': negocioInfo?.departamento ?? 'CALDAS',
        // Datos del documento
        'numeroPedido': documento.numero ?? documento.id?.toString() ?? '',
        'numero': documento.numero ?? documento.id?.toString() ?? '',
        'fecha': formatearFecha(fechaDoc),
        'hora': formatearHora(fechaDoc),
        'fechaVencimiento': formatearFecha(fechaDoc),
        'cliente': clienteCompleto != null &&
                ClienteService.soloDocumento(documento.clienteNombre) != null
            ? clienteCompleto.nombreCompleto
            : (documento.clienteNombre.isNotEmpty
                ? documento.clienteNombre
                : 'CONSUMIDOR FINAL'),
        'clienteNit':
            documento.clienteNit ??
            (clienteCompleto != null
                ? '${clienteCompleto.tipoIdentificacion} ${clienteCompleto.numeroIdentificacion}${clienteCompleto.digitoVerificacion != null ? "-${clienteCompleto.digitoVerificacion}" : ""}'
                : ''),
        'clienteDireccion':
            documento.clienteDireccion ?? clienteCompleto?.direccion ?? '',
        'clienteTelefono':
            documento.clienteTelefono ?? clienteCompleto?.telefono ?? '',
        'clienteCorreo':
            documento.clienteCorreo ?? clienteCompleto?.correo ?? '',
        'clienteDepartamento':
            documento.clienteDepartamento ??
            clienteCompleto?.departamento ??
            '',
        'clienteCiudad':
            documento.clienteCiudad ?? clienteCompleto?.ciudad ?? '',
        'clienteTipoId': clienteCompleto?.tipoIdentificacion ?? 'CC',
        'productos':
            documento.items
                ?.map(
                  (item) => {
                    'codigo': codigoPorId[item.productoId] ?? '',
                    'nombre': item.productoNombre,
                    'cantidad': item.cantidad,
                    'precio': item.precioUnitario,
                    'precioUnitario': item.precioUnitario,
                    'subtotal': item.cantidad * item.precioUnitario,
                    'iva': item.porcentajeImpuesto,
                    'valorIva': item.valorImpuesto,
                    'descuento': item.porcentajeDescuento,
                    'valorDescuento': item.valorDescuento,
                  },
                )
                .toList() ??
            [],
        'subtotal': subtotalCalc,
        'iva': ivaCalc,
        'total': documento.total,
        'metodoPago': documento.metodoPago ?? 'EFECTIVO',
        'formaPago': _formatearFormaPagoPdf(documento.metodoPago ?? 'EFECTIVO'),
        'vendedor': 'Sin Vendedor',
        'mesero': 'Sin Vendedor',
      };
    } else {
      throw Exception('Tipo de documento no soportado');
    }

    return resumen;
  }

  Future<void> _verPDF(dynamic documento) async {
    try {
      final resumen = await _crearResumenDocumento(documento);
      await _mostrarPDFConNombrePersonalizado(
        resumen: resumen,
        esFactura: true,
      );
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Error al generar PDF: ${errorMessage(e)}');
    }
  }

  Future<void> _imprimirDocumento(dynamic documento) async {
    try {
      final resumen = await _crearResumenDocumento(documento);
      await _pdfService.imprimirFactura(resumen);
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Error al imprimir: ${errorMessage(e)}');
    }
  }

  void _emitirFacturaElectronica(Pedido pedido) {
    // Ya hay una emisión en curso para este pedido: ignorar el clic para no
    // disparar dos envíos a la DIAN en paralelo.
    if (_emitiendoFE.contains(pedido.id)) return;

    final token = Provider.of<UserProvider>(context, listen: false).token;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(
      content: Text('Enviando a la DIAN...'),
      duration: Duration(seconds: 3),
    ));
    setState(() => _emitiendoFE.add(pedido.id));
    Future.microtask(() async {
      try {
        final resultado = await MatiasService.emitirFacturaElectronica(
          {
            'pedidoId': pedido.id,
            'customer': MatiasService.buildCustomerFromPedido(pedido),
          },
          token: token,
        );
        if (resultado.success) {
          // Éxito (posiblemente en un reintento): limpiar cualquier error
          // previo guardado para este pedido — sin esto, el ícono rojo de
          // "falló la emisión" se quedaba pegado en Documentos aunque la
          // factura ya se hubiera emitido bien.
          _pedidoService.setErrorFacturacionElectronica(pedido.id, null).catchError((e) {
            appLog('⚠️ No se pudo limpiar el error de facturación guardado: $e');
            return pedido;
          });

          if (!mounted) return;
          final cufe = resultado.documentKey ?? '';
          final factResult = FacturacionResult(
            success: true,
            message: resultado.message,
            cufe: cufe.isNotEmpty ? cufe : null,
            pdfUrl: resultado.pdfUrl?.isNotEmpty == true ? resultado.pdfUrl : null,
            raw: resultado.raw,
          );
          // Actualización optimista inmediata + recarga desde el backend para
          // garantizar que el badge/POS-FE refleje el estado real persistido
          // (evita que quede mostrando POS si algo queda desincronizado).
          pedido.tipoFactura = 'FACTURA';
          _aplicarFiltros();
          DocumentosCache.instance.invalidar();
          unawaited(_cargarDocumentos(forzar: true));
          showDialog(
            context: context,
            builder: (_) => ConfirmacionDianDialog(
              resultado: factResult,
              tipoDocumento: 'Factura Electrónica',
            ),
          );
        } else {
          // No lanzó excepción, pero Matias/DIAN rechazó el documento: guardar
          // el motivo para poder revisarlo después desde Documentos.
          _pedidoService
              .setErrorFacturacionElectronica(pedido.id, resultado.message)
              .catchError((e) {
            appLog('⚠️ No se pudo guardar el error de facturación: $e');
            return pedido;
          });

          if (!mounted) return;
          messenger.showSnackBar(SnackBar(
            content: Text('⚠️ Error DIAN: ${resultado.message}'),
            backgroundColor: Colors.orange.shade800,
            duration: const Duration(seconds: 8),
          ));
        }
      } catch (e) {
        final motivo = errorMessage(e);
        _pedidoService.setErrorFacturacionElectronica(pedido.id, motivo).catchError((e2) {
          appLog('⚠️ No se pudo guardar el error de facturación: $e2');
          return pedido;
        });
        if (!mounted) return;
        showErrorDialog(context, 'Error al enviar a DIAN: $motivo');
      } finally {
        if (mounted) setState(() => _emitiendoFE.remove(pedido.id));
      }
    });
  }

  String _formatearFormaPagoPdf(String formaPago) {
    switch (formaPago.toLowerCase()) {
      case 'efectivo':
        return 'Efectivo';
      case 'tarjeta':
        return 'Tarjeta';
      case 'tarjeta_credito':
        return 'Tarjeta Crédito';
      case 'transferencia':
        return 'Transferencia';
      case 'nequi':
        return 'Nequi';
      case 'daviplata':
        return 'DaviPlata';
      case 'bancolombia':
        return 'Bancolombia';
      case 'bold':
        return 'Bold';
      case 'addi':
        return 'Addi';
      case 'credilondon':
        return 'Credilondon';
      case 'sistecredito':
        return 'Sistecredito';
      case 'datafono':
        return 'Datafono';
      case 'credito':
        return 'A Crédito';
      case 'mixto':
        return 'Pago Mixto';
      case 'multiple':
        return 'Pago Múltiple';
      default:
        return formaPago;
    }
  }

  // Método para mostrar diálogo de edición de nombre de archivo PDF
  Future<void> _mostrarPDFConNombrePersonalizado({
    required Map<String, dynamic> resumen,
    bool esFactura = true,
  }) async {
    final nombreSugerido =
        'Factura_${resumen['pedidoId'] ?? resumen['numero'] ?? DateTime.now().millisecondsSinceEpoch}.pdf';
    final controladorNombre = TextEditingController(text: nombreSugerido);

    final nombreFinal = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text(
          'Nombre del archivo',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Personaliza el nombre del archivo PDF:',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha:0.7), fontSize: 13),
            ),
            SizedBox(height: 12),
            TextField(
              controller: controladorNombre,
              autofocus: true,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: 'Nombre del archivo',
                hintStyle: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha:0.7)),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                suffixText: '.pdf',
                suffixStyle: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha:0.7)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              'Cancelar',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha:0.7)),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () {
              var nombre = controladorNombre.text.trim();
              if (nombre.isEmpty) {
                nombre = nombreSugerido;
              }
              if (!nombre.endsWith('.pdf')) {
                nombre = '$nombre.pdf';
              }
              Navigator.of(context).pop(nombre);
            },
            icon: Icon(Icons.download, color: Colors.white),
            label: Text('Guardar', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.success),
          ),
        ],
      ),
    );

    if (nombreFinal != null) {
      await _pdfService.mostrarVistaPrevia(
        resumen: resumen,
        esFactura: esFactura,
        nombreArchivo: nombreFinal,
      );
    }
  }
  String _formatearFechaCorta(DateTime fecha) {
    return '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';
  }

  /// Muestra un diálogo para elegir el rango "Desde"/"Hasta" del reporte a
  /// exportar. Devuelve null si el usuario cancela.
  Future<DateTimeRange?> _seleccionarRangoFechasExport() async {
    DateTime desde = DateTime.now().subtract(const Duration(days: 30));
    DateTime hasta = DateTime.now();

    return showDialog<DateTimeRange>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> seleccionar(bool esDesde) async {
              final fecha = await showDatePicker(
                context: dialogContext,
                initialDate: esDesde ? desde : hasta,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );
              if (fecha != null) {
                setDialogState(() {
                  if (esDesde) {
                    desde = fecha;
                  } else {
                    hasta = fecha;
                  }
                });
              }
            }

            return AlertDialog(
              backgroundColor: Theme.of(dialogContext).colorScheme.surface,
              title: Text(
                'Exportar a Excel',
                style: TextStyle(color: Theme.of(dialogContext).colorScheme.onSurface),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Selecciona el rango de fechas a exportar (Facturas Electrónicas y POS):',
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.onSurface.withValues(alpha: 0.7),
                      fontSize: 13,
                    ),
                  ),
                  SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Desde', style: TextStyle(color: Theme.of(dialogContext).colorScheme.onSurface)),
                    subtitle: Text(
                      _formatearFechaCorta(desde),
                      style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold),
                    ),
                    trailing: Icon(Icons.calendar_today, color: AppTheme.primary),
                    onTap: () => seleccionar(true),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Hasta', style: TextStyle(color: Theme.of(dialogContext).colorScheme.onSurface)),
                    subtitle: Text(
                      _formatearFechaCorta(hasta),
                      style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold),
                    ),
                    trailing: Icon(Icons.calendar_today, color: AppTheme.primary),
                    onTap: () => seleccionar(false),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'Cancelar',
                    style: TextStyle(color: Theme.of(dialogContext).colorScheme.onSurface.withValues(alpha: 0.7)),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (hasta.isBefore(desde)) {
                      showInfoSnackBar(dialogContext, 'La fecha "Hasta" no puede ser anterior a "Desde"');
                      return;
                    }
                    Navigator.of(dialogContext).pop(DateTimeRange(start: desde, end: hasta));
                  },
                  icon: Icon(Icons.download, color: Colors.white),
                  label: Text('Exportar', style: TextStyle(color: Colors.white)),
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.success),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Extrae el número real asignado por la DIAN (ej. "FAEL 587") desde el
  /// texto de respuesta que guarda el backend.
  ///
  /// El backend NO persiste hoy un campo `numero`/`numeroDocumentoElectronico`
  /// confiable en `Factura` para las facturas emitidas vía el flujo
  /// auto-increment (quedan vacíos). El único lugar donde el número real
  /// queda guardado es dentro del texto libre `respuestaDIAN`, con el
  /// formato "La Factura electrónica FAEL587, ha sido autorizada." — de ahí
  /// se extrae el prefijo+consecutivo con una expresión regular.
  static final RegExp _regexNumeroDian = RegExp(r'([A-Za-z]{2,})(\d+)');

  String? _extraerNumeroDian(Factura factura) {
    final respuesta = factura.respuestaDIAN;
    if (respuesta != null && respuesta.isNotEmpty) {
      final match = _regexNumeroDian.firstMatch(respuesta);
      if (match != null) {
        return '${match.group(1)} ${match.group(2)}';
      }
    }
    final consecutivo = factura.numeroDocumentoElectronico;
    if (consecutivo != null && consecutivo.isNotEmpty) {
      return 'FAEL $consecutivo';
    }
    if (factura.numero != null && factura.numero!.isNotEmpty) {
      return factura.numero;
    }
    return null;
  }

  /// Resuelve el número real de factura de un documento POS/FE.
  ///
  /// Para facturas electrónicas, el número que reconoce la DIAN (ej.
  /// "FAEL 587") vive en el registro `Factura` asociado al pedido
  /// (`Factura.pedidoId`), no en el propio `Pedido`. Si aún no existe ese
  /// registro (por ejemplo la FE se emitió pero la sincronización todavía
  /// no llega), se usa un identificador temporal derivado del ID del
  /// pedido.
  ///
  /// Para documentos POS no hay, hoy, un consecutivo real persistido en el
  /// sistema (nunca pasan por el flujo de facturación electrónica), así que
  /// se mantiene el identificador derivado del ID del pedido.
  String _numeroRealDocumento(
    Pedido documento,
    Map<String, Factura> facturasPorPedido,
  ) {
    final safeId = documento.id.length >= 8
        ? documento.id.substring(0, 8).toUpperCase()
        : documento.id.toUpperCase();
    final categoria = _categoriaPedido(documento);

    if (categoria != 'FE') {
      return categoria == 'POS' ? 'POS-$safeId' : 'LC-$safeId';
    }

    final factura = facturasPorPedido[documento.id];
    if (factura != null) {
      final numeroReal = _extraerNumeroDian(factura);
      if (numeroReal != null) return numeroReal;
    }
    return 'FE-$safeId';
  }

  /// Construye una fila (Map) por documento POS/FE dentro del rango de
  /// fechas elegido, con su IVA y número real de factura, para exportarlas
  /// a Excel. Las facturas locales (no ligadas a un pedido POS/FE) se
  /// excluyen a propósito.
  List<Map<String, dynamic>> _construirFilasParaExcel(
    List<Pedido> pedidos,
    Map<String, Factura> facturasPorPedido,
  ) {
    final filas = <Map<String, dynamic>>[];

    for (final documento in pedidos) {
      final tipo = _categoriaPedido(documento);
      final numero = _numeroRealDocumento(documento, facturasPorPedido);
      final cliente = documento.cliente ?? 'CONSUMIDOR FINAL';
      final fecha = documento.fechaPago ?? documento.fecha;
      final total = documento.total;
      final iva = documento.totalImpuestos;
      final isPagado = documento.estado == EstadoPedido.pagado;

      filas.add({
        'tipo': tipo,
        'numero': numero,
        'cliente': cliente,
        'fecha': '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}',
        'total': total,
        'iva': iva,
        'estado': isPagado ? 'PAGADO' : 'PENDIENTE',
      });
    }

    return filas;
  }

  Future<void> _exportarExcel() async {
    final rango = await _seleccionarRangoFechasExport();
    if (rango == null) return; // Cancelado
    if (!mounted) return;

    final desde = DateTime(rango.start.year, rango.start.month, rango.start.day);
    final hasta = DateTime(rango.end.year, rango.end.month, rango.end.day, 23, 59, 59);

    final facturasPorPedido = <String, Factura>{
      for (final factura in _facturas)
        if (factura.pedidoId != null) factura.pedidoId!: factura,
    };

    // Solo documentos POS/FE (excluye locales, sin importar el toggle
    // "Mostrar locales" en pantalla) dentro del rango. `_categoriaPedido` ya
    // descarta como LOCAL todo lo anterior al 3 de julio de 2026 (nunca
    // llegó de verdad a la DIAN).
    //
    // ⚠️ Un pedido con tipoFactura == 'FACTURA' solo indica que el cajero
    // *quería* facturarlo electrónicamente — no que la DIAN realmente la
    // haya aceptado. `_extraerNumeroDian` (usado también por
    // `_numeroRealDocumento` para la columna "Número") es la única fuente
    // confiable de esto: si no logra resolver un número real (ni
    // respuestaDIAN, ni numeroDocumentoElectronico, ni Factura.numero), la
    // "FE" nunca se emitió de verdad — quedó marcada como tal pero no
    // salió — y no debe contarse como una ni aparecer en el Excel; hay que
    // facturarla de nuevo aparte. (Antes se exigía solo que existiera un
    // `Factura.cufe`, pero una Factura puede tener cufe sin tener ninguno
    // de esos tres campos resueltos, y ese caso seguía coleándose.)
    final pedidosEnRango = _documentosFiltrados.whereType<Pedido>().where((p) {
      final categoria = _categoriaPedido(p);
      if (categoria == 'LOCAL') return false;
      if (categoria == 'FE') {
        final factura = facturasPorPedido[p.id];
        if (factura == null || _extraerNumeroDian(factura) == null) return false;
      }
      final fecha = p.fechaPago ?? p.fecha;
      return !fecha.isBefore(desde) && !fecha.isAfter(hasta);
    }).toList();

    // FE reales cuyo Pedido de origen se eliminó por error del cajero (ver
    // lib/data/facturas_reconstruidas_manual.dart): solo entran al Excel si
    // su fecha cae en el rango elegido, igual que cualquier otro documento.
    //
    // Esa lista se armó cruzando Mongo en un momento dado para confirmar
    // "no existe Pedido asociado" — si luego ese pedido se restauró (o el
    // cruce se hizo mal), ahora SÍ aparece también como fila normal más
    // arriba, duplicando el número FAEL en el Excel. Para no depender de ir
    // editando esa lista estática cada vez que eso pase, se descarta aquí
    // cualquier entrada reconstruida cuyo número ya haya salido de un
    // Pedido real.
    final numerosYaIncluidos = pedidosEnRango
        .map((p) => _numeroRealDocumento(p, facturasPorPedido))
        .toSet();
    final reconstruidasEnRango = facturasReconstruidasManual.where((f) {
      if (numerosYaIncluidos.contains(f.numero)) return false;
      return !f.fecha.isBefore(desde) && !f.fecha.isAfter(hasta);
    }).toList();

    if (pedidosEnRango.isEmpty && reconstruidasEnRango.isEmpty) {
      showInfoSnackBar(context, 'No hay facturas electrónicas ni documentos POS en ese rango de fechas');
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Generando Excel...'),
        duration: Duration(seconds: 2),
      ),
    );

    try {
      final filas = _construirFilasParaExcel(pedidosEnRango, facturasPorPedido);
      for (final f in reconstruidasEnRango) {
        filas.add({
          'tipo': f.tipo,
          'numero': f.numero,
          'cliente': f.cliente,
          'fecha': '${f.fecha.year}-${f.fecha.month.toString().padLeft(2, '0')}-${f.fecha.day.toString().padLeft(2, '0')}',
          'total': f.total,
          'iva': f.iva,
          'estado': 'PAGADO',
        });
      }
      // Ordenar por número de documento ascendente (444, 445, 446...). Los
      // números reales resueltos tienen formato "PREFIJO 123" (con espacio);
      // los que se quedaron con el identificador de respaldo "PREFIJO-HEXID"
      // no tienen un número real que ordenar, así que van al final.
      int? extraerNumeroOrden(String numero) {
        final match = RegExp(r'^[A-Za-z]+\s+(\d+)$').firstMatch(numero);
        return match != null ? int.tryParse(match.group(1)!) : null;
      }

      filas.sort((a, b) {
        final numA = extraerNumeroOrden(a['numero'] as String);
        final numB = extraerNumeroOrden(b['numero'] as String);
        if (numA != null && numB != null) return numA.compareTo(numB);
        if (numA != null) return -1;
        if (numB != null) return 1;
        return 0;
      });

      final rangoLabel = '${_formatearFechaCorta(desde)} - ${_formatearFechaCorta(rango.end)}';
      final resultado = await ExcelExportService.exportarDocumentos(
        filas,
        rangoFechas: rangoLabel,
      );
      if (!mounted) return;

      if (resultado == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Exportación cancelada')),
        );
      } else if (resultado.startsWith('web_download:')) {
        messenger.showSnackBar(
          SnackBar(
            content: const Text('Excel descargado'),
            backgroundColor: AppTheme.success,
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Excel guardado en: $resultado'),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      showErrorDialog(context, 'Error al exportar Excel: ${errorMessage(e)}');
    }
  }

}