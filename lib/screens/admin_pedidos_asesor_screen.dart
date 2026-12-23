import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/pedido_asesor.dart';
import '../services/pedido_asesor_service.dart';
import '../theme/app_theme.dart';
import '../providers/user_provider.dart';
import '../providers/datos_cache_provider.dart';
import '../utils/currency_utils.dart';
import '../utils/api_error.dart';
import '../utils/dialogs_helper.dart';
import '../utils/snackbar_helper.dart';
import '../utils/pagination_mixin.dart';

class AdminPedidosAsesorScreen extends StatefulWidget {
  const AdminPedidosAsesorScreen({super.key});

  @override
  _AdminPedidosAsesorScreenState createState() =>
      _AdminPedidosAsesorScreenState();
}

class _AdminPedidosAsesorScreenState extends State<AdminPedidosAsesorScreen>
    with PaginacionMixin<AdminPedidosAsesorScreen> {
  final PedidoAsesorService _pedidoService = PedidoAsesorService();

  /// Sin paginación del servidor (backend viejo): todos los pedidos, para
  /// filtrar aquí.
  List<PedidoAsesor> _pedidos = [];
  /// Lo que se pinta: la página del servidor o, sin ella, el filtro local.
  List<PedidoAsesor> _pedidosFiltrados = [];
  bool _isLoading = false;
  String _filtroEstado = 'TODOS';
  /// El servidor filtra y pagina (`GET /api/pedidos-asesor/pagina`); sin ese
  /// endpoint se vuelve a la lista completa y al filtro de [_aplicarFiltros].
  bool _paginadoServidor = true;
  int _total = 0;

  @override
  int get itemsPorPaginaPorDefecto => 50;

  @override
  void onCambioPagina() {
    if (_paginadoServidor) _cargarPedidos();
  }

  // Selección múltiple (solo SUPERADMIN): se activa con pulsación larga sobre un pedido.
  final Set<String> _seleccionados = {};
  bool get _modoSeleccion => _seleccionados.isNotEmpty;

  void _alternarSeleccion(PedidoAsesor pedido) {
    final id = pedido.id;
    if (id == null) return;
    setState(() {
      if (!_seleccionados.remove(id)) _seleccionados.add(id);
    });
  }

  Future<void> _eliminarSeleccionados() async {
    final cantidad = _seleccionados.length;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar pedidos'),
        content: Text(
          '¿Eliminar $cantidad pedido(s)? Esta acción no se puede deshacer. '
          'Los pedidos facturados no se eliminan.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Eliminar', style: TextStyle(color: AppTheme.error)),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      final resultado = await _pedidoService.eliminarPedidosEnLote(_seleccionados.toList());
      if (!mounted) return;
      // El backend revierte los traslados de los pedidos pendientes eliminados, así que
      // el caché local de productos queda con stock viejo si no se limpia.
      Provider.of<DatosCacheProvider>(context, listen: false).limpiarProductos();
      setState(() => _seleccionados.clear());
      if (resultado.fallidos.isEmpty) {
        _mostrarExito('${resultado.eliminados} pedido(s) eliminado(s)');
      } else {
        _mostrarError(
          '${resultado.eliminados} eliminado(s). No se pudieron eliminar '
          '${resultado.fallidos.length}: ${resultado.fallidos.first}',
        );
      }
      _cargarPedidos();
    } catch (e) {
      _mostrarError('Error al eliminar pedidos: ${errorMessage(e)}');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final userProvider = Provider.of<UserProvider>(context, listen: false);
      if (userProvider.isAsesor) {
        context.go('/asesor-pedidos');
        return;
      }
    });
    _cargarPedidos();
  }

  Future<void> _cargarPedidos() async {
    setState(() => _isLoading = true);
    try {
      final pagina = await _pedidoService.obtenerPedidosPagina(
        page: paginaActual,
        size: itemsPorPagina,
        estado: _filtroEstado,
      );
      if (!mounted) return;
      setState(() {
        _paginadoServidor = pagina.esPaginado;
        if (pagina.esPaginado) {
          _pedidosFiltrados = pagina.items;
          _total = pagina.total;
          // Se borraron los últimos de esta página: ir a la última que existe.
          if (pagina.items.isEmpty && pagina.total > 0 && paginaActual > 0) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => irPagina(totalPaginas(pagina.total) - 1),
            );
          }
        } else {
          _pedidos = pagina.items;
          _aplicarFiltros();
        }
      });
    } catch (e) {
      _mostrarError('Error al cargar pedidos: ${errorMessage(e)}');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _aplicarFiltros() {
    setState(() {
      if (_filtroEstado == 'TODOS') {
        _pedidosFiltrados = List.from(_pedidos);
      } else {
        _pedidosFiltrados = _pedidos
            .where((p) => p.estado == _filtroEstado)
            .toList();
      }
      // Ordenar por fecha, más reciente primero
      _pedidosFiltrados.sort(
        (a, b) => b.fechaCreacion.compareTo(a.fechaCreacion),
      );
      _total = _pedidosFiltrados.length;
    });
  }

  void _seleccionarPedido(PedidoAsesor pedido) async {
    // Antes iba siempre a caja LOCAL. Se pregunta con qué caja se factura
    // (local o envíos) para que quede registrado en la caja correcta — el
    // backend también exige este dato en PUT /pedidos-asesor/:id/facturar.
    final tipoCaja = await showEleccionCajaDialog(context);
    if (tipoCaja == null || !mounted) return; // El usuario canceló

    final ruta = tipoCaja == 'ENVIOS' ? '/facturar-envios' : '/facturar';
    await context.push(ruta, extra: pedido);
    // Recargar lista al regresar
    _cargarPedidos();
  }

  Future<void> _cancelarPedido(String pedidoId) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text(
          'Cancelar Pedido',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        ),
        content: Text(
          '¿Estás seguro de que deseas cancelar este pedido?',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('No', style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Sí, Cancelar',
              style: TextStyle(color: AppTheme.error),
            ),
          ),
        ],
      ),
    );

    if (confirmar == true) {
      try {
        await _pedidoService.cancelarPedido(pedidoId);
        // El backend ya revierte el traslado y devuelve el stock, pero el
        // caché local de productos (DatosCacheProvider) no se entera solo —
        // sin esto, Productos/Facturación seguían mostrando el stock viejo
        // hasta que expirara el TTL, pareciendo que el producto no volvió.
        if (mounted) {
          Provider.of<DatosCacheProvider>(context, listen: false).limpiarProductos();
        }
        _mostrarExito('Pedido cancelado');
        _cargarPedidos();
      } catch (e) {
        _mostrarError('Error al cancelar pedido: ${errorMessage(e)}');
      }
    }
  }

  Color _getEstadoColor(String estado) {
    switch (estado) {
      // Estados dentro de la paleta de la app: azul (pendiente, el mismo azul
      // del recuadro interior de la card), morado (facturado) y gris neutro
      // (cancelado). Antes eran naranja, verde y rojo.
      case 'PENDIENTE':
        return AppTheme.primary;
      case 'FACTURADO':
        return AppTheme.secondary;
      case 'CANCELADO':
        return Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
      default:
        return Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          _modoSeleccion ? '${_seleccionados.length} seleccionado(s)' : 'Pedidos de Asesores',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
        ),
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        leading: _modoSeleccion
            ? IconButton(
                icon: Icon(Icons.close, color: Theme.of(context).colorScheme.onSurface),
                onPressed: () => setState(() => _seleccionados.clear()),
                tooltip: 'Cancelar selección',
              )
            : IconButton(
                icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.onSurface),
                onPressed: () => context.go('/dashboard'),
              ),
        actions: _modoSeleccion
            ? [
                IconButton(
                  icon: Icon(Icons.delete_outline, color: AppTheme.error),
                  onPressed: _eliminarSeleccionados,
                  tooltip: 'Eliminar seleccionados',
                ),
              ]
            : [
          IconButton(
            icon: Icon(Icons.add_circle_outline, color: Theme.of(context).colorScheme.onSurface),
            onPressed: () {
              context.push('/asesor-pedidos');
            },
            tooltip: 'Crear Nuevo Pedido',
          ),
          IconButton(
            icon: Icon(Icons.refresh, color: Theme.of(context).colorScheme.onSurface),
            onPressed: _cargarPedidos,
            tooltip: 'Recargar',
          ),
        ],
      ),
      body: Column(
        children: [
          _buildFiltros(),
          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(color: AppTheme.primary),
                  )
                : _pedidosFiltrados.isEmpty
                ? _buildEmptyState()
                : _buildPedidosList(),
          ),
        ],
      ),
    );
  }

  Widget _buildFiltros() {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: AppTheme.primary.withValues(alpha: 0.3)),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Text(
              'Estado:',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(width: 12),
            _buildFiltroChip('TODOS'),
            _buildFiltroChip('PENDIENTE'),
            _buildFiltroChip('FACTURADO'),
            _buildFiltroChip('CANCELADO'),
          ],
        ),
      ),
    );
  }

  Widget _buildFiltroChip(String estado) {
    final isSelected = _filtroEstado == estado;
    return Padding(
      padding: EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(estado),
        selected: isSelected,
        onSelected: (selected) {
          if (_filtroEstado == estado) return;
          setState(() => _filtroEstado = estado);
          if (!_paginadoServidor) {
            _aplicarFiltros();
            resetPagina();
          } else if (paginaActual == 0) {
            _cargarPedidos();
          } else {
            // resetPagina recarga por onCambioPagina.
            resetPagina();
          }
        },
        selectedColor: AppTheme.primary,
        backgroundColor: Theme.of(context).colorScheme.surface,
        labelStyle: TextStyle(
          color: isSelected ? Colors.white : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.inbox, size: 80, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)),
          SizedBox(height: 16),
          Text(
            'No hay pedidos ${_filtroEstado == "TODOS" ? "" : _filtroEstado.toLowerCase() + "s"}',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7), fontSize: 16),
          ),
        ],
      ),
    );
  }

  Widget _buildPedidosList() {
    // Con paginación del servidor ya llega solo la página actual.
    final visibles =
        _paginadoServidor ? _pedidosFiltrados : paginarLista(_pedidosFiltrados);
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.all(16),
            itemCount: visibles.length,
            itemBuilder: (context, index) => _buildPedidoCard(visibles[index]),
          ),
        ),
        buildPaginacion(totalItems: _total),
      ],
    );
  }

  Widget _buildPedidoCard(PedidoAsesor pedido) {
    final seleccionado = pedido.id != null && _seleccionados.contains(pedido.id);
    final esSuperAdmin = Provider.of<UserProvider>(context, listen: false).isSuperAdmin;
    // Los facturados no se pueden eliminar, así que no se ofrecen para selección.
    final seleccionable = esSuperAdmin && pedido.estado != 'FACTURADO';
    return Card(
      color: seleccionado
          ? AppTheme.secondary.withValues(alpha: 0.10)
          : Theme.of(context).colorScheme.surface,
      margin: EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: seleccionado
            ? BorderSide(color: AppTheme.secondary, width: 2)
            : BorderSide(color: _getEstadoColor(pedido.estado).withValues(alpha: 0.5)),
      ),
      child: InkWell(
        onLongPress: seleccionable ? () => _alternarSeleccion(pedido) : null,
        onTap: _modoSeleccion
            ? (seleccionable ? () => _alternarSeleccion(pedido) : null)
            : pedido.estado == 'PENDIENTE'
                ? () => _seleccionarPedido(pedido)
                : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: pedido.estado == 'PENDIENTE'
              ? BoxDecoration(
                  border: Border.all(
                    color: AppTheme.primary.withValues(alpha: 0.3),
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(12),
                )
              : null,
          padding: EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.person,
                              color: AppTheme.primary,
                              size: 20,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                pedido.clienteNombre,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.badge,
                              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                              size: 16,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Asesor: ${pedido.asesorNombre}',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _getEstadoColor(
                            pedido.estado,
                          ).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _getEstadoColor(pedido.estado),
                          ),
                        ),
                        child: Text(
                          pedido.estado,
                          style: TextStyle(
                            color: _getEstadoColor(pedido.estado),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      if (pedido.estado == 'PENDIENTE') ...[
                        SizedBox(height: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.touch_app,
                              color: AppTheme.primary,
                              size: 16,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'Click para procesar',
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              SizedBox(height: 12),
              Divider(color: AppTheme.primary.withValues(alpha: 0.3)),
              SizedBox(height: 8),
              // Items
              Text(
                'Productos (${pedido.items.length}):',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 4),
              ...pedido.items
                  .take(3)
                  .map(
                    (item) => Padding(
                      padding: EdgeInsets.only(left: 8, top: 2),
                      child: Text(
                        '• ${item.productoNombre} x${item.cantidad} - ${CurrencyUtils.format(item.subtotal)}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
              if (pedido.items.length > 3)
                Padding(
                  padding: EdgeInsets.only(left: 8, top: 2),
                  child: Text(
                    '... y ${pedido.items.length - 3} más',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              if (pedido.observaciones != null &&
                  pedido.observaciones!.isNotEmpty) ...[
                SizedBox(height: 8),
                Text(
                  'Observaciones:',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  pedido.observaciones!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
              SizedBox(height: 12),
              // Footer
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total: ${CurrencyUtils.format(pedido.total)}',
                        style: TextStyle(
                          color: AppTheme.primary,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _formatearFecha(pedido.fechaCreacion),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (pedido.estado == 'PENDIENTE') ...[
                        IconButton(
                          icon: Icon(Icons.cancel, color: AppTheme.error),
                          onPressed: () => _cancelarPedido(pedido.id!),
                          tooltip: 'Cancelar pedido',
                        ),
                        SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: () => _seleccionarPedido(pedido),
                          icon: Icon(Icons.arrow_forward, color: Colors.white),
                          label: Text(
                            'Facturar',
                            style: TextStyle(color: Colors.white),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ],
                      if (pedido.estado == 'FACTURADO' &&
                          pedido.fechaFacturacion != null)
                        Text(
                          'Facturado ${_formatearFecha(pedido.fechaFacturacion!)}',
                          style: TextStyle(color: _getEstadoColor('FACTURADO'), fontSize: 11),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatearFecha(DateTime fecha) {
    // Formato 12 horas con AM/PM
    final hour24 = fecha.hour;
    final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
    final period = hour24 >= 12 ? 'PM' : 'AM';
    return '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year} '
        '${hour12.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')} $period';
  }

  void _mostrarError(String mensaje) {
    showErrorDialog(context, mensaje);
  }

  void _mostrarExito(String mensaje) {
    showSuccessSnackBar(context, mensaje);
  }
}
