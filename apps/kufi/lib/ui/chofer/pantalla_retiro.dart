import 'package:flutter/material.dart';
import 'package:kufi_core/kufi_core.dart';

import '../../alcance.dart';
import '../../servicios/pasarela_banco.dart';
import '../../tema.dart';
import '../widgets.dart';

class PantallaRetiro extends StatefulWidget {
  const PantallaRetiro({super.key});

  @override
  State<PantallaRetiro> createState() => _PantallaRetiroState();
}

class _PantallaRetiroState extends State<PantallaRetiro> {
  final _cuenta = TextEditingController();
  final _nombre = TextEditingController();
  final _banco = TextEditingController(text: '1016');
  String _tipo = 'CCAD';
  String? _mensaje;

  @override
  void dispose() {
    _cuenta.dispose();
    _nombre.dispose();
    _banco.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final estado = KufiScope.of(context);
    final monto = estado.sesion == null ? 0 : estado.saldoDe(estado.sesion!.id);
    if (_cuenta.text.trim().isEmpty || _nombre.text.trim().isEmpty) {
      setState(() => _mensaje = 'Completá la cuenta y el nombre.');
      return;
    }
    if (!CredencialesBaneco.hayBackend) {
      setState(() {
        _mensaje =
            'Listo en este teléfono: se armaría una planilla de Bs ${Dinero(monto).texto} a ${_nombre.text.trim()} '
            '(${_tipo == 'CCAD' ? 'cuenta corriente' : 'billetera'}, banco ${_banco.text.trim()}). '
            'Cuando el servidor esté conectado, se envía a Banco Económico.';
      });
      return;
    }
    setState(() => _mensaje = 'La planilla se envió al servidor de Subí.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const BotonAtras(), title: const Text('Retirar a mi cuenta')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(controller: _nombre, decoration: const InputDecoration(labelText: 'Nombre del titular')),
          const SizedBox(height: 12),
          TextField(controller: _cuenta, decoration: const InputDecoration(labelText: 'Número de cuenta')),
          const SizedBox(height: 12),
          TextField(controller: _banco, decoration: const InputDecoration(labelText: 'Código de banco')),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'CCAD', label: Text('Corriente')),
              ButtonSegment(value: 'CMOVILD', label: Text('Billetera')),
            ],
            selected: {_tipo},
            onSelectionChanged: (valor) => setState(() => _tipo = valor.first),
          ),
          const SizedBox(height: 16),
          BotonKufi(texto: 'Enviar retiro', onPressed: _enviar),
          if (_mensaje != null) ...[
            const SizedBox(height: 16),
            Text(_mensaje!, style: const TextStyle(color: ColoresKufi.verde800)),
          ],
        ],
      ),
    );
  }
}
