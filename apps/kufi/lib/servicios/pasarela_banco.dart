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
  const EstadoQr({
    required this.codigo,
    this.banco,
    this.nombre,
    this.monto,
    this.hora,
  });

  final int codigo;
  final String? banco;
  final String? nombre;
  final double? monto;
  final String? hora;

  bool get pagado => codigo == EstadoQrBaneco.pagado;
  bool get anulado => codigo == EstadoQrBaneco.anulado;
  bool get pendiente => codigo == EstadoQrBaneco.pendiente;
}

abstract class PasarelaBanco {
  Future<QrGenerado> generarQr({
    required double monto,
    required String descripcion,
  });
  Future<EstadoQr> estadoQr(String qrId);
  Future<void> cancelarQr(String qrId);
}

class PasarelaNoConfigurada implements PasarelaBanco {
  @override
  Future<void> cancelarQr(String qrId) async {}

  @override
  Future<EstadoQr> estadoQr(String qrId) async => const EstadoQr(codigo: 0);

  @override
  Future<QrGenerado> generarQr({
    required double monto,
    required String descripcion,
  }) {
    throw ErrorBaneco(
      'La recarga no está configurada. Falta SUBI_BACKEND_URL o, solo en desarrollo, el sandbox directo.',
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
  static const appKey = String.fromEnvironment('SUBI_APP_KEY');
  static const sesionFija = String.fromEnvironment('SUBI_SESSION_TOKEN');
  static const sandboxDirecto = bool.fromEnvironment('BANECO_SANDBOX_DIRECT');

  static bool get haySandbox =>
      sandboxDirecto &&
      usuario.isNotEmpty &&
      password.isNotEmpty &&
      llave.length == 32 &&
      cuenta.isNotEmpty;

  static bool get hayBackend => backend.isNotEmpty;
}

PasarelaBanco pasarelaDesdeEntorno({
  http.Client? cliente,
  String? cuentaId,
  String? telefono,
}) {
  if (CredencialesBaneco.hayBackend) {
    return PasarelaBackend(
      CredencialesBaneco.backend,
      cliente: cliente,
      cuentaId: cuentaId,
      telefono: telefono,
      appKey: CredencialesBaneco.appKey,
      sesionFija: CredencialesBaneco.sesionFija,
    );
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

Map<String, dynamic> _jsonMapa(http.Response respuesta) {
  if (respuesta.body.trim().isEmpty) return <String, dynamic>{};
  try {
    final datos = jsonDecode(respuesta.body);
    if (datos is Map<String, dynamic>) return datos;
    if (datos is Map) return datos.cast<String, dynamic>();
  } on FormatException {
    throw ErrorBaneco(
      'El banco devolvió una respuesta que no es JSON.',
      codigoHttp: respuesta.statusCode,
    );
  }
  throw ErrorBaneco(
    'El banco devolvió una respuesta inesperada.',
    codigoHttp: respuesta.statusCode,
  );
}

EstadoQr _estadoDesdeConsulta(ConsultaEstadoQr consulta) {
  final pago = consulta.pago;
  return EstadoQr(
    codigo: consulta.statusQrCode,
    banco: pago?.senderBankCode,
    nombre: pago?.senderName,
    monto: pago?.amount,
    hora: pago?.horaRecibo,
  );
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

  Future<String> _tokenValido({bool forzar = false}) async {
    final actual = _token;
    final vence = _venceToken;
    if (!forzar &&
        actual != null &&
        vence != null &&
        DateTime.now().isBefore(vence)) {
      return actual;
    }
    final respuesta = await _cliente.post(
      _uri('api/authentication/authenticate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'userName': usuario,
        'password': _cifrado.cifrar(password),
      }),
    );
    final datos = _jsonMapa(respuesta);
    exigirExitoBaneco(
      datos,
      codigoHttp: respuesta.statusCode,
      respaldo: 'El banco no aceptó el ingreso.',
    );
    if (datos['token'] == null) {
      throw ErrorBaneco('El banco no devolvió un token.');
    }
    _token = '${datos['token']}';
    _venceToken = DateTime.now().add(const Duration(minutes: 25));
    return _token!;
  }

  Map<String, String> _headers(String token) => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  Future<http.Response> _conToken(
    Future<http.Response> Function(String token) enviar,
  ) async {
    var token = await _tokenValido();
    var respuesta = await enviar(token);
    if (respuesta.statusCode == 401) {
      _token = null;
      _venceToken = null;
      token = await _tokenValido(forzar: true);
      respuesta = await enviar(token);
    }
    return respuesta;
  }

  @override
  Future<QrGenerado> generarQr({
    required double monto,
    required String descripcion,
  }) async {
    final id =
        'SUBI${DateTime.now().millisecondsSinceEpoch}${Random().nextInt(999)}';
    final transactionId = id.length > 30 ? id.substring(0, 30) : id;
    final vence = DateTime.now().add(const Duration(minutes: 15));
    final respuesta = await _conToken(
      (token) => _cliente.post(
        _uri('api/qrsimple/generateQR'),
        headers: _headers(token),
        body: jsonEncode({
          'transactionId': transactionId,
          'accountCredit': _cifrado.cifrar(cuenta),
          'currency': 'BOB',
          'amount': montoParaBaneco(monto),
          'description': descripcion.length > 100
              ? descripcion.substring(0, 100)
              : descripcion,
          'dueDate':
              '${vence.year.toString().padLeft(4, '0')}-${vence.month.toString().padLeft(2, '0')}-${vence.day.toString().padLeft(2, '0')}',
          'singleUse': true,
          'modifyAmount': false,
        }),
      ),
    );
    final datos = _jsonMapa(respuesta);
    exigirExitoBaneco(
      datos,
      codigoHttp: respuesta.statusCode,
      respaldo: 'El banco no generó el QR.',
    );
    if (datos['qrId'] == null) {
      throw ErrorBaneco(mensajeDe(datos, 'El banco no generó el QR.'));
    }
    return QrGenerado(
      qrId: '${datos['qrId']}',
      imagenBase64: '${datos['qrImage'] ?? ''}',
      transactionId: transactionId,
      monto: montoParaBaneco(monto).toDouble(),
      vence: vence,
    );
  }

  @override
  Future<EstadoQr> estadoQr(String qrId) async {
    final respuesta = await _conToken(
      (token) => _cliente.get(
        _uri('api/qrsimple/v2/statusQR/$qrId'),
        headers: _headers(token),
      ),
    );
    final datos = _jsonMapa(respuesta);
    exigirExitoBaneco(
      datos,
      codigoHttp: respuesta.statusCode,
      respaldo: 'No se pudo consultar el QR.',
    );
    return _estadoDesdeConsulta(consultaEstadoDesde(datos));
  }

  @override
  Future<void> cancelarQr(String qrId) async {
    final respuesta = await _conToken(
      (token) => _cliente.delete(
        _uri('api/qrsimple/cancelQR'),
        headers: _headers(token),
        body: jsonEncode({'qrId': qrId}),
      ),
    );
    final datos = _jsonMapa(respuesta);
    exigirExitoBaneco(
      datos,
      codigoHttp: respuesta.statusCode,
      respaldo: 'No se pudo anular el QR.',
    );
  }
}

class PasarelaBackend implements PasarelaBanco {
  PasarelaBackend(
    this.base, {
    http.Client? cliente,
    this.cuentaId,
    this.telefono,
    this.appKey = '',
    this.sesionFija = '',
  }) : _cliente = cliente ?? http.Client();

  final String base;
  final http.Client _cliente;
  final String? cuentaId;
  final String? telefono;
  final String appKey;
  final String sesionFija;
  String? _sesion;

  Uri _uri(String camino) {
    final raiz = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    return Uri.parse('$raiz$camino');
  }

  Future<String> _tokenSesion({bool forzar = false}) async {
    if (!forzar && sesionFija.isNotEmpty) return sesionFija;
    if (!forzar && _sesion != null && _sesion!.isNotEmpty) return _sesion!;
    if (forzar && sesionFija.isNotEmpty && appKey.isEmpty) return sesionFija;
    final cuenta = cuentaId?.trim() ?? '';
    if (cuenta.isEmpty) {
      throw ErrorBaneco('Hace falta una sesión para recargar.');
    }
    if (appKey.isEmpty && sesionFija.isEmpty) {
      throw ErrorBaneco(
        'Falta SUBI_APP_KEY o SUBI_SESSION_TOKEN para hablar con el backend.',
      );
    }
    final respuesta = await _cliente.post(
      _uri('/api/auth/sesion'),
      headers: {
        'Content-Type': 'application/json',
        if (appKey.isNotEmpty) 'Authorization': 'Bearer $appKey',
        if (appKey.isNotEmpty) 'X-Subi-App-Key': appKey,
      },
      body: jsonEncode({
        'cuentaId': cuenta,
        if (telefono != null && telefono!.isNotEmpty) 'telefono': telefono,
      }),
    );
    final datos = _jsonMapa(respuesta);
    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw ErrorBaneco(
        mensajeDe(datos, 'No se pudo abrir la sesión con el servidor.'),
        codigoHttp: respuesta.statusCode,
      );
    }
    final token = '${datos['token'] ?? ''}';
    if (token.isEmpty) {
      throw ErrorBaneco('El servidor no devolvió un token de sesión.');
    }
    _sesion = token;
    return token;
  }

  Map<String, String> _headers(String token) => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
    'X-Subi-Session': token,
  };

  Future<http.Response> _conSesion(
    Future<http.Response> Function(String token) enviar,
  ) async {
    var token = await _tokenSesion();
    var respuesta = await enviar(token);
    if (respuesta.statusCode == 401) {
      _sesion = null;
      token = await _tokenSesion(forzar: true);
      respuesta = await enviar(token);
    }
    return respuesta;
  }

  void _exigirHttp(
    http.Response respuesta,
    Map<String, dynamic> datos,
    String respaldo,
  ) {
    if (respuesta.statusCode == 401) {
      throw ErrorBaneco(
        mensajeDe(datos, 'La sesión venció. Volvé a intentar.'),
        codigoHttp: 401,
      );
    }
    if (respuesta.statusCode < 200 || respuesta.statusCode >= 300) {
      throw ErrorBaneco(
        mensajeDe(datos, respaldo),
        codigoHttp: respuesta.statusCode,
        responseCode: datos.containsKey('responseCode')
            ? responseCodeDe(datos)
            : null,
      );
    }
    if (datos.containsKey('responseCode') && responseCodeDe(datos) != 0) {
      throw ErrorBaneco(
        mensajeDe(datos, respaldo),
        codigoHttp: respuesta.statusCode,
        responseCode: responseCodeDe(datos),
      );
    }
  }

  @override
  Future<QrGenerado> generarQr({
    required double monto,
    required String descripcion,
  }) async {
    final respuesta = await _conSesion(
      (token) => _cliente.post(
        _uri('/api/qr/generar'),
        headers: _headers(token),
        body: jsonEncode({
          'monto': montoParaBaneco(monto),
          'descripcion': descripcion,
        }),
      ),
    );
    final datos = _jsonMapa(respuesta);
    _exigirHttp(respuesta, datos, 'No se pudo generar el QR.');
    if (datos['qrId'] == null) {
      throw ErrorBaneco(mensajeDe(datos, 'No se pudo generar el QR.'));
    }
    return QrGenerado(
      qrId: '${datos['qrId']}',
      imagenBase64: '${datos['qrImage'] ?? datos['imagenBase64'] ?? ''}',
      transactionId: '${datos['transactionId'] ?? ''}',
      monto: montoParaBaneco(monto).toDouble(),
      vence:
          DateTime.tryParse('${datos['vence']}') ??
          DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<EstadoQr> estadoQr(String qrId) async {
    final respuesta = await _conSesion(
      (token) =>
          _cliente.get(_uri('/api/qr/estado/$qrId'), headers: _headers(token)),
    );
    final datos = _jsonMapa(respuesta);
    _exigirHttp(respuesta, datos, 'No se pudo consultar el QR.');
    if (datos.containsKey('payment')) {
      return _estadoDesdeConsulta(consultaEstadoDesde(datos));
    }
    final consulta = consultaEstadoDesde(datos);
    return EstadoQr(
      codigo: consulta.statusQrCode != 0
          ? consulta.statusQrCode
          : (datos['codigo'] as num?)?.toInt() ?? consulta.statusQrCode,
      banco:
          datos['banco']?.toString() ??
          datos['senderBankCode']?.toString() ??
          consulta.pago?.senderBankCode,
      nombre:
          datos['nombre']?.toString() ??
          datos['senderName']?.toString() ??
          consulta.pago?.senderName,
      monto:
          (datos['monto'] as num?)?.toDouble() ??
          (datos['amount'] as num?)?.toDouble() ??
          consulta.pago?.amount,
      hora:
          datos['hora']?.toString() ??
          datos['paymentTime']?.toString() ??
          consulta.pago?.horaRecibo,
    );
  }

  @override
  Future<void> cancelarQr(String qrId) async {
    final respuesta = await _conSesion(
      (token) => _cliente.delete(
        _uri('/api/qr/cancelar/$qrId'),
        headers: _headers(token),
      ),
    );
    final datos = _jsonMapa(respuesta);
    _exigirHttp(respuesta, datos, 'No se pudo anular el QR.');
  }
}
