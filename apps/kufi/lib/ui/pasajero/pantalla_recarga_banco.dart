import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:kufi_core/kufi_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../alcance.dart';
import '../../servicios/pasarela_banco.dart';
import '../../tema.dart';
import '../widgets.dart';

class PantallaRecarga extends StatefulWidget {
  const PantallaRecarga({super.key, this.pasarela});

  final PasarelaBanco? pasarela;

  @override
  State<PantallaRecarga> createState() => _PantallaRecargaState();
}

class _PantallaRecargaState extends State<PantallaRecarga> {
  final _otro = TextEditingController();
  PasarelaBanco? _pasarela;
  double _monto = 20;
  QrGenerado? _qr;
  EstadoQr? _estado;
  String? _error;
  var _cargando = false;
  Timer? _reloj;
  var _acreditado = false;
  var _anulado = false;

  PasarelaBanco get _banco => _pasarela!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sesion = KufiScope.of(context).sesion;
    _pasarela ??=
        widget.pasarela ??
        pasarelaDesdeEntorno(cuentaId: sesion?.id, telefono: sesion?.telefono);
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _otro.dispose();
    super.dispose();
  }

  String _mensaje(Object error) =>
      '$error'.replaceFirst('Bad state: ', '').replaceFirst('Exception: ', '');

  Future<void> _generar() async {
    setState(() {
      _cargando = true;
      _error = null;
      _qr = null;
      _estado = null;
      _acreditado = false;
      _anulado = false;
    });
    try {
      final qr = await _banco.generarQr(
        monto: _monto,
        descripcion: 'Recarga Subí',
      );
      if (!mounted) return;
      setState(() => _qr = qr);
      _reloj?.cancel();
      await _consultar();
      _reloj = Timer.periodic(const Duration(seconds: 4), (_) => _consultar());
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _mensaje(error));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _consultar() async {
    final qr = _qr;
    if (qr == null || _acreditado || _anulado) return;
    try {
      final estado = await _banco.estadoQr(qr.qrId);
      if (!mounted) return;
      setState(() => _estado = estado);
      if (estado.anulado) {
        _reloj?.cancel();
        setState(() {
          _anulado = true;
          _error = 'El QR fue anulado.';
        });
        return;
      }
      if (estado.pagado) {
        _reloj?.cancel();
        final pagado = estado.monto ?? qr.monto;
        if (!montosIguales(pagado, qr.monto)) {
          setState(
            () => _error = 'El banco informó un monto distinto al del QR.',
          );
          return;
        }
        final centavos = (qr.monto * 100).round();
        KufiScope.of(context).acreditarRecarga(
          clave: qr.qrId,
          centavos: centavos,
          nota: estado.nombre ?? estado.banco ?? 'Banco Económico',
        );
        setState(() => _acreditado = true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _mensaje(error));
    }
  }

  Future<void> _cancelar() async {
    final qr = _qr;
    if (qr == null) return;
    _reloj?.cancel();
    try {
      await _banco.cancelarQr(qr.qrId);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _mensaje(error));
      return;
    }
    if (!mounted) return;
    setState(() {
      _qr = null;
      _estado = null;
      _anulado = false;
      _error = null;
    });
  }

  Future<void> _compartir() async {
    final qr = _qr;
    if (qr == null || qr.imagenBase64.isEmpty) return;
    final bytes = base64Decode(qr.imagenBase64);
    final dir = await getTemporaryDirectory();
    final archivo = File('${dir.path}/subi-qr.png');
    await archivo.writeAsBytes(bytes);
    await Share.shareXFiles([
      XFile(archivo.path),
    ], text: 'Recarga Subí Bs ${qr.monto.toStringAsFixed(2)}');
  }

  @override
  Widget build(BuildContext context) {
    final qr = _qr;
    final falta = qr?.vence.difference(DateTime.now());
    return Scaffold(
      appBar: AppBar(
        leading: const BotonAtras(),
        title: const Text('Recargar'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Elegí el monto',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final valor in const [10.0, 20.0, 50.0, 100.0])
                ChoiceChip(
                  label: Text('Bs ${valor.toStringAsFixed(0)}'),
                  selected: _monto == valor,
                  onSelected: (_) => setState(() => _monto = valor),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _otro,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Otro monto',
              prefixText: 'Bs ',
            ),
            onChanged: (texto) {
              final valor = double.tryParse(texto.replaceAll(',', '.'));
              if (valor != null && valor > 0) setState(() => _monto = valor);
            },
          ),
          const SizedBox(height: 16),
          BotonKufi(
            texto: _cargando ? 'Generando…' : 'Generar QR',
            onPressed: _cargando ? null : _generar,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: ColoresKufi.peligro)),
          ],
          if (qr != null) ...[
            const SizedBox(height: 20),
            if (qr.imagenBase64.isNotEmpty)
              Image.memory(base64Decode(qr.imagenBase64), height: 260)
            else
              Center(child: QrImageView(data: qr.qrId, size: 220)),
            const SizedBox(height: 8),
            Text(
              falta == null || falta.isNegative
                  ? 'El QR venció'
                  : 'Vence en ${falta.inMinutes}:${(falta.inSeconds % 60).toString().padLeft(2, '0')}',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            BotonKufi(
              texto: 'Compartir o guardar',
              contorno: true,
              onPressed: _compartir,
            ),
            const SizedBox(height: 8),
            BotonKufi(
              texto: 'Cancelar QR',
              peligro: true,
              contorno: true,
              onPressed: _cancelar,
            ),
          ],
          if (_anulado) ...[
            const SizedBox(height: 16),
            const Text(
              'QR anulado',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const Text(
              'Este código ya no se puede pagar. Generá uno nuevo si querés recargar.',
            ),
          ],
          if (_estado?.pagado == true) ...[
            const SizedBox(height: 16),
            Text(
              'Pago acreditado',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('Banco: ${_estado?.banco ?? 'Banco Económico'}'),
            Text('Nombre: ${_estado?.nombre ?? 'Titular'}'),
            Text(
              'Monto: ${Dinero(((_estado?.monto ?? qr?.monto ?? 0) * 100).round()).texto}',
            ),
            Text('Hora: ${_estado?.hora ?? ''}'),
          ],
        ],
      ),
    );
  }
}

class PantallaRecibir extends StatelessWidget {
  const PantallaRecibir({super.key});

  @override
  Widget build(BuildContext context) {
    final estado = KufiScope.of(context);
    final usuario = estado.sesion;
    final datos = 'subi://recibir/${usuario?.id ?? 'cuenta'}';
    return Scaffold(
      appBar: AppBar(leading: const BotonAtras(), title: const Text('Recibir')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              usuario?.nombre ?? 'Tu cuenta',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
            ),
            const SizedBox(height: 8),
            Text(usuario?.telefono ?? ''),
            const SizedBox(height: 20),
            QrImageView(data: datos, size: 220),
            const SizedBox(height: 12),
            const Text('Mostrá este código para que te paguen con Subí.'),
          ],
        ),
      ),
    );
  }
}
