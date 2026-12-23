// Lógica de la pantalla de facturación que no necesita widgets: validar el
// pago mixto, repartir el total entre formas de pago y armar los datos del
// cliente que viajan con el pedido.
//
// Primer corte de la Fase 3 (docs/GUIA_DESARROLLO.md §3.2): antes vivía
// dentro de `_guardarYPagar` en facturacion_screen.dart, con un bloque casi
// igual por cada una de las 11 formas de pago. Los próximos cortes mueven
// acá la secuencia de red (crear pedido, pagar, marcar asesor/cotización),
// recibiendo los servicios por constructor.

import '../models/cliente.dart';
import '../utils/currency_utils.dart';

class FacturacionController {
  const FacturacionController();

  /// Diferencia máxima, en pesos, entre la suma del pago mixto y el total
  /// a pagar. Absorbe redondeos. La usan la validación al cobrar y el aviso
  /// en vivo de `MetodoPagoSection`.
  static const double toleranciaPagoMixto = 10;

  /// Formas de pago que se pueden repartir en un pago mixto.
  static const List<String> metodosMixtos = [
    'efectivo',
    'transferencia',
    'tarjeta',
    'sistecredito',
    'bold',
    'addi',
    'credilondon',
    'nequi',
    'daviplata',
    'bancolombia',
  ];

  /// Todas las formas de pago con monto propio en el pedido, en el orden en
  /// que se guardan. `datafono` no se reparte en pago mixto: solo lleva monto
  /// cuando es el método elegido.
  static const List<String> metodosConMonto = [
    'efectivo',
    'transferencia',
    'tarjeta',
    'sistecredito',
    'datafono',
    'bold',
    'addi',
    'credilondon',
    'nequi',
    'daviplata',
    'bancolombia',
  ];

  /// Nombre de cada forma de pago en el desglose de la factura impresa.
  static const Map<String, String> _etiquetasDesglose = {
    'efectivo': 'Efectivo',
    'tarjeta': 'Tarjeta',
    'transferencia': 'Transferencia',
    'sistecredito': 'Sistecredito',
    'datafono': 'Datafono',
    'nequi': 'Nequi',
    'daviplata': 'DaviPlata',
    'bancolombia': 'Bancolombia',
    'bold': 'Bold',
    'addi': 'Addi',
    'credilondon': 'Credilondon',
  };

  bool cuadraPagoMixto({required double suma, required double total}) =>
      (suma - total).abs() <= toleranciaPagoMixto;

  /// `null` si los montos del pago mixto cubren el total (con la tolerancia);
  /// si no, el mensaje que se le muestra al cajero.
  String? validarPagoMixto({required double suma, required double total}) {
    if (cuadraPagoMixto(suma: suma, total: total)) return null;
    final diferencia = suma - total;
    return diferencia < 0
        ? 'El pago mixto no alcanza el total a pagar. Faltan ${CurrencyUtils.format(diferencia.abs())}.'
        : 'El pago mixto supera el total a pagar. Sobran ${CurrencyUtils.format(diferencia)}.';
  }

  /// Monto que corresponde a cada forma de pago de [metodosConMonto].
  ///
  /// Con un método simple, todo el [total] va a ese método. Con `multiple`,
  /// cada método toma lo que el cajero escribió en [montosMixtos] (las
  /// claves que falten valen 0). Cualquier otro método deja todo en 0.
  Map<String, double> montosPorMetodo({
    required String metodo,
    required double total,
    Map<String, double> montosMixtos = const {},
  }) {
    final esMixto = metodo == 'multiple';
    return {
      for (final m in metodosConMonto)
        m: metodo == m
            ? total
            : (esMixto && m != 'datafono' ? (montosMixtos[m] ?? 0.0) : 0.0),
    };
  }

  /// Desglose para la factura impresa: solo las formas de pago con monto.
  List<Map<String, dynamic>> desglosePagosParciales(Map<String, double> montos) => [
        for (final entrada in _etiquetasDesglose.entries)
          if ((montos[entrada.key] ?? 0) > 0)
            {'formaPago': entrada.value, 'monto': montos[entrada.key]},
      ];

  /// "CC 123456" o "NIT 900123456-7".
  String nitCliente(Cliente cliente) =>
      '${cliente.tipoIdentificacion} ${cliente.numeroIdentificacion}'
      '${cliente.digitoVerificacion != null ? "-${cliente.digitoVerificacion}" : ""}';

  /// Datos del cliente que se guardan en `datosAdicionales` del pedido, para
  /// que el PDF y la DIAN no dependan de volver a buscar al cliente.
  Map<String, dynamic> datosAdicionalesCliente(Cliente cliente) => {
        'clienteNombreCompleto': cliente.nombreCompleto,
        'clienteNit': nitCliente(cliente),
        'clienteDireccion': cliente.direccion,
        'clienteTelefono': cliente.telefono,
        'clienteCorreo': cliente.correo,
        'clienteDepartamento': cliente.departamento,
        'clienteCiudad': cliente.ciudad,
        'clienteTipoId': cliente.tipoIdentificacion,
      };
}
