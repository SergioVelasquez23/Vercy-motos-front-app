import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/common/skeleton_list.dart';
import 'package:go_router/go_router.dart';
import '../models/factura_compra.dart';
import '../models/proveedor.dart';
import '../services/factura_compra_service.dart';
import '../services/proveedor_service.dart';
import '../theme/app_theme.dart';
import '../utils/format_utils.dart';
import '../utils/pagination_mixin.dart';
import '../widgets/common/screen_header.dart';
import '../utils/api_error.dart';
import '../utils/dialogs_helper.dart';
import '../widgets/facturizacion/documento_soporte_dialog.dart';
import '../utils/snackbar_helper.dart';
import '../utils/logger.dart';

class ComprasListScreen extends StatefulWidget {
  const ComprasListScreen({super.key});

  @override
  _ComprasListScreenState createState() => _ComprasListScreenState();
}

class _ComprasListScreenState extends State<ComprasListScreen>
    with PaginacionMixin<ComprasListScreen> {
  final FacturaCompraService _facturaCompraService = FacturaCompraService();
  final ProveedorService _proveedorService = ProveedorService();

  // Controladores de filtros
  final _filtroProveedorController = TextEditingController();
  final _filtroProductoController = TextEditingController();

  // Fechas
  DateTime? _fechaInicio;
  DateTime? _fechaFin;

  // Otros filtros
  bool _soloCuentasPorPagar = false;
  String _ordenamiento = 'reciente';
  String _ubicacion = 'TODAS';

  /// Sin paginación del servidor (backend viejo): todas las compras, para
  /// filtrar aquí.
  List<FacturaCompra> _compras = [];
  /// Lo que se pinta: la página del servidor o, sin ella, el filtro local.
  List<FacturaCompra> _comprasFiltradas = [];
  List<Proveedor> _proveedores = [];
  bool _isLoading = false;
  /// El servidor filtra, ordena y pagina (`/api/facturas-compras/pagina`).
  bool _paginadoServidor = true;
  int _total = 0;
  Timer? _debounceFiltros;

  @override
  int get itemsPorPaginaPorDefecto => 50;

  @override
  void onCambioPagina() {
    if (_paginadoServidor) _cargarCompras();
  }

  @override
  void initState() {
    super.initState();
    _cargarDatos();
  }

  @override
  void dispose() {
    _debounceFiltros?.cancel();
    _filtroProveedorController.dispose();
    _filtroProductoController.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    await Future.wait([_cargarProveedores(), _cargarCompras()]);
  }

  Future<void> _cargarProveedores() async {
    try {
      final proveedores = await _proveedorService.getProveedores();
      if (mounted) setState(() => _proveedores = proveedores);
    } catch (e) {
      appLog('Compras: no se pudieron cargar los proveedores', level: LogLevel.warning, error: e);
    }
  }

  /// La página actual con los filtros del formulario (o, con un backend sin
  /// paginación, todas las compras filtradas aquí).
  Future<void> _cargarCompras() async {
    setState(() => _isLoading = true);
    try {
      final fin = _fechaFin;
      final pagina = await _facturaCompraService.obtenerComprasPagina(
        page: paginaActual,
        size: itemsPorPagina,
        proveedor: _filtroProveedorController.text,
        producto: _filtroProductoController.text,
        desde: _fechaInicio,
        // Todo el día de la fecha fin.
        hasta: fin == null
            ? null
            : DateTime(fin.year, fin.month, fin.day, 23, 59, 59, 999),
        soloCredito: _soloCuentasPorPagar,
        orden: _ordenamiento,
      );
      if (!mounted) return;
      setState(() {
        _paginadoServidor = pagina.esPaginado;
        if (pagina.esPaginado) {
          _comprasFiltradas = pagina.items;
          _total = pagina.total;
        } else {
          _compras = pagina.items;
        }
      });
      if (!pagina.esPaginado) _filtrarLocal();
    } catch (e) {
      if (mounted) showErrorDialog(context, 'Error al cargar datos: ${errorMessage(e)}');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Un filtro cambió: con paginación del servidor, se vuelve a pedir la
  /// primera página (con una pausa corta para no pedir una por tecla).
  void _aplicarFiltros() {
    if (!_paginadoServidor) {
      _filtrarLocal();
      resetPagina();
      return;
    }
    _debounceFiltros?.cancel();
    _debounceFiltros = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      if (paginaActual != 0) {
        resetPagina(); // recarga por onCambioPagina
      } else {
        _cargarCompras();
      }
    });
  }

  /// Filtro y orden en el navegador, solo sin paginación del servidor.
  void _filtrarLocal() {
    setState(() {
      _comprasFiltradas = _compras.where((compra) {
        // Filtro por proveedor
        final matchProveedor =
            _filtroProveedorController.text.isEmpty ||
            compra.proveedorNombre.toLowerCase().contains(
              _filtroProveedorController.text.toLowerCase(),
            );

        // Filtro por producto comprado (busca en el nombre de cada item de la compra)
        final matchProducto =
            _filtroProductoController.text.isEmpty ||
            compra.items.any((item) => item.ingredienteNombre
                .toLowerCase()
                .contains(_filtroProductoController.text.toLowerCase()));

        // Filtro por fecha inicio
        final matchFechaInicio =
            _fechaInicio == null ||
            compra.fechaFactura.isAfter(_fechaInicio!) ||
            compra.fechaFactura.isAtSameMomentAs(_fechaInicio!);

        // Filtro por fecha fin
        final matchFechaFin =
            _fechaFin == null ||
            compra.fechaFactura.isBefore(_fechaFin!.add(Duration(days: 1)));

        // Filtro cuentas por pagar
        final matchCuentasPorPagar =
            !_soloCuentasPorPagar || compra.esCreditoPendiente;

        return matchProveedor &&
            matchProducto &&
            matchFechaInicio &&
            matchFechaFin &&
            matchCuentasPorPagar;
      }).toList();

      // Ordenar — usa fechaFactura como clave primaria y fechaCreacion como desempate
      if (_ordenamiento == 'reciente') {
        _comprasFiltradas.sort((a, b) {
          final cmp = b.fechaFactura.compareTo(a.fechaFactura);
          return cmp != 0 ? cmp : b.fechaCreacion.compareTo(a.fechaCreacion);
        });
      } else if (_ordenamiento == 'antiguo') {
        _comprasFiltradas.sort((a, b) {
          final cmp = a.fechaFactura.compareTo(b.fechaFactura);
          return cmp != 0 ? cmp : a.fechaCreacion.compareTo(b.fechaCreacion);
        });
      } else if (_ordenamiento == 'mayor') {
        _comprasFiltradas.sort((a, b) => b.total.compareTo(a.total));
      } else if (_ordenamiento == 'menor') {
        _comprasFiltradas.sort((a, b) => a.total.compareTo(b.total));
      }
      _total = _comprasFiltradas.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScreenHeader(
          icon: Icons.shopping_cart,
          title: 'Lista Compras',
          badge: '$_total',
          actions: [
            ScreenHeaderAction.secondary(
              icon: Icons.picture_as_pdf,
              label: 'Importar PDF',
              mobileLabel: 'PDF',
              onPressed: () => context.push('/facturas-compras/importar-pdf'),
            ),
            ScreenHeaderAction.primary(
              icon: Icons.add,
              label: 'Crear Compra',
              mobileLabel: 'Crear',
              onPressed: () => context.push('/facturas-compras'),
            ),
          ],
        ),
        // 📱 Antes los buscadores (número, fechas) quedaban fijos arriba y
        // solo la tabla scrolleaba adentro de su propio Expanded — en un
        // celular eso les tapaba media pantalla todo el tiempo. Ahora todo
        // (buscadores + tabla) va en un solo scroll vertical, así que al
        // subir la lista los buscadores se van con ella.
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(context.isMobile ? 12 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPrimeraFilaFiltros(),
                const SizedBox(height: 16),
                _buildSegundaFilaFiltros(),
                const SizedBox(height: 16),
                _buildTabla(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPrimeraFilaFiltros() {
    final isMobile = context.isMobile;
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade800),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Nombre Proveedor
          SizedBox(
            width: isMobile ? double.infinity : 260,
            child: _buildCampoFiltro(
              controller: _filtroProveedorController,
              hint: 'Nombre Proveedor',
              onChanged: (_) => _aplicarFiltros(),
            ),
          ),
          // Producto comprado
          SizedBox(
            width: isMobile ? double.infinity : 260,
            child: _buildCampoFiltro(
              controller: _filtroProductoController,
              hint: 'Producto',
              onChanged: (_) => _aplicarFiltros(),
            ),
          ),

          // Botón Buscar
          ElevatedButton.icon(
            onPressed: _aplicarFiltros,
            icon: Icon(Icons.search, color: Colors.white),
            label: Text(
              'Buscar',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 24, vertical: isMobile ? 12 : 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),

        ],
      ),
    );
  }

  Widget _buildSegundaFilaFiltros() {
    final isMobile = context.isMobile;
    final fechaAncho = isMobile ? double.infinity : 200.0;
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade800),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Fecha Inicio
          SizedBox(
            width: fechaAncho,
            child: _buildCampoFecha(
              label: 'Fecha Inicio',
              fecha: _fechaInicio,
              onTap: () async {
                final fecha = await showDatePicker(
                  context: context,
                  initialDate: _fechaInicio ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(Duration(days: 365)),
                  builder: (context, child) {
                    return Theme(
                      data: Theme.of(context).copyWith(
                        colorScheme: Theme.of(
                          context,
                        ).colorScheme.copyWith(primary: AppTheme.primary),
                      ),
                      child: child!,
                    );
                  },
                );
                if (fecha != null) {
                  setState(() => _fechaInicio = fecha);
                  _aplicarFiltros();
                }
              },
              onClear: () {
                setState(() => _fechaInicio = null);
                _aplicarFiltros();
              },
            ),
          ),
          // Fecha Fin
          SizedBox(
            width: fechaAncho,
            child: _buildCampoFecha(
              label: 'Fecha Fin',
              fecha: _fechaFin,
              onTap: () async {
                final fecha = await showDatePicker(
                  context: context,
                  initialDate: _fechaFin ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(Duration(days: 365)),
                  builder: (context, child) {
                    return Theme(
                      data: Theme.of(context).copyWith(
                        colorScheme: Theme.of(
                          context,
                        ).colorScheme.copyWith(primary: AppTheme.primary),
                      ),
                      child: child!,
                    );
                  },
                );
                if (fecha != null) {
                  setState(() => _fechaFin = fecha);
                  _aplicarFiltros();
                }
              },
              onClear: () {
                setState(() => _fechaFin = null);
                _aplicarFiltros();
              },
            ),
          ),
          // Checkbox Cuentas por Pagar
          Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade700),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _soloCuentasPorPagar,
                  onChanged: (value) {
                    setState(() => _soloCuentasPorPagar = value ?? false);
                    _aplicarFiltros();
                  },
                  activeColor: AppTheme.primary,
                  side: BorderSide(color: Colors.grey.shade500),
                ),
                Text(
                  'Cuentas por\nPagar',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 12),
                ),
              ],
            ),
          ),
          // Dropdown Ordenamiento
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade700),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _ordenamiento,
                dropdownColor: Theme.of(context).colorScheme.surface,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 14),
                icon: Icon(Icons.arrow_drop_down, color: Colors.grey),
                items: [
                  DropdownMenuItem(
                    value: 'reciente',
                    child: Text('Compra más reciente'),
                  ),
                  DropdownMenuItem(
                    value: 'antiguo',
                    child: Text('Compra más antigua'),
                  ),
                  DropdownMenuItem(value: 'mayor', child: Text('Mayor valor')),
                  DropdownMenuItem(value: 'menor', child: Text('Menor valor')),
                ],
                onChanged: (value) {
                  setState(() => _ordenamiento = value ?? 'reciente');
                  _aplicarFiltros();
                },
              ),
            ),
          ),
          // Dropdown Ubicación
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey.shade700),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _ubicacion,
                dropdownColor: Theme.of(context).colorScheme.surface,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 14),
                icon: Icon(Icons.arrow_drop_down, color: Colors.grey),
                items: [
                  DropdownMenuItem(value: 'TODAS', child: Text('Ubicación')),
                  DropdownMenuItem(value: 'BODEGA', child: Text('BODEGA')),
                  DropdownMenuItem(value: 'TIENDA', child: Text('TIENDA')),
                ],
                onChanged: (value) {
                  setState(() => _ubicacion = value ?? 'TODAS');
                  _aplicarFiltros();
                },
              ),
            ),
          ),

        ],
      ),
    );
  }

  Widget _buildCampoFiltro({
    required TextEditingController controller,
    required String hint,
    required Function(String) onChanged,
  }) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Colors.grey.shade500),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surface,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade700),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade700),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: AppTheme.primary, width: 2),
        ),
      ),
    );
  }

  Widget _buildCampoFecha({
    required String label,
    required DateTime? fecha,
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade700),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                fecha != null
                    ? '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}'
                    : label,
                style: TextStyle(
                  color: fecha != null
                      ? Theme.of(context).colorScheme.onSurface
                      : Colors.grey.shade500,
                  fontSize: 14,
                ),
              ),
            ),
            if (fecha != null)
              MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                onTap: onClear,
                child: Icon(Icons.close, color: Colors.grey, size: 18),
              ),
              )
            else
              Icon(Icons.calendar_today, color: Colors.grey, size: 18),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildTabla() {
    if (_isLoading) {
      return const SkeletonList(itemCount: 8);
    }

    const double minWidth = 820;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade800),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final needScroll = constraints.maxWidth < minWidth;
        final content = SizedBox(
          width: needScroll ? minWidth : constraints.maxWidth,
          child: Column(
            children: [
              // Encabezado
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Row(
                  children: [
                    _buildEncabezadoColumna('#', flex: 1),
                    _buildEncabezadoColumna('N° Factura', flex: 3),
                    _buildEncabezadoColumna('Proveedor', flex: 4),
                    _buildEncabezadoColumna('Fecha', flex: 2),
                    _buildEncabezadoColumna('Total', flex: 2, align: TextAlign.right),
                    _buildEncabezadoColumna('Por pagar', flex: 2, align: TextAlign.right),
                    _buildEncabezadoColumna('Estado', flex: 2, align: TextAlign.center),
                    _buildEncabezadoColumna('Acciones', flex: 3, align: TextAlign.center),
                  ],
                ),
              ),

              // Filas
              _comprasFiltradas.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.shopping_cart_outlined, size: 64, color: Colors.grey.shade600),
                          SizedBox(height: 16),
                          Text('No hay compras registradas',
                              style: TextStyle(color: Colors.grey.shade400, fontSize: 16)),
                        ],
                      ),
                    )
                  // shrinkWrap + NeverScrollableScrollPhysics: esta lista ya
                  // no es la que scrollea (ahora lo hace el SingleChildScrollView
                  // exterior que también incluye los buscadores), solo se
                  // dimensiona a su contenido.
                  : Builder(builder: (context) {
                      // Con paginación del servidor ya llega solo la página.
                      final visibles = _paginadoServidor
                          ? _comprasFiltradas
                          : paginarLista(_comprasFiltradas);
                      return ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: visibles.length,
                        itemBuilder: (context, index) =>
                            _buildFilaTabla(visibles[index], index),
                      );
                    }),
              buildPaginacion(totalItems: _total),
            ],
          ),
        );
        return needScroll
            ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: content)
            : content;
      }),
    );
  }

  Widget _buildEncabezadoColumna(
    String texto, {
    int flex = 1,
    TextAlign align = TextAlign.left,
  }) {
    return Expanded(
      flex: flex,
      child: Text(
        texto,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
        textAlign: align,
      ),
    );
  }

  Widget _buildFilaTabla(FacturaCompra compra, int index) {
    final cs = Theme.of(context).colorScheme;
    // Antes esto mostraba siempre "Pagada" con $0 por pagar sin importar el
    // estado real (ver commit "compras siempre pagadas en la lista") — eso
    // ocultaba las compras a crédito, que sí quedan pendientes hasta que se
    // abonan desde Cartera > Cuentas por Pagar. Se deriva de campos propios
    // del frontend (pagadoDesdeCaja, origenCompra) en vez del 'estado'/'pagado'
    // que manda el backend, que es el que motivó ese hardcode en su momento.
    final pendiente = compra.esCreditoPendiente;
    final porPagar = pendiente ? compra.total : 0.0;

    final numeroCorto = compra.id != null && compra.id!.length >= 4
        ? 'OC${compra.id!.substring(compra.id!.length - 4).toUpperCase()}'
        : 'OC${(index + 1).toString().padLeft(3, '0')}';

    final fecha =
        '${compra.fechaFactura.year}-${compra.fechaFactura.month.toString().padLeft(2, '0')}-${compra.fechaFactura.day.toString().padLeft(2, '0')}';

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(bottom: BorderSide(color: Colors.grey.shade800, width: 0.5)),
      ),
      child: Row(
        children: [
          // #
          Expanded(
            flex: 1,
            child: Text(numeroCorto, style: TextStyle(color: cs.onSurface.withValues(alpha: 0.6), fontSize: 11)),
          ),

          // N° Factura
          Expanded(
            flex: 3,
            child: Text(
              compra.numeroFactura,
              style: TextStyle(color: cs.onSurface, fontSize: 12, fontWeight: FontWeight.w500),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Proveedor
          Expanded(
            flex: 4,
            child: Text(
              compra.proveedorNombre,
              style: TextStyle(color: cs.onSurface, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          // Fecha
          Expanded(
            flex: 2,
            child: Text(fecha, style: TextStyle(color: cs.onSurface.withValues(alpha: 0.7), fontSize: 12)),
          ),

          // Total
          Expanded(
            flex: 2,
            child: Text(
              '\$${formatNumberWithDots(compra.total)}',
              style: TextStyle(color: cs.onSurface, fontSize: 12, fontWeight: FontWeight.w600),
              textAlign: TextAlign.right,
            ),
          ),

          // Por pagar
          Expanded(
            flex: 2,
            child: Text(
              '\$${formatNumberWithDots(porPagar)}',
              style: TextStyle(color: AppTheme.success, fontSize: 12, fontWeight: FontWeight.w600),
              textAlign: TextAlign.right,
            ),
          ),

          // Estado
          Expanded(
            flex: 2,
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (pendiente ? AppTheme.warning : AppTheme.success)
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  pendiente ? 'Pendiente' : 'Pagada',
                  style: TextStyle(
                    color: pendiente ? AppTheme.warning : AppTheme.success,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),

          // Acciones: Editar | Eliminar | DS
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _accionBtn(
                  icon: Icons.edit,
                  color: AppTheme.success,
                  tooltip: 'Editar compra',
                  onPressed: () => context.push('/facturas-compras', extra: compra).then((_) => _cargarDatos()),
                ),
                SizedBox(width: 4),
                _accionBtn(
                  icon: Icons.delete,
                  color: Colors.red,
                  tooltip: 'Eliminar',
                  onPressed: () => _confirmarEliminarCompra(compra),
                ),
                SizedBox(width: 4),
                _accionBtn(
                  icon: Icons.file_present_rounded,
                  color: AppTheme.primary,
                  tooltip: 'Documento Soporte',
                  onPressed: () => showDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => DocumentoSoporteDialog(compra: compra),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _accionBtn({required IconData icon, required Color color, required String tooltip, required VoidCallback onPressed}) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
          child: Icon(icon, color: color, size: 16),
        ),
      ),
    );
  }

  // Método para confirmar la eliminación de una compra
  Future<void> _confirmarEliminarCompra(FacturaCompra compra) async {
    final result = await showMotivoEliminacionDialog(
      context,
      titulo: 'Eliminar Compra',
      mensaje: '¿Estás seguro de que deseas eliminar la compra ${compra.numeroFactura}?\n\n'
          'Se revertirá el inventario asociado a esta compra.',
      hintText: 'Ej: Factura duplicada, error de digitación...',
    );

    if (result != null) {
      setState(() => _isLoading = true);
      try {
        // El stock lo revierte el backend al eliminar: hacerlo también aquí lo restaba dos veces.
        final resultado = await _facturaCompraService.eliminarFacturaCompra(
          compra.id!,
          motivoEliminacion: result.isNotEmpty ? result : null,
        );

        if (resultado['success'] == true) {
          showSuccessSnackBar(context, 'Compra eliminada correctamente. Stock revertido.');
          await _cargarDatos();
        } else {
          showErrorDialog(context, resultado['message'] ?? 'No se pudo eliminar la compra');
        }
      } catch (e) {
        showErrorDialog(context, 'Error al eliminar compra: ${errorMessage(e)}');
      } finally {
        setState(() => _isLoading = false);
      }
    }
  }
}
