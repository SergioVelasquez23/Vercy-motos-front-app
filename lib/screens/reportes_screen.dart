import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../services/reportes_service.dart';
import '../services/cliente_service.dart';
import '../services/producto_service.dart';
import '../models/cliente.dart';
import '../models/producto.dart';
import '../utils/currency_utils.dart';
import '../utils/api_error.dart';

class ReportesScreen extends StatefulWidget {
  final int initialReportIndex;

  const ReportesScreen({super.key, this.initialReportIndex = 0});

  @override
  _ReportesScreenState createState() => _ReportesScreenState();
}

class _ReportesScreenState extends State<ReportesScreen>
    with SingleTickerProviderStateMixin {
  Color get primary => AppTheme.primary;
  Color get bgDark => Theme.of(context).scaffoldBackgroundColor;
  Color get cardBg => Theme.of(context).colorScheme.surface;
  Color get textDark => Theme.of(context).colorScheme.onSurface;
  Color get textLight => Theme.of(context).colorScheme.onSurface.withOpacity(0.6);
  Color get accentOrange => AppTheme.secondary;

  late TabController _tabController;
  DateTime _fechaInicio = DateTime.now().subtract(Duration(days: 7));
  DateTime _fechaFin = DateTime.now();
  String _periodoSeleccionado = 'Últimos 7 días';
  bool _mostrarFiltrosAvanzados = false;
  String? _selectedProducto;
  String? _selectedCliente;
  String? _selectedFormaPago;

  // Estados de carga
  bool _isLoading = false;
  String? _errorMessage;
  final ReportesService _reportesService = ReportesService();
  final ClienteService _clienteService = ClienteService();
  final ProductoService _productoService = ProductoService();

  // Listas de clientes y productos
  List<Cliente> _clientes = [];
  List<Producto> _productos = [];

  // Datos para los gráficos (ya no simulados)
  List<Map<String, dynamic>> _ventasPorDia = [];
  List<Map<String, dynamic>> _ventasTopProductos = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 6,
      vsync: this,
      initialIndex: widget.initialReportIndex,
    );

    // Agregar listener para cargar datos cuando cambia la pestaña
    _tabController.addListener(_handleTabChange);

    // Cargar datos iniciales (clientes, productos y reportes)
    _cargarDatosIniciales();
  }

  Future<void> _cargarDatosIniciales() async {
    // Cargar clientes y productos primero
    await Future.wait([_cargarClientes(), _cargarProductos()]);

    // Luego cargar datos de reportes
    _cargarDatos();
  }

  Future<void> _seleccionarFechaPersonalizada({required bool esInicio}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: esInicio ? _fechaInicio : _fechaFin,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      locale: const Locale('es', 'CO'),
      helpText: esInicio ? 'Fecha inicio' : 'Fecha fin',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (picked == null) return;
    setState(() {
      if (esInicio) {
        _fechaInicio = picked;
      } else {
        _fechaFin = picked;
      }
    });
    _cargarDatos();
  }

  Future<void> _cargarClientes() async {
    try {
      final clientes = await _clienteService.obtenerClientes();
      if (mounted) {
        setState(() {
          _clientes = clientes;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Error al cargar clientes: ${errorMessage(e)}';
        });
      }
    }
  }

  Future<void> _cargarProductos() async {
    try {
      final productos = await _productoService
          .getProductosLigeroParaDesplegables();
      if (mounted) {
        setState(() {
          _productos = productos;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Error al cargar productos: ${errorMessage(e)}';
        });
      }
    }
  }

  void _handleTabChange() {
    // Solo cargar datos cuando el tab se establece, no cuando se está deslizando
    if (_tabController.indexIsChanging) {
      _cargarDatos();
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await Future.wait([
        _cargarVentasPorDia(),
        _cargarTopProductos(),
      ]);

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
        
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Error al cargar datos: ${errorMessage(e)}';
        });
      }
    }
  }

  Future<void> _cargarVentasPorDia() async {
    try {
      // Determinar cuántos días cargar según el período seleccionado
      int diasParaCargar = 7; // Por defecto, últimos 7 días

      if (_periodoSeleccionado == 'Hoy') {
        diasParaCargar = 1;
      } else if (_periodoSeleccionado == 'Ayer') {
        diasParaCargar = 1;
      } else if (_periodoSeleccionado == 'Esta semana') {
        // Calcular días desde el inicio de la semana
        final hoy = DateTime.now();
        diasParaCargar = hoy.weekday;
      } else if (_periodoSeleccionado == 'Este mes') {
        // Calcular días desde el inicio del mes
        final hoy = DateTime.now();
        diasParaCargar = hoy.day;
      }

      final ventas = await _reportesService.getVentasPorDia(diasParaCargar);

      // Asegurarse de que los datos tienen el formato esperado
      final ventasFormateadas = ventas.map((item) {
        // Asegurar que siempre tenemos un campo 'ventas' aunque el backend envíe 'total'
        final venta = {...item};
        if (venta['total'] != null && venta['ventas'] == null) {
          venta['ventas'] = venta['total'];
        }
        return venta;
      }).toList();

      if (mounted) {
        setState(() {
          _ventasPorDia = ventasFormateadas;
        });
      }
    } catch (e) {
        
      rethrow;
    }
  }

  Future<void> _cargarTopProductos() async {
    try {
      final productos = await _reportesService.getTopProductos(5);

      if (mounted) {
        setState(() {
          _ventasTopProductos = productos;
        });
      }
    } catch (e) {
        
      rethrow;
    }
  }

  String _formatearNumero(dynamic valor) {
    if (valor == null) return '\$0';

    // Asegurarse de que el valor sea un entero
    int valorInt;
    if (valor is int) {
      valorInt = valor;
    } else if (valor is double) {
      valorInt = valor.round();
    } else {
      try {
        valorInt = int.parse(valor.toString());
      } catch (e) {

        return '\$0';
      }
    }

    return CurrencyUtils.format(valorInt.toDouble());
  }

  // Formatear la fecha
  String _formatFecha(dynamic fecha) {
    if (fecha == null) return 'N/A';

    try {
      if (fecha is DateTime) {
        return '${fecha.day}/${fecha.month}';
      } else if (fecha is String) {
        // Intentar parsear la fecha en formato ISO (yyyy-MM-dd)
        if (fecha.contains('T')) {
          // Formato ISO completo con hora
          final dt = DateTime.tryParse(fecha);
          if (dt != null) {
            return '${dt.day}/${dt.month}';
          }
        }

        final parts = fecha.split('-');
        if (parts.length >= 3) {
          // Mostrar día/mes
          return '${int.parse(parts[2])}/${int.parse(parts[1])}';
        }
        return fecha;
      }
      return 'N/A';
    } catch (e) {
        
      return 'N/A';
    }
  }

  // Extraer el valor de ventas de un mapa
  double _getVentasValue(Map<String, dynamic> item) {
    final ventasValue = item['ventas'] ?? item['total'] ?? 0;

    if (ventasValue is int) {
      return ventasValue.toDouble();
    }
    if (ventasValue is double) {
      return ventasValue;
    }

    try {
      return double.parse(ventasValue.toString());
    } catch (e) {
        
      return 0.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgDark,
      appBar: AppBar(
        automaticallyImplyLeading: true,
        leading: Navigator.canPop(context)
            ? IconButton(
                icon: Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () => Navigator.of(context).pop(),
              )
            : null,
        title: Text(
          'Reportes',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        backgroundColor: primary,
        elevation: 0,
      ),
      body: Column(
        children: [
          // Tabs movidos del AppBar al body (ahora scrolleable)
          Container(
            decoration: BoxDecoration(
              color: primary,
              border: Border(
                bottom: BorderSide(
                  color: Colors.white.withOpacity(0.2),
                  width: 1,
                ),
              ),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              indicatorColor: Colors.white,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorWeight: 3,
              tabs: [
                Tab(text: 'Dashboard'),
                Tab(text: 'Ventas'),
                Tab(text: 'Productos'),
                Tab(text: 'Pedidos'),
                Tab(text: 'Clientes'),
                Tab(text: 'Utilidad'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              physics: BouncingScrollPhysics(),
              children: [
                _buildDashboard(),
                _buildReporteVentas(),
                _buildReporteProductos(),
                _buildReportePedidos(),
                _buildReporteClientes(),
                _buildReporteUtilidad(),
              ],
            ),
          ),
        ],
      ),
      drawer: _buildMenuLateral(),
    );
  }

  Widget _buildMenuLateral() {
    return Drawer(
      backgroundColor: bgDark,
      child: Column(
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [primary, accentOrange],
              ),
            ),
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.analytics, color: Colors.white, size: 30),
                  SizedBox(width: 10),
                  Text(
                    'Reportes',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      shadows: [
                        Shadow(
                          offset: Offset(1, 1),
                          blurRadius: 3,
                          color: Theme.of(context).colorScheme.onSurface.withOpacity(0.3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          _buildDrawerItem(
            icon: Icons.dashboard,
            text: 'Dashboard',
            iconColor: primary,
            onTap: () => _tabController.animateTo(0),
            trailingIcon: null,
          ),
          _buildDrawerItem(
            icon: Icons.attach_money,
            text: 'Ventas',
            iconColor: primary,
            onTap: () => _tabController.animateTo(1),
            trailingIcon: null,
          ),
          _buildDrawerItem(
            icon: Icons.restaurant_menu,
            text: 'Productos',
            iconColor: primary,
            onTap: () => _tabController.animateTo(2),
            trailingIcon: null,
          ),
          _buildDrawerItem(
            icon: Icons.receipt_long,
            text: 'Pedidos',
            iconColor: primary,
            onTap: () => _tabController.animateTo(3),
            trailingIcon: null,
          ),
          _buildDrawerItem(
            icon: Icons.people,
            text: 'Clientes',
            iconColor: primary,
            onTap: () => _tabController.animateTo(4),
            trailingIcon: null,
          ),
          Spacer(),
          Divider(color: Colors.grey.withOpacity(0.3)),
          _buildDrawerItem(
            icon: Icons.home,
            text: 'Dashboard',
            iconColor: primary,
            onTap: () {
              Navigator.of(context).pop();
              context.go('/dashboard');
            },
            trailingIcon: null,
          ),
        ],
      ),
    );
  }

  Widget _buildDrawerItem({
    required IconData icon,
    required String text,
    required Color iconColor,
    required VoidCallback onTap,
    required Widget? trailingIcon,
  }) {
    return ListTile(
      leading: Icon(icon, color: iconColor),
      title: Text(text, style: TextStyle(color: textDark)),
      trailing: trailingIcon,
      onTap: onTap,
    );
  }

  Widget _buildFilterBar() {
    return Card(
      color: cardBg,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    decoration: InputDecoration(
                      labelText: 'Periodo',
                      labelStyle: TextStyle(color: textLight),
                      border: OutlineInputBorder(),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: primary),
                      ),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    style: TextStyle(color: textDark),
                    dropdownColor: cardBg,
                    initialValue: _periodoSeleccionado,
                    onChanged: (String? value) {
                      if (value != null) {
                        setState(() {
                          _periodoSeleccionado = value;
                          switch (value) {
                            case 'Hoy':
                              _fechaInicio = DateTime.now();
                              _fechaFin = DateTime.now();
                              break;
                            case 'Ayer':
                              _fechaInicio = DateTime.now().subtract(
                                Duration(days: 1),
                              );
                              _fechaFin = DateTime.now().subtract(
                                Duration(days: 1),
                              );
                              break;
                            case 'Esta semana':
                              _fechaInicio = DateTime.now().subtract(
                                Duration(days: DateTime.now().weekday - 1),
                              );
                              _fechaFin = DateTime.now();
                              break;
                            case 'Últimos 7 días':
                              _fechaInicio = DateTime.now().subtract(
                                Duration(days: 7),
                              );
                              _fechaFin = DateTime.now();
                              break;
                            case 'Este mes':
                              _fechaInicio = DateTime(
                                DateTime.now().year,
                                DateTime.now().month,
                                1,
                              );
                              _fechaFin = DateTime.now();
                              break;
                            case 'Personalizado':
                              // Mantener fechas actuales pero mostrar selector
                              break;
                          }
                        });
                        // Recargar datos con el nuevo período seleccionado
                        _cargarDatos();
                      }
                    },
                    items:
                        <String>[
                          'Hoy',
                          'Ayer',
                          'Esta semana',
                          'Últimos 7 días',
                          'Este mes',
                          'Personalizado',
                        ].map<DropdownMenuItem<String>>((String value) {
                          return DropdownMenuItem<String>(
                            value: value,
                            child: Text(value),
                          );
                        }).toList(),
                  ),
                ),
                SizedBox(width: 16),
                ElevatedButton.icon(
                  icon: Icon(
                    _mostrarFiltrosAvanzados
                        ? Icons.arrow_upward
                        : Icons.arrow_downward,
                  ),
                  label: Text(
                    _mostrarFiltrosAvanzados ? 'Menos filtros' : 'Más filtros',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      _mostrarFiltrosAvanzados = !_mostrarFiltrosAvanzados;
                    });
                  },
                ),
              ],
            ),
            if (_periodoSeleccionado == 'Personalizado') ...[
              SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _seleccionarFechaPersonalizada(esInicio: true),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Fecha inicio',
                          labelStyle: TextStyle(color: textLight),
                          border: OutlineInputBorder(),
                          suffixIcon: Icon(
                            Icons.calendar_today,
                            color: primary,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        child: Text(
                          '${_fechaInicio.day}/${_fechaInicio.month}/${_fechaInicio.year}',
                          style: TextStyle(color: textDark),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 16),
                  Expanded(
                    child: InkWell(
                      onTap: () => _seleccionarFechaPersonalizada(esInicio: false),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Fecha fin',
                          labelStyle: TextStyle(color: textLight),
                          border: OutlineInputBorder(),
                          suffixIcon: Icon(
                            Icons.calendar_today,
                            color: primary,
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        child: Text(
                          '${_fechaFin.day}/${_fechaFin.month}/${_fechaFin.year}',
                          style: TextStyle(color: textDark),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Autocomplete<Producto>(
                    displayStringForOption: (Producto p) => p.nombre,
                    optionsBuilder: (TextEditingValue textEditingValue) {
                      if (textEditingValue.text.isEmpty) {
                        return _productos;
                      }
                      return _productos.where((Producto p) {
                        return p.nombre
                            .toLowerCase()
                            .contains(textEditingValue.text.toLowerCase());
                      });
                    },
                    onSelected: (Producto seleccionado) {
                      setState(() {
                        _selectedProducto = seleccionado.id;
                      });
                    },
                    fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                      return TextField(
                        controller: controller,
                        focusNode: focusNode,
                        style: TextStyle(color: textDark),
                        decoration: InputDecoration(
                          labelText: 'Producto',
                          labelStyle: TextStyle(color: textLight),
                          hintText: 'Buscar producto...',
                          hintStyle: TextStyle(color: textLight),
                          border: OutlineInputBorder(),
                          focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: primary),
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          prefixIcon: Icon(Icons.search, color: textLight),
                          suffixIcon: controller.text.isNotEmpty
                              ? IconButton(
                                  icon: Icon(Icons.clear, color: textLight),
                                  onPressed: () {
                                    controller.clear();
                                    setState(() {
                                      _selectedProducto = null;
                                    });
                                  },
                                )
                              : null,
                        ),
                      );
                    },
                    optionsViewBuilder: (context, onSelected, options) {
                      return Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          elevation: 4,
                          color: cardBg,
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: 250),
                            child: ListView.builder(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              itemCount: options.length,
                              itemBuilder: (context, index) {
                                final producto = options.elementAt(index);
                                return ListTile(
                                  title: Text(
                                    producto.nombre,
                                    style: TextStyle(color: textDark),
                                  ),
                                  hoverColor: primary.withOpacity(0.1),
                                  onTap: () => onSelected(producto),
                                );
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(width: 16),
                Expanded(
                  child: Autocomplete<Cliente>(
                    displayStringForOption: (Cliente c) => c.nombreCompleto,
                    optionsBuilder: (TextEditingValue textEditingValue) {
                      if (textEditingValue.text.isEmpty) {
                        return _clientes;
                      }
                      return _clientes.where((Cliente c) {
                        return c.nombreCompleto
                            .toLowerCase()
                            .contains(textEditingValue.text.toLowerCase());
                      });
                    },
                    onSelected: (Cliente seleccionado) {
                      setState(() {
                        _selectedCliente = seleccionado.id;
                      });
                    },
                    fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                      return TextField(
                        controller: controller,
                        focusNode: focusNode,
                        style: TextStyle(color: textDark),
                        decoration: InputDecoration(
                          labelText: 'Cliente',
                          labelStyle: TextStyle(color: textLight),
                          hintText: 'Buscar cliente...',
                          hintStyle: TextStyle(color: textLight),
                          border: OutlineInputBorder(),
                          focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: primary),
                          ),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          prefixIcon: Icon(Icons.search, color: textLight),
                          suffixIcon: controller.text.isNotEmpty
                              ? IconButton(
                                  icon: Icon(Icons.clear, color: textLight),
                                  onPressed: () {
                                    controller.clear();
                                    setState(() {
                                      _selectedCliente = null;
                                    });
                                  },
                                )
                              : null,
                        ),
                      );
                    },
                    optionsViewBuilder: (context, onSelected, options) {
                      return Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          elevation: 4,
                          color: cardBg,
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: 250),
                            child: ListView.builder(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              itemCount: options.length,
                              itemBuilder: (context, index) {
                                final cliente = options.elementAt(index);
                                return ListTile(
                                  title: Text(
                                    cliente.nombreCompleto,
                                    style: TextStyle(color: textDark),
                                  ),
                                  subtitle: Text(
                                    cliente.numeroIdentificacion,
                                    style: TextStyle(color: textLight, fontSize: 12),
                                  ),
                                  hoverColor: primary.withOpacity(0.1),
                                  onTap: () => onSelected(cliente),
                                );
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            if (_mostrarFiltrosAvanzados) ...[
              SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      decoration: InputDecoration(
                        labelText: 'Forma de pago',
                        labelStyle: TextStyle(color: textLight),
                        border: OutlineInputBorder(),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: primary),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      style: TextStyle(color: textDark),
                      dropdownColor: cardBg,
                      initialValue: _selectedFormaPago,
                      hint: Text('Todas', style: TextStyle(color: textLight)),
                      onChanged: (String? value) {
                        setState(() {
                          _selectedFormaPago = value;
                        });
                      },
                      items: <String>['Efectivo', 'Transferencia', 'Crédito']
                          .map<DropdownMenuItem<String>>((String value) {
                            return DropdownMenuItem<String>(
                              value: value,
                              child: Text(value),
                            );
                          })
                          .toList(),
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  icon: Icon(Icons.refresh),
                  label: Text('Limpiar filtros'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey.shade700,
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      _periodoSeleccionado = 'Últimos 7 días';
                      _fechaInicio = DateTime.now().subtract(Duration(days: 7));
                      _fechaFin = DateTime.now();
                      _selectedProducto = null;
                      _selectedCliente = null;
                      _selectedFormaPago = null;
                      _mostrarFiltrosAvanzados = false;
                    });
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDashboard() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBar(),
          SizedBox(height: 20),

          // Tarjetas de resumen
          _isLoading
              ? Center(child: CircularProgressIndicator(color: primary))
              : _errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error_outline, color: Colors.red, size: 48),
                      SizedBox(height: 16),
                      Text(
                        _errorMessage!,
                        style: TextStyle(color: textDark),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _cargarDatos,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                        ),
                        child: Text('Reintentar'),
                      ),
                    ],
                  ),
                )
              : _ventasPorDia.isEmpty
              ? Center(
                  child: Text(
                    'No hay datos disponibles para el período seleccionado',
                    style: TextStyle(color: textDark),
                  ),
                )
              : _buildDashboardContent(),
          SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildDashboardContent() {
    final totalVentas = _ventasPorDia.fold<int>(0, (sum, item) {
      final ventas = item['total'] ?? item['ventas'] ?? 0;
      if (ventas is int) return sum + ventas;
      if (ventas is double) return sum + ventas.round();
      try {
        return sum + int.parse(ventas.toString());
      } catch (e) {
          
        return sum;
      }
    });

    // Calcular el promedio diario
    final promedioDiario = _ventasPorDia.isNotEmpty
        ? totalVentas / _ventasPorDia.length
        : 0;

    // Identificar el mejor día
    final mejorDia = _ventasPorDia.isNotEmpty
        ? _ventasPorDia.reduce((a, b) {
            final ventasA = a['ventas'] ?? a['total'] ?? 0;
            final ventasB = b['ventas'] ?? b['total'] ?? 0;
            return ventasA > ventasB ? a : b;
          })
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Tarjetas de resumen
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            _buildSummaryCard(
              title: 'Ventas del período',
              value: _formatearNumero(totalVentas),
              icon: Icons.attach_money,
            ),
            _buildSummaryCard(
              title: 'Promedio diario',
              value: _formatearNumero(promedioDiario.round()),
              icon: Icons.show_chart,
            ),
            mejorDia != null
                ? _buildSummaryCard(
                    title: 'Mejor día',
                    value: _formatFecha(mejorDia['fecha']),
                    subtitle: _formatearNumero(
                      mejorDia['ventas'] ?? mejorDia['total'] ?? 0,
                    ),
                    icon: Icons.calendar_today,
                  )
                : _buildSummaryCard(
                    title: 'Mejor día',
                    value: 'No disponible',
                    icon: Icons.calendar_today,
                  ),
            _buildSummaryCard(
              title: 'Total pedidos',
              value:
                  'Cargando...', // Este valor se debería obtener de un endpoint
              icon: Icons.receipt_long,
            ),
          ],
        ),
        SizedBox(height: 20),

        // Gráfico de ventas diarias
        Card(
          color: cardBg,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ventas Diarias',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textDark,
                  ),
                ),
                SizedBox(height: 16),
                SizedBox(
                  height: 250,
                  child: _ventasPorDia.isEmpty
                      ? Center(
                          child: Text(
                            'No hay datos de ventas disponibles',
                            style: TextStyle(color: textLight),
                          ),
                        )
                      : _buildBarChartVentas(),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 20),

        // Productos más vendidos
        Card(
          color: cardBg,
          elevation: 4,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Productos Más Vendidos',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textDark,
                  ),
                ),
                SizedBox(height: 16),
                _ventasTopProductos.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20.0),
                          child: Text(
                            'No hay datos de productos disponibles',
                            style: TextStyle(color: textLight),
                          ),
                        ),
                      )
                    : _buildTablaProductosMasVendidos(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required String value,
    String? subtitle,
    required IconData icon,
  }) {
    return SizedBox(
      width: MediaQuery.of(context).size.width > 600
          ? (MediaQuery.of(context).size.width / 2) - 24
          : MediaQuery.of(context).size.width - 32,
      child: Card(
        color: cardBg,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: primary, size: 28),
              ),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 14, color: textLight),
                    ),
                    SizedBox(height: 4),
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textDark,
                      ),
                    ),
                    if (subtitle != null) ...[
                      SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 14, color: primary),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBarChartVentas() {
    if (_ventasPorDia.isEmpty) {
      return Center(
        child: Text(
          'No hay datos para mostrar',
          style: TextStyle(color: textLight),
        ),
      );
    }

    // Encontrar el valor máximo para escalar el gráfico correctamente
    double maxVenta = 0;
    for (final dia in _ventasPorDia) {
      // Usamos el método _getVentasValue para mantener consistencia
      final venta = _getVentasValue(dia);
      if (venta > maxVenta) {
        maxVenta = venta;
      }
    }

    // Calcular un maxY redondeado para que el gráfico se vea bien
    // Redondear a la siguiente unidad de millón
    double maxY = (maxVenta / 1000000).ceil() * 1000000;
    if (maxY < 1000000) maxY = 1000000; // Mínimo 1M para que se vea bien

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxY,
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            tooltipBgColor: cardBg,
            tooltipBorder: BorderSide(color: primary.withOpacity(0.2)),
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              if (group.x < 0 || group.x >= _ventasPorDia.length) {
                return null;
              }

              String formattedValue = _formatearNumero(rod.toY.round());
              return BarTooltipItem(
                formattedValue,
                TextStyle(color: primary, fontWeight: FontWeight.bold),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          show: true,
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                if (value < 0 || value >= _ventasPorDia.length) {
                  return SizedBox();
                }

                final dia = _ventasPorDia[value.toInt()]['fecha'];
                // Usar el método _formatFecha para manejar todos los casos posibles
                final String texto = _formatFecha(dia);

                return Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(
                    texto,
                    style: TextStyle(color: textLight, fontSize: 12),
                  ),
                );
              },
              reservedSize: 30,
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                // Escalar valores según maxY
                if (value == 0) {
                  return Text(
                    '0',
                    style: TextStyle(color: textLight, fontSize: 10),
                  );
                }

                // Dividir el eje en 4 partes
                final interval = maxY / 4;
                if (value == interval) {
                  return Text(
                    '${(value / 1000).toInt()}K',
                    style: TextStyle(color: textLight, fontSize: 10),
                  );
                } else if (value == interval * 2) {
                  return Text(
                    '${(value / 1000).toInt()}K',
                    style: TextStyle(color: textLight, fontSize: 10),
                  );
                } else if (value == interval * 3) {
                  return Text(
                    '${(value / 1000).toInt()}K',
                    style: TextStyle(color: textLight, fontSize: 10),
                  );
                } else if (value == maxY) {
                  return Text(
                    '${(value / 1000000).toInt()}M',
                    style: TextStyle(color: textLight, fontSize: 10),
                  );
                }
                return SizedBox();
              },
              reservedSize: 35,
            ),
          ),
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          horizontalInterval: maxY / 4, // 4 líneas horizontales
          getDrawingHorizontalLine: (value) {
            return FlLine(
              color: Colors.grey.withOpacity(0.2),
              strokeWidth: 1,
              dashArray: [5, 5],
            );
          },
        ),
        barGroups: List.generate(
          _ventasPorDia.length,
          (index) => BarChartGroupData(
            x: index,
            barRods: [
              BarChartRodData(
                toY: _getVentasValue(_ventasPorDia[index]),
                color: primary,
                width: 20,
                borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
                backDrawRodData: BackgroundBarChartRodData(
                  show: true,
                  toY: maxY,
                  color: Colors.grey.withOpacity(0.1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTablaProductosMasVendidos() {
    if (_ventasTopProductos.isEmpty) {
      return Center(
        child: Text(
          'No hay datos de productos disponibles',
          style: TextStyle(color: textLight),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Detectar si es móvil usando el breakpoint de 768px
        bool isMobile = constraints.maxWidth < 768;

        if (isMobile) {
          return _buildMobileProductList();
        } else {
          return _buildDesktopProductTable();
        }
      },
    );
  }

  Widget _buildMobileProductList() {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade800),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          // Header para móvil
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.onSurface.withOpacity(0.3),
              borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Row(
              children: [
                Icon(Icons.restaurant_menu, color: textDark, size: 20),
                SizedBox(width: 8),
                Text(
                  'Productos Más Vendidos',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
          // Lista de productos para móvil
          Expanded(
            child: ListView.builder(
              itemCount: _ventasTopProductos.length,
              itemBuilder: (context, index) {
                final producto = _ventasTopProductos[index];
                return Container(
                  margin: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: cardBg.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.grey.shade800.withOpacity(0.3),
                      width: 0.5,
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Nombre del producto
                        Row(
                          children: [
                            Container(
                              padding: EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: primary.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Icon(
                                Icons.restaurant_menu,
                                color: primary,
                                size: 16,
                              ),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                producto['nombre'] ?? 'Sin nombre',
                                style: TextStyle(
                                  color: textDark,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        // Información de cantidad y total
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.shopping_basket,
                                  color: Colors.blueAccent,
                                  size: 16,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  'Cantidad: ',
                                  style: TextStyle(
                                    color: textDark.withOpacity(0.7),
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  (producto['cantidad'] ?? 0).toString(),
                                  style: TextStyle(
                                    color: Colors.blueAccent,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                Icon(
                                  Icons.attach_money,
                                  color: Colors.green,
                                  size: 16,
                                ),
                                Text(
                                  _formatearNumero(producto['total'] ?? 0),
                                  style: TextStyle(
                                    color: Colors.green,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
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

  Widget _buildDesktopProductTable() {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade800),
        borderRadius: BorderRadius.circular(4),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(
            Theme.of(context).colorScheme.onSurface.withOpacity(0.3),
          ),
          dataRowColor: WidgetStateProperty.all(cardBg.withOpacity(0.7)),
          columns: [
            DataColumn(
              label: Text(
                'Producto',
                style: TextStyle(color: textDark, fontWeight: FontWeight.bold),
              ),
            ),
            DataColumn(
              label: Text(
                'Cantidad',
                style: TextStyle(color: textDark, fontWeight: FontWeight.bold),
              ),
              numeric: true,
            ),
            DataColumn(
              label: Text(
                'Total',
                style: TextStyle(color: textDark, fontWeight: FontWeight.bold),
              ),
              numeric: true,
            ),
          ],
          rows: _ventasTopProductos.map((producto) {
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    producto['nombre'] ?? 'Sin nombre',
                    style: TextStyle(color: textDark),
                  ),
                ),
                DataCell(
                  Text(
                    (producto['cantidad'] ?? 0).toString(),
                    style: TextStyle(color: textDark),
                  ),
                ),
                DataCell(
                  Text(
                    _formatearNumero(producto['total'] ?? 0),
                    style: TextStyle(color: textDark),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildReporteVentas() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBar(),
          SizedBox(height: 20),

          // Muestra el indicador de carga si está cargando
          if (_isLoading)
            Center(child: CircularProgressIndicator(color: primary))
          // Muestra un mensaje de error si hay algún problema
          else if (_errorMessage != null)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, color: Colors.red, size: 48),
                  SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: textDark),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _cargarDatos,
                    style: ElevatedButton.styleFrom(backgroundColor: primary),
                    child: Text('Reintentar'),
                  ),
                ],
              ),
            )
          // Si todo está bien, muestra el reporte
          else
            Card(
              color: cardBg,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reporte de Ventas',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textDark,
                      ),
                    ),
                    SizedBox(height: 16),
                    _ventasPorDia.isEmpty
                        ? Center(
                            child: Text(
                              'No hay datos de ventas disponibles para el período seleccionado',
                              style: TextStyle(color: textLight),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Datos actualizados desde el API:',
                                style: TextStyle(color: primary),
                              ),
                              SizedBox(height: 20),
                              SizedBox(
                                height: 300,
                                child: _buildBarChartVentas(),
                              ),
                            ],
                          ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReporteProductos() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBar(),
          SizedBox(height: 20),

          if (_isLoading)
            Center(child: CircularProgressIndicator(color: primary))
          else if (_errorMessage != null)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, color: Colors.red, size: 48),
                  SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: textDark),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _cargarDatos,
                    style: ElevatedButton.styleFrom(backgroundColor: primary),
                    child: Text('Reintentar'),
                  ),
                ],
              ),
            )
          else
            Card(
              color: cardBg,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reporte de Productos',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textDark,
                      ),
                    ),
                    SizedBox(height: 16),
                    _ventasTopProductos.isEmpty
                        ? Text(
                            'No hay datos de productos disponibles para el período seleccionado',
                            style: TextStyle(color: textLight),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Top productos por ventas:',
                                style: TextStyle(color: primary),
                              ),
                              SizedBox(height: 20),
                              _buildTablaProductosMasVendidos(),
                            ],
                          ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReportePedidos() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBar(),
          SizedBox(height: 20),

          if (_isLoading)
            Center(child: CircularProgressIndicator(color: primary))
          else if (_errorMessage != null)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, color: Colors.red, size: 48),
                  SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: textDark),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _cargarDatos,
                    style: ElevatedButton.styleFrom(backgroundColor: primary),
                    child: Text('Reintentar'),
                  ),
                ],
              ),
            )
          else
            Card(
              color: cardBg,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reporte de Pedidos',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textDark,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _buildReporteClientes() {
    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterBar(),
          SizedBox(height: 20),

          if (_isLoading)
            Center(child: CircularProgressIndicator(color: primary))
          else if (_errorMessage != null)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, color: Colors.red, size: 48),
                  SizedBox(height: 16),
                  Text(
                    _errorMessage!,
                    style: TextStyle(color: textDark),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _cargarDatos,
                    style: ElevatedButton.styleFrom(backgroundColor: primary),
                    child: Text('Reintentar'),
                  ),
                ],
              ),
            )
          else
            Card(
              color: cardBg,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reporte de Clientes',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textDark,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // La utilidad real se calcula en la pantalla de Rentabilidad
  Widget _buildReporteUtilidad() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'El análisis de utilidad está en Rentabilidad',
            style: TextStyle(color: textDark),
          ),
          SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => context.push('/rentabilidad'),
            style: ElevatedButton.styleFrom(backgroundColor: primary),
            child: Text('Abrir Rentabilidad'),
          ),
        ],
      ),
    );
  }
}
