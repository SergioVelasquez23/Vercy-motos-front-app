import 'package:flutter/material.dart';

/// Casilla "se pagó con efectivo de la caja" para los diálogos de pago: si se
/// marca, el pago se resta del efectivo esperado al cerrar la caja.
class PagarDesdeCajaCheckbox extends StatefulWidget {
  final ValueChanged<bool> onChanged;

  const PagarDesdeCajaCheckbox({super.key, required this.onChanged});

  @override
  State<PagarDesdeCajaCheckbox> createState() => _PagarDesdeCajaCheckboxState();
}

class _PagarDesdeCajaCheckboxState extends State<PagarDesdeCajaCheckbox> {
  bool _marcada = false;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: const Text('Pagado con efectivo de la caja'),
      value: _marcada,
      onChanged: (v) {
        setState(() => _marcada = v ?? false);
        widget.onChanged(_marcada);
      },
    );
  }
}
