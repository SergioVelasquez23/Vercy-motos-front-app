import 'package:flutter/material.dart';
import '../models/resumen_cierre_completo.dart';
import '../services/resumen_cierre_completo_service.dart';
import '../services/pdf_export_service.dart';
import '../utils/format_utils.dart';
import '../utils/payment_calculator.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';
import '../utils/api_error.dart';
import '../utils/dialogs_helper.dart';
import '../utils/snackbar_helper.dart';

class ResumenCierreDetalladoScreen extends StatefulWidget {
  final String cuadreId;
  final String nombreCuadre;
  final dynamic datosPrecargados; // ✅ NUEVO: Datos precargados

  const ResumenCierreDetalladoScreen({
    super.key,
    required this.cuadreId,
    required this.nombreCuadre,
    this.datosPrecargados, // Opcional
  });

  @override
  State<ResumenCierreDetalladoScreen> createState() =>
      _ResumenCierreDetalladoScreenState();
}

class _ResumenCierreDetalladoScreenState
    extends State<ResumenCierreDetalladoScreen> {
  // Theme getters
  Color get primary => AppTheme.primary;
  Color get bgDark => Theme.of(context).scaffoldBackgroundColor;
  Color get cardBg => Theme.of(context).colorScheme.surface;
  Color get textDark => Theme.of(context).colorScheme.onSurface;
  Color get textLight => Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
  Color get accent => AppTheme.accent;

  final ResumenCierreCompletoService _service = ResumenCierreCompletoService();
  final PdfExportService _pdfService = PdfExportService();
  final ScrollController _scrollController = ScrollController();

  ResumenCierreCompleto? _resumen;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    // ✅ OPTIMIZACIÓN: Usar datos precargados si están disponibles
    if (widget.datosPrecargados != null) {
      _resumen = widget.datosPrecargados;
      _isLoading = false;
    } else {
      _loadResumenDetallado();
    }
  }

  /// 💰 NUEVO: Detecta si el pedido tiene pago mixto
  bool _esPagoMixto(dynamic pedido) {
    final formaPago = _getFormaPago(pedido);
    
    // Verificar por forma de pago
    if (formaPago.toLowerCase().contains('mixto') ||
        formaPago.toLowerCase().contains('multiple')) {
      return true;
    }
    
    // Verificar pagosParciales de forma segura
    try {
      if (pedido is Map) {
        final pagosParciales = pedido['pagosParciales'];
        if (pagosParciales != null && pagosParciales is List && pagosParciales.length > 1) {
          return true;
        }
      } else {
        // Acceso seguro usando reflection
        try {
          final pagosParciales = (pedido as dynamic).pagosParciales;
          if (pagosParciales != null && pagosParciales is List && pagosParciales.length > 1) {
            return true;
          }
        } catch (_) {
          // Si no tiene la propiedad, continuar
        }
      }
    } catch (_) {
      // Ignorar errores de acceso
    }
    
    return false;
  }

  /// 💰 NUEVO: Obtiene la forma de pago del pedido
  String _getFormaPago(dynamic pedido) {
    if (pedido.formaPago != null) return pedido.formaPago;
    if (pedido is Map && pedido['formaPago'] != null)
      return pedido['formaPago'];
    return 'efectivo';
  }

  /// 💰 NUEVO: Obtiene el desglose de pagos mixtos
  Map<String, double> _obtenerDesglosePagos(dynamic pedido) {
    Map<String, double> desglose = {};

    // Intentar obtener pagos parciales del pedido de forma segura
    List<dynamic>? pagosParciales;
    
    try {
      if (pedido is Map && pedido['pagosParciales'] != null) {
        pagosParciales = pedido['pagosParciales'];
      } else {
        // Acceso seguro usando dynamic
        try {
          final pagos = (pedido as dynamic).pagosParciales;
          if (pagos != null && pagos is List) {
            pagosParciales = pagos;
          }
        } catch (_) {
          // Si no tiene la propiedad, pagosParciales quedará como null
        }
      }
    } catch (_) {
      // Ignorar errores de acceso
    }

    if (pagosParciales != null && pagosParciales.isNotEmpty) {
      // Agrupar pagos por forma de pago
      for (final pago in pagosParciales) {
        String formaPago =
            pago.formaPago ??
            (pago is Map ? pago['formaPago'] ?? 'efectivo' : 'efectivo');
        double monto =
            pago.monto ?? (pago is Map ? (pago['monto'] ?? 0.0) : 0.0);
        desglose[formaPago] = (desglose[formaPago] ?? 0) + monto;
      }
    } else {
      // Si no hay pagos parciales pero es marcado como mixto,
      // intentar parsear la información del campo formaPago
      final formaPago = _getFormaPago(pedido);
      if (formaPago.toLowerCase().contains('mixto') ||
          formaPago.toLowerCase().contains('multiple')) {
        // Intentar extraer información del texto si es posible
        final total = _getTotalPedido(pedido);
        if (formaPago.contains('(') && formaPago.contains(')')) {
          // Formato: "Mixto (efectivo: $X, transferencia: $Y)"
          try {
            final contenido = formaPago.split('(')[1].split(')')[0];
            final partes = contenido.split(',');
            for (final parte in partes) {
              final metodo = parte.split(':')[0].trim();
              final montoStr = parte
                  .split(':')[1]
                  .trim()
                  .replaceAll(r'\$', '')
                  .replaceAll(',', '');
              final monto = double.tryParse(montoStr) ?? 0.0;
              if (monto > 0) {
                desglose[metodo] = monto;
              }
            }
          } catch (e) {
            // Si no se puede parsear, asumir distribución 50/50
            desglose['efectivo'] = total * 0.5;
            desglose['transferencia'] = total * 0.5;
          }
        } else {
          // Distribución por defecto 50/50 para pagos mixtos sin desglose
          desglose['efectivo'] = total * 0.5;
          desglose['transferencia'] = total * 0.5;
        }
      } else {
        // Pago único
        desglose[formaPago] = _getTotalPedido(pedido);
      }
    }

    return desglose;
  }

  /// 💰 NUEVO: Obtiene el total del pedido considerando descuentos y propinas
  double _getTotalPedido(dynamic pedido) {
    final total =
        pedido.total ?? (pedido is Map ? pedido['total'] ?? 0.0 : 0.0);
    final descuento =
        pedido.descuento ?? (pedido is Map ? pedido['descuento'] ?? 0.0 : 0.0);
    final propina =
        pedido.propina ?? (pedido is Map ? pedido['propina'] ?? 0.0 : 0.0);
    return PaymentCalculator.calcularTotalRealDetalle(
      total,
      descuento,
      propina,
    );
  }

  /// 💰 NUEVO: Recalcula totales por método de pago considerando pagos mixtos
  Map<String, double> _recalcularTotalesPorMetodoPago() {
    Map<String, double> totalesPorMetodo = {};

    if (_resumen?.resumenVentas.ventasPorFormaPago != null) {
      // Obtener todos los pedidos de resumenVentas
      List<dynamic> todosPedidos = _resumen!.resumenVentas.detallesPedidos;

      // Procesar cada pedido para extraer pagos
      for (final pedido in todosPedidos) {
        if (_esPagoMixto(pedido)) {
          // Para pagos mixtos, desagregar por método
          final desglose = _obtenerDesglosePagos(pedido);
          for (final entry in desglose.entries) {
            // Normalizar clave a mayúscula inicial
            final metodoNormalizado = _normalizarMetodoPago(entry.key);
            totalesPorMetodo[metodoNormalizado] =
                (totalesPorMetodo[metodoNormalizado] ?? 0) + entry.value;
          }
        } else {
          // Para pagos únicos, usar método directo
          final metodo = _getFormaPago(pedido);
          final metodoNormalizado = _normalizarMetodoPago(metodo);
          final total = _getTotalPedido(pedido);
          totalesPorMetodo[metodoNormalizado] = (totalesPorMetodo[metodoNormalizado] ?? 0) + total;
        }
      }
    }

    return totalesPorMetodo;
  }
  
  /// Normaliza el método de pago a mayúscula inicial
  String _normalizarMetodoPago(String metodo) {
    if (metodo.isEmpty) return metodo;
    return metodo[0].toUpperCase() + metodo.substring(1).toLowerCase();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadResumenDetallado() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final resumen = await _service.getResumenCierre(widget.cuadreId);
      setState(() {
        _resumen = resumen;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = errorMessage(e);
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    
    return Scaffold(
      backgroundColor: bgDark,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text(
          isMobile
              ? widget.nombreCuadre
              : 'Resumen Detallado - ${widget.nombreCuadre}',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: isMobile ? 16 : 20,
          ),
        ),
        iconTheme: IconThemeData(color: Theme.of(context).colorScheme.onSurface),
        actions: [
          if (_resumen != null)
            IconButton(
              icon: Icon(Icons.picture_as_pdf),
              onPressed: _isExporting ? null : _exportarPdf,
              tooltip: 'Exportar a PDF',
            ),
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: _loadResumenDetallado,
          ),
        ],
      ),
      body: _buildBody(),
      floatingActionButton: FloatingActionButton(
        onPressed: _scrollToBottom,
        backgroundColor: primary,
        child: Icon(Icons.keyboard_arrow_down, color: Colors.white),
        tooltip: 'Ir al balance final',
      ),
    );
  }

  void _scrollToBottom() {
    _scrollController.animateTo(
      _scrollController.position.maxScrollExtent,
      duration: Duration(milliseconds: 500),
      curve: Curves.easeInOut,
    );
  }

  Future<void> _exportarPdf() async {
    if (_resumen == null) return;

    setState(() {
      _isExporting = true;
    });

    try {
      await _pdfService.exportarResumenCaja(
        resumen: _resumen!,
        nombreCuadre: widget.nombreCuadre,
      );

      if (!mounted) return;

      showSuccessSnackBar(context, 'PDF generado exitosamente', duration: Duration(seconds: 2));
    } catch (e) {
      if (!mounted) return;

      showErrorDialog(context, 'Error al generar PDF: ${errorMessage(e)}');
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: primary),
            SizedBox(height: 16),
            Text(
              'Cargando resumen detallado...',
              style: TextStyle(color: textLight),
            ),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.of(context).size.width < 600 ? 20 : 40,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error, color: AppTheme.error, size: 64),
              SizedBox(height: 16),
              Text(
                _errorMessage!,
                style: TextStyle(color: AppTheme.error, fontSize: 16),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadResumenDetallado,
                child: Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (_resumen == null) {
      return Center(
        child: Text(
          'No hay datos disponibles',
          style: TextStyle(color: textLight, fontSize: 16),
        ),
      );
    }

    return SingleChildScrollView(
      controller: _scrollController,
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.of(context).size.width < 600 ? 12 : 24,
        vertical: MediaQuery.of(context).size.width < 600 ? 16 : 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Primera fila: 2 cards por fila
          _buildGridRow([_buildCuadreInfo(), _buildResumenFinal()]),
          SizedBox(height: 24),

          // Segunda fila: 2 cards por fila
          _buildGridRow([_buildMovimientosEfectivo(), _buildIngresosCaja()]),
          SizedBox(height: 24),

          // Tercera fila: 2 cards por fila
          _buildGridRow([_buildResumenVentas(), _buildResumenGastos()]),
          SizedBox(height: 24),

          // Resto de secciones que ocupan todo el ancho (detallados o más complejos)
          _buildDetallesPedidos(),
          SizedBox(height: 24),
          _buildResumenCompras(),
          SizedBox(height: 24),
          _buildResumenFinalConsolidado(),
          SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title, IconData icon) {
    return Container(
      margin: EdgeInsets.only(bottom: 8), // Reduced margin
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(6), // Reduced padding
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6), // Reduced radius
            ),
            child: Icon(icon, color: primary, size: 16), // Smaller icon
          ),
          SizedBox(width: 8), // Reduced spacing
          Text(
            title,
            style: TextStyle(
              color: textDark,
              fontSize: 15, // Smaller font size
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard({required Widget child}) {
    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      padding: EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.13),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildGridRow(List<Widget> children) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;

        if (isMobile) {
          // En móvil, apilar verticalmente
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children
                .map(
                  (child) => Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: child,
                  ),
                )
                .toList(),
          );
        }

        // En tablet/desktop, mostrar en fila
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children
              .map(
                (child) => Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10.0),
                    child: child,
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildInfoRow(String label, String value, {Color? valueColor}) {
    // Un Row con dos Text sueltos se desborda cuando ambos juntos no caben
    // (p.ej. "Efectivo Esperado" + un monto grande, en la mitad angosta de
    // una cuadrícula de 2 columnas en mobile) — la etiqueta ahora es
    // Expanded y puede pasar a una segunda línea; el valor (un monto) nunca
    // se trunca.
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6), // Increased vertical padding
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: textLight, fontSize: 14)),
          ),
          SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              color: valueColor ?? textDark,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCuadreInfo() {
    final info = _resumen!.cuadreInfo;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Información del Cuadre', Icons.info),
        _buildCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              isMobile
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInfoRow('Nombre', info.nombre),
                        SizedBox(height: 10),
                        _buildInfoRow('Responsable', info.responsable),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Estado',
                          info.estado,
                          valueColor: info.estado == 'pendiente'
                              ? AppTheme.warning
                              : AppTheme.success,
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Fecha Apertura',
                          _formatDate(info.fechaApertura),
                        ),
                        SizedBox(height: 10),
                        if (info.fechaCierre != null)
                          _buildInfoRow(
                            'Fecha Cierre',
                            _formatDate(info.fechaCierre!),
                          )
                        else
                          _buildInfoRow('Fecha Cierre', '-'),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Fondo Inicial',
                          formatCurrency(info.fondoInicial),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Primera columna
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildInfoRow('Nombre', info.nombre),
                              SizedBox(height: 10),
                              _buildInfoRow('Responsable', info.responsable),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Estado',
                                info.estado,
                                valueColor: info.estado == 'pendiente'
                                    ? AppTheme.warning
                                    : AppTheme.success,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 28),
                        // Segunda columna
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildInfoRow(
                                'Fecha Apertura',
                                _formatDate(info.fechaApertura),
                              ),
                              SizedBox(height: 10),
                              if (info.fechaCierre != null)
                                _buildInfoRow(
                                  'Fecha Cierre',
                                  _formatDate(info.fechaCierre!),
                                )
                              else
                                _buildInfoRow('Fecha Cierre', '-'),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Fondo Inicial',
                                formatCurrency(info.fondoInicial),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
              if (info.fondoInicialDesglosado.isNotEmpty) ...[
                Divider(height: 16, color: textLight.withValues(alpha: 0.2)),
                Text(
                  'Desglose Fondo Inicial:',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: 4),
                Wrap(
                  spacing: 16,
                  runSpacing: 2,
                  children: info.fondoInicialDesglosado.entries
                      .map(
                        (entry) => SizedBox(
                          width: 120, // Fixed width for each entry
                          child: _buildInfoRow(
                            '${entry.key}',
                            formatCurrency(entry.value),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
              // DEBUG: Ver los valores antes de mostrar
              Builder(
                builder: (context) {
                  appLog('🔍 _buildCuadreInfo - Valores para mostrar:');
                  appLog('   efectivoEsperado: ${info.efectivoEsperado}');
                  appLog('   efectivoDeclarado: ${info.efectivoDeclarado}');
                  appLog('   descuadre: ${info.descuadre}');
                  appLog(
                    '   Condición cumplida: ${info.efectivoDeclarado > 0 || info.descuadre.abs() > 0.01}',
                  );
                  return SizedBox.shrink();
                },
              ),
              // Mostrar efectivo declarado y descuadre si existen
              if (info.efectivoDeclarado > 0 ||
                  info.descuadre.abs() > 0.01) ...[
                Divider(height: 16, color: textLight.withValues(alpha: 0.2)),
                if (info.efectivoEsperado > 0)
                  _buildInfoRow(
                    'Efectivo Esperado',
                    formatCurrency(info.efectivoEsperado),
                    valueColor: Colors.blue,
                  ),
                if (info.efectivoDeclarado > 0) ...[
                  SizedBox(height: 10),
                  _buildInfoRow(
                    'Efectivo Declarado',
                    formatCurrency(info.efectivoDeclarado),
                    valueColor: Colors.green,
                  ),
                ],
                if (info.descuadre.abs() > 0.01) ...[
                  SizedBox(height: 12),
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: info.descuadre > 0
                          ? Colors.red.withValues(alpha: 0.1)
                          : Colors.orange.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: info.descuadre > 0
                            ? Colors.red.withValues(alpha: 0.3)
                            : Colors.orange.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              info.descuadre > 0
                                  ? Icons.warning_amber_rounded
                                  : Icons.info_outline,
                              color: info.descuadre > 0
                                  ? Colors.red
                                  : Colors.orange,
                              size: 18,
                            ),
                            SizedBox(width: 8),
                            Text(
                              info.descuadre > 0 ? 'Faltante' : 'Sobrante',
                              style: TextStyle(
                                color: textDark,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          formatCurrency(info.descuadre.abs()),
                          style: TextStyle(
                            color: info.descuadre > 0
                                ? Colors.red
                                : Colors.orange,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResumenFinal() {
    final resumen = _resumen!.resumenFinal;
    final movimientos =
        _resumen!.movimientosEfectivo; // ✅ Usar movimientos para fondo inicial
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Resumen Final', Icons.assessment),
        _buildCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Información principal
              isMobile
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInfoRow(
                          'Fondo Inicial',
                          formatCurrency(movimientos.fondoInicial),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Efectivo Esperado',
                          formatCurrency(resumen.efectivoEsperado),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Total Ventas',
                          formatCurrency(resumen.totalVentas),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Ventas Efectivo',
                          formatCurrency(resumen.ventasEfectivo),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Total Gastos',
                          formatCurrency(resumen.totalGastos),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Gastos Efectivo',
                          formatCurrency(resumen.gastosEfectivo),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Total Compras',
                          formatCurrency(resumen.totalCompras),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Compras Efectivo',
                          formatCurrency(resumen.comprasEfectivo),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Primera columna
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildInfoRow(
                                'Fondo Inicial',
                                formatCurrency(
                                  movimientos.fondoInicial,
                                ), // ✅ CORREGIDO: Usar movimientos
                              ),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Efectivo Esperado',
                                formatCurrency(resumen.efectivoEsperado),
                              ),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Total Ventas',
                                formatCurrency(resumen.totalVentas),
                              ),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Ventas Efectivo',
                                formatCurrency(resumen.ventasEfectivo),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 28),
                        // Segunda columna
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildInfoRow(
                                'Total Gastos',
                                formatCurrency(resumen.totalGastos),
                              ),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Gastos Efectivo',
                                formatCurrency(resumen.gastosEfectivo),
                              ),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Total Compras',
                                formatCurrency(resumen.totalCompras),
                              ),
                              SizedBox(height: 10),
                              _buildInfoRow(
                                'Compras Efectivo',
                                formatCurrency(resumen.comprasEfectivo),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

              Divider(height: 16, color: textLight.withValues(alpha: 0.3)),

              // Totales finales
              isMobile
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInfoRow(
                          'Gastos Directos',
                          formatCurrency(resumen.gastosDirectos),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Fact. desde Caja',
                          formatCurrency(resumen.facturasPagadasDesdeCaja),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: _buildInfoRow(
                            'Gastos Directos',
                            formatCurrency(resumen.gastosDirectos),
                          ),
                        ),
                        SizedBox(width: 28),
                        Expanded(
                          child: _buildInfoRow(
                            'Fact. desde Caja',
                            formatCurrency(resumen.facturasPagadasDesdeCaja),
                          ),
                        ),
                      ],
                    ),

              Divider(height: 16, color: textLight.withValues(alpha: 0.3)),

              // Utilidad bruta con estilo destacado
              _buildInfoRow(
                'Utilidad Bruta',
                formatCurrency(resumen.utilidadBruta),
                valueColor: resumen.utilidadBruta >= 0
                    ? AppTheme.success
                    : AppTheme.error,
              ),

              // 💰 NUEVO: Totales corregidos por método de pago
              Divider(height: 20, color: textLight.withValues(alpha: 0.3)),

              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.account_balance_wallet,
                    color: primary,
                    size: 16,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Totales por Método de Pago (con pagos mixtos desagregados):',
                      style: TextStyle(
                        color: primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),

              SizedBox(height: 12),

              ..._recalcularTotalesPorMetodoPago().entries
                  .map(
                    (entry) => Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                entry.key.toLowerCase() == 'efectivo'
                                    ? Icons.money
                                    : entry.key.toLowerCase().contains(
                                        'transfer',
                                      )
                                    ? Icons.account_balance
                                    : Icons.credit_card,
                                color: textLight,
                                size: 14,
                              ),
                              SizedBox(width: 6),
                              Text(
                                '${entry.key}:',
                                style: TextStyle(
                                  color: textLight,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            formatCurrency(entry.value),
                            style: TextStyle(
                              color: primary,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMovimientosEfectivo() {
    final movimientos = _resumen!.movimientosEfectivo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Movimientos de Efectivo', Icons.attach_money),
        _buildCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Primera fila con información principal
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInfoRow(
                          'Fondo Inicial',
                          formatCurrency(movimientos.fondoInicial),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Efectivo Esperado',
                          formatCurrency(movimientos.efectivoEsperado),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 28),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInfoRow(
                          'Total Ingresos',
                          formatCurrency(movimientos.totalIngresosCaja),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Transf. Esperada',
                          formatCurrency(movimientos.transferenciaEsperada),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              Divider(height: 16, color: textLight.withValues(alpha: 0.2)),

              // Secciones detalladas en una cuadrícula
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Primera columna: Ingresos y Ventas
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ingresos:',
                          style: TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                        _buildInfoRow(
                          'Efectivo',
                          formatCurrency(movimientos.ingresosEfectivo),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Transferencia',
                          formatCurrency(movimientos.ingresosTransferencia),
                        ),

                        SizedBox(height: 16),

                        Text(
                          'Ventas:',
                          style: TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                        SizedBox(height: 4),
                        _buildInfoRow(
                          'Efectivo',
                          formatCurrency(movimientos.ventasEfectivo),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Transferencia',
                          formatCurrency(movimientos.ventasTransferencia),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(width: 28),

                  // Segunda columna: Gastos y Compras
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gastos:',
                          style: TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                        _buildInfoRow(
                          'Efectivo',
                          formatCurrency(movimientos.gastosEfectivo),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Transferencia',
                          formatCurrency(movimientos.gastosTransferencia),
                        ),

                        SizedBox(height: 16),

                        Text(
                          'Compras:',
                          style: TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                        SizedBox(height: 4),
                        _buildInfoRow(
                          'Efectivo',
                          formatCurrency(movimientos.comprasEfectivo),
                        ),
                        SizedBox(height: 10),
                        _buildInfoRow(
                          'Transferencia',
                          formatCurrency(movimientos.comprasTransferencia),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResumenVentas() {
    final ventas = _resumen!.resumenVentas;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Resumen de Ventas', Icons.shopping_cart),
        _buildCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Información principal en dos columnas
              Row(
                children: [
                  Expanded(
                    child: _buildInfoRow(
                      'Total Pedidos',
                      ventas.totalPedidos.toString(),
                    ),
                  ),
                  SizedBox(width: 28),
                  Expanded(
                    child: _buildInfoRow(
                      'Total Ventas',
                      formatCurrency(ventas.totalVentas),
                    ),
                  ),
                ],
              ),

              if (ventas.ventasPorFormaPago.isNotEmpty) ...[
                Divider(height: 16, color: textLight.withValues(alpha: 0.2)),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '💳 Ventas por Forma de Pago:',
                            style: TextStyle(
                              color: textDark,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                          SizedBox(height: 4),
                          // Usar el mismo cálculo que los totales de arriba para consistencia
                          ...[
                            'Efectivo',
                            'Transferencia',
                            'Tarjeta',
                            'Sistecredito',
                            'Datafono'
                          ].map((metodo) {
                            final valor = _recalcularTotalesPorMetodoPago()[metodo] ?? 0.0;
                            return Padding(
                              padding: EdgeInsets.only(bottom: 10),
                              child: _buildInfoRow(
                                metodo,
                                formatCurrency(valor),
                              ),
                            );
                          }),
                          // Addi/Credilondon quedan con formaPago="otro" en el
                          // backend (no encajan en las 5 categorías de arriba),
                          // así que se leen del desglose fino por plataforma
                          // (ventasPorDetallePago) en vez de _recalcularTotalesPorMetodoPago.
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Addi',
                              formatCurrency(ventas.ventasPorDetallePago['addi'] ?? 0.0),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Credilondon',
                              formatCurrency(ventas.ventasPorDetallePago['credilondon'] ?? 0.0),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 28),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🔢 Cantidad por Forma de Pago:',
                            style: TextStyle(
                              color: textDark,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                          SizedBox(height: 4),
                          // Mostrar TODAS las cantidades por método de pago siempre
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Efectivo',
                              (ventas.cantidadPorFormaPago['Efectivo'] ?? 0).toString(),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Transferencia',
                              (ventas.cantidadPorFormaPago['Transferencia'] ?? 0).toString(),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Tarjeta',
                              (ventas.cantidadPorFormaPago['Tarjeta'] ?? 0).toString(),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Sistecredito',
                              (ventas.cantidadPorFormaPago['Sistecredito'] ?? 0).toString(),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Datafono',
                              (ventas.cantidadPorFormaPago['Datafono'] ?? 0).toString(),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Addi',
                              (ventas.cantidadPorDetallePago['addi'] ?? 0).toString(),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(bottom: 10),
                            child: _buildInfoRow(
                              'Credilondon',
                              (ventas.cantidadPorDetallePago['credilondon'] ?? 0).toString(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResumenCompras() {
    final compras = _resumen!.resumenCompras;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Resumen de Compras', Icons.shopping_bag),
        _buildCard(
          child: Column(
            children: [
              _buildInfoRow(
                'Total Compras Generales',
                formatCurrency(compras.totalComprasGenerales),
              ),
              SizedBox(height: 10),
              _buildInfoRow(
                'Total Facturas Generales',
                compras.totalFacturasGenerales.toString(),
              ),
              SizedBox(height: 16),
              Text(
                'Compras desde Caja:',
                style: TextStyle(color: textDark, fontWeight: FontWeight.w500),
              ),
              SizedBox(height: 4),
              _buildInfoRow(
                '  Total',
                formatCurrency(compras.totalComprasDesdeCaja),
              ),
              SizedBox(height: 10),
              _buildInfoRow(
                '  Facturas',
                compras.totalFacturasDesdeCaja.toString(),
              ),
              SizedBox(height: 16),
              Text(
                'Compras NO desde Caja:',
                style: TextStyle(color: textDark, fontWeight: FontWeight.w500),
              ),
              SizedBox(height: 4),
              _buildInfoRow(
                '  Total',
                formatCurrency(compras.totalComprasNoDesdeCaja),
              ),
              SizedBox(height: 10),
              _buildInfoRow(
                '  Facturas',
                compras.totalFacturasNoDesdeCaja.toString(),
              ),
              if (compras.comprasPorFormaPago.isNotEmpty) ...[
                SizedBox(height: 16),
                Text(
                  'Compras por Forma de Pago:',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 4),
                ...compras.comprasPorFormaPago.entries.map(
                  (entry) => Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: _buildInfoRow(
                      '  ${entry.key}',
                      formatCurrency(entry.value),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (compras.detallesComprasNoDesdeCaja.isNotEmpty) ...[
          SizedBox(height: 12),
          _buildComprasDetalles(
            'Compras NO pagadas desde Caja',
            compras.detallesComprasNoDesdeCaja,
          ),
        ],
        if (compras.detallesComprasDesdeCaja.isNotEmpty) ...[
          SizedBox(height: 12),
          _buildComprasDetalles(
            'Compras pagadas desde Caja',
            compras.detallesComprasDesdeCaja,
          ),
        ],
      ],
    );
  }

  Widget _buildComprasDetalles(String titulo, List<DetalleCompra> compras) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: TextStyle(
            color: textDark,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: 8),
        ...compras.map(
          (compra) => Container(
            margin: EdgeInsets.only(bottom: 8),
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: textLight.withValues(alpha: 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      compra.numero,
                      style: TextStyle(
                        color: textDark,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      formatCurrency(compra.total),
                      style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                Text(
                  'Proveedor: ${compra.proveedor}',
                  style: TextStyle(color: textLight, fontSize: 12),
                ),
                Text(
                  'Medio de Pago: ${compra.medioPago}',
                  style: TextStyle(color: textLight, fontSize: 12),
                ),
                Text(
                  'Fecha: ${_formatDate(compra.fecha)}',
                  style: TextStyle(color: textLight, fontSize: 12),
                ),
                if (compra.observaciones.isNotEmpty) ...[
                  SizedBox(height: 2),
                  Text(
                    'Observaciones: ${compra.observaciones}',
                    style: TextStyle(color: textLight, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResumenGastos() {
    final gastos = _resumen!.resumenGastos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Resumen de Gastos', Icons.money_off),
        _buildCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Primera fila
              Row(
                children: [
                  Expanded(
                    child: _buildInfoRow(
                      'Total Gastos',
                      formatCurrency(gastos.totalGastos),
                    ),
                  ),
                  SizedBox(width: 28),
                  Expanded(
                    child: _buildInfoRow(
                      'Total Registros',
                      gastos.totalRegistros.toString(),
                    ),
                  ),
                ],
              ),

              Divider(height: 16, color: textLight.withValues(alpha: 0.2)),

              // Segunda fila
              Row(
                children: [
                  Expanded(
                    child: _buildInfoRow(
                      'Gastos Desde Caja',
                      formatCurrency(gastos.totalGastosDesdeCaja),
                    ),
                  ),
                  SizedBox(width: 28),
                  Expanded(
                    child: _buildInfoRow(
                      'Fact. desde Caja',
                      formatCurrency(gastos.facturasPagadasDesdeCaja),
                    ),
                  ),
                ],
              ),

              // Con un gasto mixto, lo que realmente resta del efectivo es menor
              // que "Gastos Desde Caja": se muestra la parte en efectivo.
              if (gastos.hayGastoMixtoDesdeCaja) ...[
                SizedBox(height: 6),
                _buildInfoRow(
                  'De los cuales en efectivo',
                  formatCurrency(gastos.totalGastosEfectivoDesdeCaja),
                ),
              ],

              // Total incluyendo facturas
              Divider(height: 16, color: textLight.withValues(alpha: 0.2)),
              _buildInfoRow(
                'Total (con facturas)',
                formatCurrency(gastos.totalGastosIncluyendoFacturas),
                valueColor: AppTheme.error,
              ),
              if (gastos.gastosPorTipo.isNotEmpty) ...[
                SizedBox(height: 16),
                Text(
                  'Gastos por Tipo:',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 4),
                ...gastos.gastosPorTipo.entries.map(
                  (entry) => Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: _buildInfoRow(
                      '  ${entry.key}',
                      formatCurrency(entry.value),
                    ),
                  ),
                ),
              ],
              if (gastos.gastosPorFormaPago.isNotEmpty) ...[
                SizedBox(height: 16),
                Text(
                  'Gastos por Forma de Pago:',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 4),
                ...gastos.gastosPorFormaPago.entries.map(
                  (entry) => Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: _buildInfoRow(
                      '  ${entry.key}',
                      formatCurrency(entry.value),
                    ),
                  ),
                ),
              ],
              if (gastos.cantidadPorTipo.isNotEmpty) ...[
                SizedBox(height: 16),
                Text(
                  'Cantidad por Tipo:',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: 4),
                ...gastos.cantidadPorTipo.entries.map(
                  (entry) => Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: _buildInfoRow(
                      '  ${entry.key}',
                      entry.value.toString(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        // Mostrar detalles de gastos si hay
        if (gastos.detallesGastos.isNotEmpty) ...[
          SizedBox(height: 12),
          _buildGastosDetalles('Detalles de Gastos', gastos.detallesGastos),
        ],
      ],
    );
  }

  Widget _buildGastosDetalles(String titulo, List<DetalleGasto> gastos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: TextStyle(
            color: textDark,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: 8),
        ...gastos.map(
          (gasto) => Container(
            margin: EdgeInsets.only(bottom: 8),
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: textLight.withValues(alpha: 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        gasto.concepto,
                        style: TextStyle(
                          color: textDark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Text(
                      formatCurrency(gasto.monto),
                      style: TextStyle(
                        color: AppTheme.error,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                if (gasto.proveedor != null && gasto.proveedor!.isNotEmpty)
                  Text(
                    'Proveedor: ${gasto.proveedor}',
                    style: TextStyle(color: textLight, fontSize: 12),
                  ),
                if (gasto.formaPago.isNotEmpty)
                  Text(
                    'Forma de Pago: ${gasto.formaPago}',
                    style: TextStyle(color: textLight, fontSize: 12),
                  ),
                Text(
                  'Fecha: ${_formatDate(gasto.fecha)}',
                  style: TextStyle(color: textLight, fontSize: 12),
                ),
                Text(
                  'Pagado desde Caja: ${gasto.pagadoDesdeCaja ? "Sí" : "No"}',
                  style: TextStyle(
                    color: gasto.pagadoDesdeCaja ? AppTheme.error : textLight,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIngresosCaja() {
    final movimientos = _resumen!.movimientosEfectivo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Ingresos de Caja', Icons.account_balance_wallet),
        _buildCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Información principal
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _buildInfoRow(
                      'Total Ingresos',
                      formatCurrency(movimientos.totalIngresosCaja),
                      valueColor: AppTheme.success,
                    ),
                  ),
                ],
              ),

              Divider(height: 16, color: textLight.withValues(alpha: 0.2)),

              // Detalle de ingresos
              Row(
                children: [
                  Expanded(
                    child: _buildInfoRow(
                      'Efectivo',
                      formatCurrency(movimientos.ingresosEfectivo),
                    ),
                  ),
                  SizedBox(width: 28),
                  Expanded(
                    child: _buildInfoRow(
                      'Transferencia',
                      formatCurrency(movimientos.ingresosTransferencia),
                    ),
                  ),
                ],
              ),

              if (movimientos.ingresosPorFormaPago.isNotEmpty) ...[
                Divider(height: 16, color: textLight.withValues(alpha: 0.2)),
                Text(
                  'Ingresos por Forma de Pago:',
                  style: TextStyle(
                    color: textDark,
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                  ),
                ),
                SizedBox(height: 4),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: movimientos.ingresosPorFormaPago.entries
                      .map(
                        (entry) => SizedBox(
                          width: 120, // Fixed width for each entry
                          child: _buildInfoRow(
                            entry.key,
                            formatCurrency(entry.value),
                            valueColor: AppTheme.success,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetallesPedidos() {
    final ventas = _resumen!.resumenVentas;
    if (ventas.detallesPedidos.isEmpty) return Container();

    // Agrupar pedidos por forma de pago (no por mesero): primero todos los
    // de efectivo, luego todos los de transferencia, y el resto de métodos
    // (tarjeta, mixto, etc.) después, en el orden en que van apareciendo.
    Map<String, List<dynamic>> pedidosPorFormaPago = {};
    for (var pedido in ventas.detallesPedidos) {
      final formaPagoNormalizada = _normalizarMetodoPago(_getFormaPago(pedido));
      final grupo = formaPagoNormalizada.isEmpty ? 'Efectivo' : formaPagoNormalizada;
      pedidosPorFormaPago.putIfAbsent(grupo, () => []).add(pedido);
    }

    const ordenPrioridad = ['Efectivo', 'Transferencia'];
    final gruposOrdenados = [
      for (final clave in ordenPrioridad)
        if (pedidosPorFormaPago.containsKey(clave)) clave,
      ...pedidosPorFormaPago.keys.where((k) => !ordenPrioridad.contains(k)),
    ];

    IconData iconoParaFormaPago(String formaPago) {
      final f = formaPago.toLowerCase();
      if (f == 'efectivo') return Icons.money;
      if (f.contains('transfer')) return Icons.account_balance;
      return Icons.credit_card;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Detalles de Pedidos', Icons.receipt_long),
        Text(
          'Pedidos (${ventas.detallesPedidos.length})',
          style: TextStyle(
            color: textDark,
            fontSize: 16,
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: 8),

        // Mostrar pedidos agrupados por forma de pago
        ...gruposOrdenados.map((formaPago) {
          final pedidos = pedidosPorFormaPago[formaPago]!;
          final totalUsuario = pedidos.fold<double>(
            0.0,
            (sum, pedido) =>
                sum +
                PaymentCalculator.calcularTotalRealDetalle(
                  pedido.total,
                  pedido.descuento,
                  pedido.propina,
                ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header de la forma de pago
              Container(
                margin: EdgeInsets.only(top: 16, bottom: 8),
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: primary.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(iconoParaFormaPago(formaPago), color: primary, size: 20),
                        SizedBox(width: 8),
                        Text(
                          formaPago,
                          style: TextStyle(
                            color: primary,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${pedidos.length} pedido${pedidos.length != 1 ? 's' : ''}',
                          style: TextStyle(color: textLight, fontSize: 12),
                        ),
                        Text(
                          formatCurrency(totalUsuario),
                          style: TextStyle(
                            color: primary,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Listar pedidos del usuario
              ...pedidos
                  .map(
                    (pedido) => Container(
            margin: EdgeInsets.only(bottom: 8),
            padding: EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: textLight.withValues(alpha: 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header con mesa y total
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.table_restaurant,
                                    color: primary,
                          size: 16,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Mesa: ${pedido.mesa}',
                          style: TextStyle(
                            color: textDark,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (pedido.descuento > 0 || pedido.propina > 0) ...[
                          Text(
                            'Total items: ${formatCurrency(pedido.total)}',
                                      style: TextStyle(
                                        color: textLight,
                                        fontSize: 12,
                                      ),
                          ),
                          if (pedido.descuento > 0)
                            Text(
                              'Descuento: -${formatCurrency(pedido.descuento)}',
                              style: TextStyle(
                                          color: AppTheme.warning,
                                fontSize: 12,
                              ),
                            ),
                          if (pedido.propina > 0)
                            Text(
                              'Propina: +${formatCurrency(pedido.propina)}',
                              style: TextStyle(
                                          color: AppTheme.success,
                                fontSize: 12,
                              ),
                            ),
                          Divider(height: 8),
                        ],
                        Text(
                          'PAGADO: ${formatCurrency(PaymentCalculator.calcularTotalRealDetalle(pedido.total, pedido.descuento, pedido.propina))}',
                          style: TextStyle(
                                      color: AppTheme.success,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                SizedBox(height: 8),

                // Información básica en 2 columnas
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tipo: ${pedido.tipo}',
                            style: TextStyle(color: textLight, fontSize: 12),
                          ),
                          Text(
                            'Forma de Pago: ${pedido.formaPago}',
                            style: TextStyle(color: textLight, fontSize: 12),
                          ),
                          Text(
                            'Mesero: ${pedido.pagadoPor ?? pedido.mesero ?? 'Sin usuario'}',
                            style: TextStyle(color: textLight, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Fecha: ${_formatDate(pedido.fecha)}',
                            style: TextStyle(color: textLight, fontSize: 12),
                          ),
                          Text(
                            'ID: ${pedido.id.length > 8 ? pedido.id.substring(pedido.id.length - 8) : pedido.id}',
                            style: TextStyle(color: textLight, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // 💰 DESGLOSE DE PAGOS MIXTOS
                if (_esPagoMixto(pedido)) ...[
                  Container(
                    margin: EdgeInsets.only(top: 8),
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: primary.withValues(alpha: 0.3),
                                ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.account_balance_wallet,
                                        color: primary,
                              size: 16,
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Desglose del pago mixto:',
                              style: TextStyle(
                                          color: primary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        ..._obtenerDesglosePagos(pedido).entries
                            .map(
                              (entry) => Padding(
                                padding: EdgeInsets.only(bottom: 4),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          entry.key.toLowerCase() == 'efectivo'
                                              ? Icons.money
                                              : entry.key
                                                    .toLowerCase()
                                                    .contains('transfer')
                                              ? Icons.account_balance
                                              : Icons.credit_card,
                                          color: textLight,
                                          size: 14,
                                        ),
                                        SizedBox(width: 6),
                                        Text(
                                          '${entry.key}:',
                                          style: TextStyle(
                                            color: textLight,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      formatCurrency(entry.value),
                                      style: TextStyle(
                                                  color: primary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        Divider(
                          height: 12,
                                    color: primary.withValues(alpha: 0.3),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Total verificado:',
                              style: TextStyle(
                                          color: primary,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              formatCurrency(
                                _obtenerDesglosePagos(
                                  pedido,
                                ).values.fold(0.0, (a, b) => a + b),
                              ),
                              style: TextStyle(
                                          color: AppTheme.success,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
                  )
                  .toList(),
            ],
          );
        }).toList(),
      ],
    );
  }

  Widget _buildResumenFinalConsolidado() {
    final resumen = _resumen!.resumenFinal;
    final movimientos = _resumen!.movimientosEfectivo;
    final ventas = _resumen!.resumenVentas;

    // ✅ ARREGLADO: Usar el total correcto de ventas desde resumenVentas (que se muestra correctamente arriba)
    final totalVentasCorrectas = ventas.totalVentas;

    // 🐛 DEBUG: Imprimir valores para entender las discrepancias
      
      
      
      
              
    // Calcular balance final con datos corregidos
    final ingresosTotales =
        movimientos.fondoInicial +
        movimientos.totalIngresosCaja +
        totalVentasCorrectas; // ✅ CORREGIDO: Incluir fondo inicial
    final egresosTotales = resumen.totalGastos + resumen.totalCompras;
    final balanceFinal = ingresosTotales - egresosTotales;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Resumen Final Consolidado', Icons.analytics),
        _buildCard(
          child: Column(
            children: [
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Text(
                      'BALANCE FINAL',
                      style: TextStyle(
                        color: primary,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(width: 28),
                    Text(
                      formatCurrency(balanceFinal),
                      style: TextStyle(
                        color: balanceFinal >= 0
                            ? AppTheme.success
                            : AppTheme.error,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 16),
              _buildInfoRow(
                'Fondo Inicial',
                formatCurrency(
                  movimientos.fondoInicial,
                ), // ✅ CORREGIDO: Usar movimientos
              ),
              Divider(color: textLight.withValues(alpha: 0.3)),
              Text(
                'INGRESOS:',
                style: TextStyle(
                  color: AppTheme.success,
                  fontWeight: FontWeight.bold,
                ),
              ),
              _buildInfoRow(
                '+ Total Ventas',
                formatCurrency(totalVentasCorrectas),
                valueColor: AppTheme.success,
              ),
              // ✅ DESGLOSE: Mostrar desglose de ventas (usando datos correctos de resumenVentas)
              Padding(
                padding: EdgeInsets.only(left: 16),
                child: Column(
                  children: [
                    _buildInfoRow(
                      '  • Efectivo',
                      formatCurrency(
                        ventas.ventasPorFormaPago['efectivo'] ?? 0,
                      ),
                      valueColor: AppTheme.success.withValues(alpha: 0.8),
                    ),
                    _buildInfoRow(
                      '  • Transferencia',
                      formatCurrency(
                        ventas.ventasPorFormaPago['transferencia'] ?? 0,
                      ),
                      valueColor: AppTheme.success.withValues(alpha: 0.8),
                    ),
                  ],
                ),
              ),
              _buildInfoRow(
                '+ Ingresos de Caja',
                formatCurrency(movimientos.totalIngresosCaja),
                valueColor: AppTheme.success,
              ),
              _buildInfoRow(
                '= Subtotal Ingresos',
                formatCurrency(ingresosTotales),
                valueColor: AppTheme.success,
              ),
              Divider(color: textLight.withValues(alpha: 0.3)),
              Text(
                'EGRESOS:',
                style: TextStyle(
                  color: AppTheme.error,
                  fontWeight: FontWeight.bold,
                ),
              ),
              _buildInfoRow(
                '- Total Gastos',
                formatCurrency(resumen.totalGastos),
                valueColor: AppTheme.error,
              ),
              _buildInfoRow(
                '- Total Compras',
                formatCurrency(resumen.totalCompras),
                valueColor: AppTheme.error,
              ),
              _buildInfoRow(
                '= Subtotal Egresos',
                formatCurrency(egresosTotales),
                valueColor: AppTheme.error,
              ),
              Divider(color: textLight.withValues(alpha: 0.3)),
              _buildInfoRow(
                'Efectivo Esperado en Caja',
                formatCurrency(resumen.efectivoEsperado),
                valueColor: primary,
              ),
              _buildInfoRow(
                'Utilidad Bruta',
                formatCurrency(resumen.utilidadBruta),
                valueColor: resumen.utilidadBruta >= 0
                    ? AppTheme.success
                    : AppTheme.error,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _formatDate(String dateString) {
    try {
      final date = DateTime.parse(dateString);
      // Formato 12 horas con AM/PM
      final hour24 = date.hour;
      final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
      final period = hour24 >= 12 ? 'PM' : 'AM';
      return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${hour12.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')} $period';
    } catch (e) {
      return dateString;
    }
  }
}
