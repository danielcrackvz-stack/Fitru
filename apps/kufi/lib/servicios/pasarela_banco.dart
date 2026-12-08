import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:kufi_core/kufi_core.dart';

class QrGenerado {
  const QrGenerado({
    required this.qrId,
    required this.imagenBase64,
    required this.transactionId,
    required this.monto,
    required this.vence,
  });

  final String qrId;
  final String imagenBase64;
  final String transactionId;
  final double monto;
  final DateTime vence;
}

class EstadoQr {
  const EstadoQr({required this.codigo, this.banco, this.nombre, this.monto, this.hora});

  final int codigo;
  final String? banco;
  final String? nombre;
  final double? monto;
  final String? hora;

  bool get pagado => codigo == 1;
}

abstract class PasarelaBanco {
  Future<QrGenerado> generarQr({required double monto, required String descripcion});
  Future<EstadoQr> estadoQr(String qrId);
  Future<void> cancelarQr(String qrId);
}

class PasarelaNoConfigurada implements PasarelaBanco {
  @override
  Future<void> cancelarQr(String qrId) async {}

  @override
  Future<EstadoQr> estadoQr(String qrId) async => const EstadoQr(codigo: 0);

  @override
  Future<QrGenerado> generarQr({required double monto, required String descripcion}) {
    throw StateError(
      'La recarga no está configurada. Falta el backend o las variables del banco.',
    );
  }
}

class CredencialesBaneco {
  static const base = String.fromEnvironment(
    'BANECO_BASE_URL',
    defaultValue: 'https://apimktdesa.baneco.com.bo/ApiGateway/',
  );
  static const usuario = String.fromEnvironment('BANECO_USER');
  static const password = String.fromEnvironment('BANECO_PASSWORD');
  static const llave = String.fromEnvironment('BANECO_AES_KEY');
  static const cuenta = String.fromEnvironment('BANECO_CUENTA_ABONO');
  static const backend = String.fromEnvironment('SUBI_BACKEND_URL');

  static bool get haySandbox =>
      usuario.isNotEmpty && password.isNotEmpty && llave.length == 32 && cuenta.isNotEmpty;

  static bool get hayBackend => backend.isNotEmpty;
}

PasarelaBanco pasarelaDesdeEntorno({http.Client? cliente}) {
  if (CredencialesBaneco.hayBackend) {
    return PasarelaBackend(CredencialesBaneco.backend, cliente: cliente);
  }
  if (CredencialesBaneco.haySandbox) {
    return PasarelaSandboxDirecta(
      base: CredencialesBaneco.base,
      usuario: CredencialesBaneco.usuario,
      password: CredencialesBaneco.password,
      llave: CredencialesBaneco.llave,
      cuenta: CredencialesBaneco.cuenta,
      cliente: cliente,
    );
  }
  return PasarelaNoConfigurada();
}

class PasarelaSandboxDirecta implements PasarelaBanco {
  PasarelaSandboxDirecta({
    required this.base,
    required this.usuario,
    required this.password,
    required this.llave,
    required this.cuenta,
    http.Client? cliente,
  }) : _cliente = cliente ?? http.Client(),
       _cifrado = CifradoBaneco(llave);

  final String base;
  final String usuario;
  final String password;
  final String llave;
  final String cuenta;
  final http.Client _cliente;
  final CifradoBaneco _cifrado;
  String? _token;
  DateTime? _venceToken;

  Uri _uri(String camino) {
    final raiz = base.endsWith('/') ? base : '$base/';
    return Uri.parse('$raiz$camino');
  }

