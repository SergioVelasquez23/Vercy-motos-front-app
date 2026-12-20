/// Lo mínimo que necesita `calcularTotalesFactura` de una línea de venta.
/// Lo cumplen las líneas de pedido/factura (`ItemPedidoUnified`) y las de
/// cotización (`ItemCotizacion`), para que ambos documentos sumen sus
/// totales con la misma fórmula.
abstract interface class LineaVenta {
  /// Cantidad × precio unitario, sin impuestos ni descuentos.
  double get subtotal;

  /// IVA de la línea, calculado sobre el precio con su descuento.
  double get valorImpuesto;
  double get valorDescuento;
}
