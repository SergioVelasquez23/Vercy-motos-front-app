import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../config/constants.dart';
import '../theme/app_theme.dart';
import '../models/movimiento_inventario.dart';
import '../services/inventario_service.dart';
import '../widgets/loading_indicator.dart';
import '../utils/api_error.dart';
import '../utils/pagination_mixin.dart';

class HistorialInventarioScreen extends StatefulWidget {
  const HistorialInventarioScreen({super.key});

  @override
  _HistorialInventarioScreenState createState() =>
      _HistorialInventarioScreenState();
}

class _HistorialInventarioScreenState extends State<HistorialInventarioScreen>
    with PaginacionMixin<HistorialInventarioScreen> {
  final InventarioService _inventarioService = InventarioService();

  // Estados de UI
  bool _isLoading = true;
  String _error = '';

  // Filtros y datos
  List<MovimientoInventario> _movimientos = [];
  List<MovimientoInventario> _movimientosFiltrados = [];
  DateTime _fechaDesde = DateTime.now().subtract(Duration(days: 30));
  DateTime _fechaHasta = DateTime.now();
  String _productoSeleccionado = 'Todos los productos';
  String _tipoMovimientoSeleccionado = '-- Tipo --';

  // Controladores
  final TextEditingController _searchController = TextEditingController();

  /// El servidor filtra y pagina (`/api/inventario/movimientos/pagina`):
  /// antes se bajaban hasta 2000 movimientos y se filtraba aquí. Sin ese
  /// endpoint se vuelve a lo de antes ([_aplicarFiltrosLocal]).
  bool _paginadoServidor = true;
  int _total = 0;
  Timer? _debounceFiltros;
  /// Productos y tipos con movimientos en el rango de fechas (del servidor).
  List<String> _productosDelRango = [];
  List<String> _tiposDelRango = [];

  @override
  int get itemsPorPaginaPorDefecto => 50;

  @override
  void onCambioPagina() {
    if (_paginadoServidor) _cargarMovimientos();
  }

  List<MovimientoInventario> get _visibles =>
      _paginadoServidor ? _movimientosFiltrados : paginarLista(_movimientosFiltrados);

  @override
  void initState() {
    super.initState();
    _cargarMovimientos();
  }

  @override
  void dispose() {
    _debounceFiltros?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _cargarMovimientos() async {
    setState(() => _isLoading = true);

    try {
      final desde = DateTime(_fechaDesde.year, _fechaDesde.month, _fechaDesde.day);
      final hasta = DateTime(_fechaHasta.year, _fechaHasta.month, _fechaHasta.day, 23, 59, 59, 999);
      final pagina = await _inventarioService.obtenerMovimientosPagina(
        page: paginaActual,
        size: itemsPorPagina,
        desde: desde,
        hasta: hasta,
        producto: _productoSeleccionado == 'Todos los productos' ? null : _productoSeleccionado,
        tipo: _tipoMovimientoSeleccionado == '-- Tipo --' ? null : _tipoMovimientoSeleccionado,
        texto: _searchController.text,
      );
      if (!mounted) return;

      setState(() {
        _paginadoServidor = pagina.esPaginado;
        _movimientos = pagina.items;
        _movimientosFiltrados = pagina.items;
        _total = pagina.total;
        _productosDelRango = List<String>.from(pagina.extra['productos'] ?? const []);
        _tiposDelRango = List<String>.from(pagina.extra['tipos'] ?? const []);
        _isLoading = false;
        _error = '';
      });

      if (!pagina.esPaginado) _aplicarFiltrosLocal();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e);
        _isLoading = false;
      });
    }
  }


  // ✅ COMENTADO: Este método no se usa porque el endpoint no existe
  // Future<void> _sincronizarInventario() async {
  //   try {
  //     final confirmar = await showDialog<bool>(
  //       context: context,
  //       builder: (context) => AlertDialog(
  //         backgroundColor: Color(kCardBackgroundDark),
  //         title: Text(
  //           'Sincronizar Inventario',
  //           style: TextStyle(color: Color(kTextDark)),
  //         ),
  //         content: Text(
  //           '¿Desea sincronizar el inventario con los ingredientes? Esto puede tardar unos momentos.',
  //           style: TextStyle(color: Color(kTextDark)),
  //         ),
  //         actions: [
  //           TextButton(
  //             onPressed: () => Navigator.pop(context, false),
  //             child: Text('Cancelar'),
  //           ),
  //           TextButton(
  //             onPressed: () => Navigator.pop(context, true),
  //             child: Text('Sincronizar'),
  //           ),
  //         ],
  //       ),
  //     );
  //
  //     if (confirmar == true) {
  //       showDialog(
  //         context: context,
  //         barrierDismissible: false,
  //         builder: (context) => AlertDialog(
  //           backgroundColor: Color(kCardBackgroundDark),
  //           content: Row(
  //             children: [
  //               CircularProgressIndicator(),
  //               SizedBox(width: 16),
  //               Text(
  //                 'Sincronizando...',
  //                 style: TextStyle(color: Color(kTextDark)),
  //               ),
  //             ],
  //           ),
  //         ),
  //       );
  //
  //       final resultado = await _inventarioService
  //           .sincronizarInventarioConIngredientes();
  //       Navigator.pop(context);
  //
  //       ScaffoldMessenger.of(context).showSnackBar(
  //         SnackBar(
  //           content: Text(
  //             'Sincronización completada. ${resultado['ingredientesCreados']} creados, ${resultado['ingredientesSincronizados']} sincronizados.',
  //           ),
  //           backgroundColor: Colors.green,
  //         ),
  //       );
  //
  //       _cargarMovimientos();
  //     }
  //   } catch (e) {
  //     Navigator.pop(context);
  //     ScaffoldMessenger.of(context).showSnackBar(
  //       SnackBar(
  //         content: Text('Error al sincronizar: $e'),
  //         backgroundColor: Colors.red,
  //       ),
  //     );
  //   }
  // }

  // ✅ COMENTADO: Este método no se usa porque el endpoint no existe
  // Future<void> _limpiarMovimientosErroneos() async {
  //   try {
  //     final confirmar = await showDialog<bool>(
  //       context: context,
  //       builder: (context) => AlertDialog(
  //         backgroundColor: Color(kCardBackgroundDark),
  //         title: Text(
  //           'Limpiar Movimientos Erróneos',
  //           style: TextStyle(color: Color(kTextDark)),
  //         ),
  //         content: Text(
  //           '¿Desea eliminar los movimientos de inventario erróneos o inconsistentes? Esta acción no se puede deshacer.',
  //           style: TextStyle(color: Color(kTextDark)),
  //         ),
  //         actions: [
  //           TextButton(
  //             onPressed: () => Navigator.pop(context, false),
  //             child: Text('Cancelar'),
  //           ),
  //           TextButton(
  //             onPressed: () => Navigator.pop(context, true),
  //             child: Text('Limpiar', style: TextStyle(color: Colors.red)),
  //           ),
  //         ],
  //       ),
  //     );
  //
  //     if (confirmar == true) {
  //       showDialog(
  //         context: context,
  //         barrierDismissible: false,
  //         builder: (context) => AlertDialog(
  //           backgroundColor: Color(kCardBackgroundDark),
  //           content: Row(
  //             children: [
  //               CircularProgressIndicator(),
  //               SizedBox(width: 16),
  //               Text('Limpiando...', style: TextStyle(color: Color(kTextDark))),
  //             ],
  //           ),
  //         ),
  //       );
  //
  //       final resultado = await _inventarioService.limpiarMovimientosErroneos();
  //       Navigator.pop(context);
  //
  //       ScaffoldMessenger.of(context).showSnackBar(
  //         SnackBar(
  //           content: Text(
  //             'Limpieza completada. ${resultado['movimientosEliminados']} movimientos eliminados.',
  //           ),
  //           backgroundColor: Colors.orange,
  //         ),
  //       );
  //
  //       _cargarMovimientos();
  //     }
  //   } catch (e) {
  //     Navigator.pop(context);
  //     ScaffoldMessenger.of(context).showSnackBar(
  //       SnackBar(
  //         content: Text('Error al limpiar movimientos: $e'),
  //         backgroundColor: Colors.red,
  //       ),
  //     );
  //   }
  // }

  /// Un filtro cambió: primera página (con una pausa corta para no pedir una
  /// por tecla), o el filtro local con un backend sin paginación.
  void _aplicarFiltros() {
    if (!_paginadoServidor) {
      _aplicarFiltrosLocal();
      resetPagina();
      return;
    }
    _debounceFiltros?.cancel();
    _debounceFiltros = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      if (paginaActual != 0) {
        resetPagina(); // recarga por onCambioPagina
      } else {
        _cargarMovimientos();
      }
    });
  }

  void _aplicarFiltrosLocal() {
      
      
      
      
    
    List<MovimientoInventario> filtrados = List.from(_movimientos);

    // Filtro por rango de fechas
    filtrados = filtrados.where((movimiento) {
      final fechaMovimiento = movimiento.fecha;
      return fechaMovimiento.isAfter(_fechaDesde.subtract(Duration(days: 1))) &&
          fechaMovimiento.isBefore(_fechaHasta.add(Duration(days: 1)));
    }).toList();
    
      

    // Filtro por producto
    if (_productoSeleccionado != 'Todos los productos') {
      filtrados = filtrados.where((movimiento) {
        return movimiento.productoNombre.toLowerCase().contains(
          _productoSeleccionado.toLowerCase(),
        );
      }).toList();
    }

    // Filtro por tipo de movimiento
    if (_tipoMovimientoSeleccionado != '-- Tipo --') {
      filtrados = filtrados.where((movimiento) {
        return movimiento.tipoMovimiento.toLowerCase().contains(
          _tipoMovimientoSeleccionado.toLowerCase(),
        );
      }).toList();
    }

    // Filtro por texto de búsqueda
    final searchQuery = _searchController.text.toLowerCase();
    if (searchQuery.isNotEmpty) {
      filtrados = filtrados.where((movimiento) {
        return movimiento.productoNombre.toLowerCase().contains(searchQuery) ||
            movimiento.tipoMovimiento.toLowerCase().contains(searchQuery);
      }).toList();
    }

    // Ordenar por fecha descendente (más recientes primero)
    filtrados.sort((a, b) => b.fecha.compareTo(a.fecha));
    
       
    setState(() {
      _movimientosFiltrados = filtrados;
      _total = filtrados.length;
    });
  }

  Future<void> _seleccionarFecha(BuildContext context, bool esDesde) async {
    final DateTime? fechaSeleccionada = await showDatePicker(
      context: context,
      initialDate: esDesde ? _fechaDesde : _fechaHasta,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(Duration(days: 365)),
    );

    if (fechaSeleccionada != null) {
      setState(() {
        if (esDesde) {
          _fechaDesde = fechaSeleccionada;
        } else {
          _fechaHasta = fechaSeleccionada;
        }
      });
      _aplicarFiltros();
    }
  }

  // Obtener lista de productos disponibles
  List<String> get _productosDisponibles {
    Set<String> productos = {'Todos los productos'};
    if (_paginadoServidor) {
      // La página trae solo 50: los valores salen del servidor, y el elegido
      // se mantiene aunque ya no esté en el rango.
      return (productos
            ..addAll(_productosDelRango)
            ..add(_productoSeleccionado))
          .toList()
        ..sort();
    }
    for (var movimiento in _movimientos) {
      if (movimiento.productoNombre.isNotEmpty) {
        productos.add(movimiento.productoNombre);
      }
    }
    return productos.toList()..sort();
  }

  // Obtener lista de tipos de movimiento
  List<String> get _tiposMovimientoDisponibles {
    Set<String> tipos = {'-- Tipo --'};
    if (_paginadoServidor) {
      return (tipos
            ..addAll(_tiposDelRango)
            ..add(_tipoMovimientoSeleccionado))
          .toList()
        ..sort();
    }
    for (var movimiento in _movimientos) {
      if (movimiento.tipoMovimiento.isNotEmpty) {
        tipos.add(movimiento.tipoMovimiento);
      }
    }
    return tipos.toList()..sort();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.onSurface),
          onPressed: () =>
              context.go('/dashboard'),
        ),
        title: Text(
          'Historial de Inventario',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: Theme.of(context).colorScheme.onSurface),
            onPressed: _cargarMovimientos,
            tooltip: 'Actualizar datos',
          ),
        ],
      ),
      body: Column(
        children: [
          // Filtros compactos
          Container(
            padding: EdgeInsets.all(12.0),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7).withValues(alpha: 0.3),
                ),
              ),
            ),
            child: Column(
              children: [
                // Primera fila: Fechas
                Row(
                  children: [
                    Expanded(
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                        onTap: () => _seleccionarFecha(context, true),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today,
                                size: 16,
                                color: AppTheme.primary,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Desde:',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface,
                                  fontSize: 12,
                                ),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  DateFormat(kDateFormat).format(_fechaDesde),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context).colorScheme.onSurface,
                                  ),
                                  textAlign: TextAlign.right,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                        onTap: () => _seleccionarFecha(context, false),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.calendar_today,
                                size: 16,
                                color: AppTheme.primary,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Hasta:',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface,
                                  fontSize: 12,
                                ),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  DateFormat(kDateFormat).format(_fechaHasta),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context).colorScheme.onSurface,
                                  ),
                                  textAlign: TextAlign.right,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                // Segunda fila: Filtros y búsqueda
                Row(
                  children: [
                    // Filtro por producto
                    Expanded(
                      flex: 2,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(8.0),
                        ),
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _productoSeleccionado,
                          items: _productosDisponibles.map((producto) {
                            return DropdownMenuItem(
                              value: producto,
                              child: Text(
                                producto,
                                style: TextStyle(
                                  color: producto == 'Todos los productos'
                                      ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)
                                      : Theme.of(context).colorScheme.onSurface,
                                  fontSize: 12,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (value) {
                            setState(() {
                              _productoSeleccionado = value!;
                              _aplicarFiltros();
                            });
                          },
                          dropdownColor: Theme.of(context).colorScheme.surface,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                          underline: Container(),
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    // Filtro por tipo
                    Expanded(
                      flex: 1,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(8.0),
                        ),
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _tipoMovimientoSeleccionado,
                          items: _tiposMovimientoDisponibles.map((tipo) {
                            return DropdownMenuItem(
                              value: tipo,
                              child: Text(
                                tipo,
                                style: TextStyle(
                                  color: tipo == '-- Tipo --'
                                      ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7)
                                      : Theme.of(context).colorScheme.onSurface,
                                  fontSize: 12,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (value) {
                            setState(() {
                              _tipoMovimientoSeleccionado = value!;
                              _aplicarFiltros();
                            });
                          },
                          dropdownColor: Theme.of(context).colorScheme.surface,
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                          underline: Container(),
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    // Campo de búsqueda
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (_) => _aplicarFiltros(),
                        decoration: InputDecoration(
                          hintText: 'Buscar...',
                          hintStyle: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                            fontSize: 12,
                          ),
                          prefixIcon: Icon(
                            Icons.search,
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
                          ),
                          filled: true,
                          fillColor: Theme.of(context).colorScheme.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8.0),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      onPressed: _aplicarFiltros,
                      child: Icon(Icons.search, color: Colors.white, size: 18),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // TABLA QUE OCUPA TODO EL ANCHO Y ALTO DISPONIBLE
          Expanded(
            child: _isLoading
                ? LoadingIndicator()
                : _error.isNotEmpty
                ? Center(
                    child: Text(_error, style: TextStyle(color: Colors.red)),
                  )
                : _movimientosFiltrados.isEmpty
                ? Center(
                    child: Text(
                      'No se encontraron movimientos',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 16,
                      ),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      return Container(
                        width: constraints.maxWidth,
                        height: constraints.maxHeight,
                        color: Theme.of(context).colorScheme.surface,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: MediaQuery.of(context)
                                .size
                                .width, // Sin ancho mínimo, usar solo el ancho de pantalla
                            child: Column(
                              children: [
                                // ENCABEZADO FIJO GRANDE
                                Container(
                                  height: 80,
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: AppTheme.primary.withValues(alpha: 0.2),
                                    border: Border(
                                      bottom: BorderSide(
                                        color: Colors.grey.withValues(alpha: 0.5),
                                        width: 2,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 2,
                                        child: Center(
                                          child: Text(
                                            'FECHA',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Center(
                                          child: Text(
                                            'PRODUCTO',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Center(
                                          child: Text(
                                            'MOTIVO',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Center(
                                          child: Text(
                                            'TIPO',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 8,
                                          ),
                                          child: Text(
                                            'Stock\nInicial',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11,
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 8,
                                          ),
                                          child: Text(
                                            'Cantidad\nMovida',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11,
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Container(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 8,
                                          ),
                                          child: Text(
                                            'Stock\nFinal',
                                            style: TextStyle(
                                              color: Theme.of(context).colorScheme.onSurface,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 11,
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // CONTENIDO QUE OCUPA TODO EL RESTO
                                Expanded(
                                  child: ListView.builder(
                                    itemCount: _visibles.length,
                                    itemBuilder: (context, index) {
                                      final movimiento = _visibles[index];
                                      bool esEntrada = movimiento.tipoMovimiento
                                          .toLowerCase()
                                          .contains('entrada');
                                      bool esSalida = movimiento.tipoMovimiento
                                          .toLowerCase()
                                          .contains('salida');

                                      Color colorCantidad =
                                          Theme.of(context).colorScheme.onSurface;
                                      if (esEntrada) {
                                        colorCantidad = Colors.green;
                                      } else if (esSalida) {
                                        colorCantidad = Colors.red;
                                      }

                                      return Container(
                                        height: 80, // Filas MÁS GRANDES
                                        decoration: BoxDecoration(
                                          color: index % 2 == 0
                                              ? Colors.transparent
                                              : Colors.white.withValues(alpha: 0.02),
                                          border: Border(
                                            bottom: BorderSide(
                                              color: Colors.grey.withValues(alpha: 
                                                0.1,
                                              ),
                                            ),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              flex: 2,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Text(
                                                  DateFormat(
                                                    'dd/MM/yyyy\nHH:mm',
                                                  ).format(movimiento.fecha),
                                                  style: TextStyle(
                                                    color: Theme.of(context).colorScheme.onSurface,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 3,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Text(
                                                  movimiento.productoNombre,
                                                  style: TextStyle(
                                                    color: Theme.of(context).colorScheme.onSurface,
                                                    fontSize: 11,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  maxLines: 2,
                                                ),
                                              ),
                                            ),
                                            // Columna MOTIVO
                                            Expanded(
                                              flex: 3,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      movimiento.motivo,
                                                      style: TextStyle(
                                                        color: AppTheme
                                                            .textPrimary,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      maxLines: 1,
                                                    ),
                                                    if (movimiento.facturaNo !=
                                                            null &&
                                                        movimiento
                                                            .facturaNo!
                                                            .isNotEmpty)
                                                      Text(
                                                        'Ref: ${movimiento.facturaNo}',
                                                        style: TextStyle(
                                                          color: AppTheme
                                                              .textSecondary,
                                                          fontSize: 9,
                                                        ),
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    if (movimiento.proveedor !=
                                                            null &&
                                                        movimiento
                                                            .proveedor!
                                                            .isNotEmpty)
                                                      Text(
                                                        movimiento.proveedor!,
                                                        style: TextStyle(
                                                          color:
                                                              AppTheme.primary,
                                                          fontSize: 9,
                                                        ),
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Container(
                                                  padding: EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: esEntrada
                                                        ? Colors.green
                                                              .withValues(alpha: 0.2)
                                                        : esSalida
                                                        ? Colors.red
                                                              .withValues(alpha: 0.2)
                                                        : Colors.grey
                                                              .withValues(alpha: 0.2),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    movimiento.tipoMovimiento,
                                                    style: TextStyle(
                                                      color: esEntrada
                                                          ? Colors.green
                                                          : esSalida
                                                          ? Colors.red
                                                          : AppTheme
                                                                .textPrimary,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                    textAlign: TextAlign.center,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Text(
                                                  movimiento.cantidadAnterior
                                                      .toStringAsFixed(0),
                                                  style: TextStyle(
                                                    color: Theme.of(context).colorScheme.onSurface,
                                                    fontSize: 11,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Text(
                                                  '${esEntrada
                                                      ? '+'
                                                      : esSalida
                                                      ? '-'
                                                      : ''}${movimiento.cantidadMovimiento.toStringAsFixed(0)}',
                                                  style: TextStyle(
                                                    color: colorCantidad,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 2,
                                              child: Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: 4,
                                                  vertical: 8,
                                                ),
                                                child: Text(
                                                  movimiento.cantidadNueva
                                                      .toStringAsFixed(0),
                                                  style: TextStyle(
                                                    color: Theme.of(context).colorScheme.onSurface,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                buildPaginacion(totalItems: _total),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