  Future<String> _tokenValido() async {
    final actual = _token;
    final vence = _venceToken;
    if (actual != null && vence != null && DateTime.now().isBefore(vence)) return actual;
    final respuesta = await _cliente.post(
      _uri('api/authentication/authenticate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'userName': usuario,
        'password': _cifrado.cifrar(password),
      }),
    );
    final datos = jsonDecode(respuesta.body);
    if (datos is! Map || datos['responseCode'] != 0 || datos['token'] == null) {
      throw StateError('El banco no aceptó el ingreso.');
    }
    _token = '${datos['token']}';
    _venceToken = DateTime.now().add(const Duration(minutes: 25));
    return _token!;
  }

  Map<String, String> _headers(String token) => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  @override
  Future<QrGenerado> generarQr({required double monto, required String descripcion}) async {
    final token = await _tokenValido();
    final id = 'SUBI${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(999)}';
    final transactionId = id.length > 30 ? id.substring(0, 30) : id;
    final vence = DateTime.now().add(const Duration(minutes: 15));
    final respuesta = await _cliente.post(
      _uri('api/qrsimple/generateQR'),
      headers: _headers(token),
      body: jsonEncode({
        'transactionId': transactionId,
        'accountCredit': _cifrado.cifrar(cuenta),
        'currency': 'BOB',
        'amount': monto.toStringAsFixed(2),
        'description': descripcion.length > 100 ? descripcion.substring(0, 100) : descripcion,
        'dueDate': '${vence.year.toString().padLeft(4, '0')}-${vence.month.toString().padLeft(2, '0')}-${vence.day.toString().padLeft(2, '0')}',
        'singleUse': true,
        'modifyAmount': false,
      }),
    );
    final datos = jsonDecode(respuesta.body);
    if (datos is! Map || datos['qrId'] == null) {
      throw StateError('El banco no generó el QR.');
    }
    return QrGenerado(
      qrId: '${datos['qrId']}',
      imagenBase64: '${datos['qrImage'] ?? ''}',
      transactionId: transactionId,
      monto: monto,
      vence: vence,
    );
  }

  @override
  Future<EstadoQr> estadoQr(String qrId) async {
    final token = await _tokenValido();
    final respuesta = await _cliente.get(_uri('api/qrsimple/v2/statusQR/$qrId'), headers: _headers(token));
    final datos = jsonDecode(respuesta.body);
    if (datos is! Map) return const EstadoQr(codigo: 0);
    final pagos = datos['payment'];
    Map? pago;
    if (pagos is List && pagos.isNotEmpty && pagos.first is Map) pago = pagos.first as Map;
    return EstadoQr(
      codigo: (datos['statusQrCode'] as num?)?.toInt() ?? 0,
      banco: pago?['originBank']?.toString() ?? pago?['bankName']?.toString(),
      nombre: pago?['originName']?.toString() ?? pago?['clientName']?.toString(),
      monto: (pago?['amount'] as num?)?.toDouble(),
      hora: pago?['paymentDate']?.toString() ?? pago?['date']?.toString(),
    );
  }

  @override
  Future<void> cancelarQr(String qrId) async {
    final token = await _tokenValido();
    await _cliente.delete(
      _uri('api/qrsimple/cancelQR'),
      headers: _headers(token),
      body: jsonEncode({'qrId': qrId}),
    );
  }
}

class PasarelaBackend implements PasarelaBanco {
  PasarelaBackend(this.base, {http.Client? cliente}) : _cliente = cliente ?? http.Client();

  final String base;
  final http.Client _cliente;

  Uri _uri(String camino) {
    final raiz = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return Uri.parse('$raiz$camino');
  }

  @override
  Future<QrGenerado> generarQr({required double monto, required String descripcion}) async {
    final respuesta = await _cliente.post(
      _uri('/api/qr/generar'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'monto': monto, 'descripcion': descripcion, 'cuentaId': 'pasajero'}),
    );
    final datos = jsonDecode(respuesta.body);
    if (datos is! Map || datos['qrId'] == null) {
      throw StateError('No se pudo generar el QR.');
    }
    return QrGenerado(
      qrId: '${datos['qrId']}',
      imagenBase64: '${datos['qrImage'] ?? ''}',
      transactionId: '${datos['transactionId'] ?? ''}',
      monto: monto,
      vence: DateTime.tryParse('${datos['vence']}') ?? DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<EstadoQr> estadoQr(String qrId) async {
    final respuesta = await _cliente.get(_uri('/api/qr/estado/$qrId'));
    final datos = jsonDecode(respuesta.body);
    if (datos is! Map) return const EstadoQr(codigo: 0);
    return EstadoQr(
      codigo: (datos['statusQrCode'] as num?)?.toInt() ?? 0,
      banco: datos['banco']?.toString(),
      nombre: datos['nombre']?.toString(),
      monto: (datos['monto'] as num?)?.toDouble(),
      hora: datos['hora']?.toString(),
    );
  }

  @override
  Future<void> cancelarQr(String qrId) async {
    await _cliente.post(
      _uri('/api/qr/cancelar'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'qrId': qrId}),
    );
  }
}
