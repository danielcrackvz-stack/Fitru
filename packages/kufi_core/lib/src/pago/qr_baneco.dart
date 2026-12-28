/// Contrato del API Market de Banco Económico para QR Simple (Pago Simple).
///
/// Los nombres siguen la especificación v1.3.0: `senderBankCode`,
/// `senderName`, `paymentTime`, `statusQrCode` y `responseCode`.
library;

/// 0 = pendiente, 1 = pagado, 9 = anulado.
class EstadoQrBaneco {
  static const pendiente = 0;
  static const pagado = 1;
  static const anulado = 9;
}

class ErrorBaneco implements Exception {
  ErrorBaneco(this.mensaje, {this.codigoHttp, this.responseCode});

  final String mensaje;
  final int? codigoHttp;
  final int? responseCode;

  @override
  String toString() => mensaje;
}

class PagoQrBaneco {
  const PagoQrBaneco({
    this.qrId,
    this.transactionId,
    this.paymentDate,
    this.paymentTime,
    this.currency,
    this.amount,
    this.senderBankCode,
    this.senderName,
    this.senderDocumentId,
    this.senderAccount,
    this.description,
    this.branchCode,
  });

  final String? qrId;
  final String? transactionId;
  final String? paymentDate;
  final String? paymentTime;
  final String? currency;
  final double? amount;
  final String? senderBankCode;
  final String? senderName;
  final String? senderDocumentId;
  final String? senderAccount;
  final String? description;
  final String? branchCode;

  /// Hora del recibo: `paymentTime` del spec, con la fecha si viene.
  String? get horaRecibo {
    final hora = paymentTime?.trim();
    final fecha = paymentDate?.trim();
    if (hora != null && hora.isNotEmpty && fecha != null && fecha.isNotEmpty) {
      final soloFecha = fecha.contains('T') ? fecha.split('T').first : fecha;
      return '$soloFecha $hora';
    }
    if (hora != null && hora.isNotEmpty) return hora;
    if (fecha != null && fecha.isNotEmpty) return fecha;
    return null;
  }

  factory PagoQrBaneco.fromJson(Map<dynamic, dynamic> json) {
    return PagoQrBaneco(
      qrId: _texto(json['qrId']),
      transactionId: _texto(json['transactionId']),
      paymentDate: _texto(json['paymentDate']) ?? _texto(json['date']),
      paymentTime: _texto(json['paymentTime']),
      currency: _texto(json['currency']),
      amount: _decimal(json['amount']),
      senderBankCode:
          _texto(json['senderBankCode']) ??
          _texto(json['originBank']) ??
          _texto(json['bankName']),
      senderName:
          _texto(json['senderName']) ??
          _texto(json['originName']) ??
          _texto(json['clientName']),
      senderDocumentId: _texto(json['senderDocumentId']),
      senderAccount: _texto(json['senderAccount']),
      description: _texto(json['description']),
      branchCode: _texto(json['branchCode']),
    );
  }
}

class ConsultaEstadoQr {
  const ConsultaEstadoQr({
    required this.statusQrCode,
    this.pago,
    this.responseCode = 0,
    this.message = '',
  });

  final int statusQrCode;
  final PagoQrBaneco? pago;
  final int responseCode;
  final String message;

  bool get pagado => statusQrCode == EstadoQrBaneco.pagado;
  bool get anulado => statusQrCode == EstadoQrBaneco.anulado;
  bool get pendiente => statusQrCode == EstadoQrBaneco.pendiente;
}

/// Importe JSON numérico con máximo 2 decimales, como pide el banco.
num montoParaBaneco(num monto) {
  return (monto * 100).round() / 100;
}

bool montosIguales(num a, num b) => (a * 100).round() == (b * 100).round();

int responseCodeDe(Map<dynamic, dynamic> json) {
  final valor = json['responseCode'];
  if (valor is num) return valor.toInt();
  return int.tryParse('$valor') ?? -1;
}

String mensajeDe(
  Map<dynamic, dynamic> json, [
  String respaldo = 'El banco rechazó la operación.',
]) {
  final mensaje = _texto(json['message']);
  if (mensaje != null && mensaje.isNotEmpty) return mensaje;
  return respaldo;
}

void exigirExitoBaneco(
  Map<dynamic, dynamic> json, {
  int? codigoHttp,
  String respaldo = 'El banco rechazó la operación.',
}) {
  if (codigoHttp != null && codigoHttp == 401) {
    throw ErrorBaneco(
      mensajeDe(json, 'La sesión con el banco venció.'),
      codigoHttp: codigoHttp,
      responseCode: json.containsKey('responseCode')
          ? responseCodeDe(json)
          : null,
    );
  }
  if (codigoHttp != null && (codigoHttp < 200 || codigoHttp >= 300)) {
    throw ErrorBaneco(
      mensajeDe(json, 'El banco respondió HTTP $codigoHttp.'),
      codigoHttp: codigoHttp,
      responseCode: json.containsKey('responseCode')
          ? responseCodeDe(json)
          : null,
    );
  }
  if (!json.containsKey('responseCode')) return;
  final codigo = responseCodeDe(json);
  if (codigo != 0) {
    throw ErrorBaneco(
      mensajeDe(json, respaldo),
      codigoHttp: codigoHttp,
      responseCode: codigo,
    );
  }
}

PagoQrBaneco? pagoDesde(dynamic payment) {
  if (payment is Map) return PagoQrBaneco.fromJson(payment);
  if (payment is List && payment.isNotEmpty && payment.first is Map) {
    return PagoQrBaneco.fromJson(payment.first as Map);
  }
  return null;
}

ConsultaEstadoQr consultaEstadoDesde(Map<dynamic, dynamic> json) {
  final codigo =
      _entero(json['statusQrCode']) ??
      _entero(json['statusQRCode']) ??
      EstadoQrBaneco.pendiente;
  return ConsultaEstadoQr(
    statusQrCode: codigo,
    pago: pagoDesde(json['payment']),
    responseCode: json.containsKey('responseCode') ? responseCodeDe(json) : 0,
    message: _texto(json['message']) ?? '',
  );
}

String? _texto(dynamic valor) {
  if (valor == null) return null;
  final texto = '$valor'.trim();
  return texto.isEmpty ? null : texto;
}

int? _entero(dynamic valor) {
  if (valor is num) return valor.toInt();
  return int.tryParse('$valor');
}

double? _decimal(dynamic valor) {
  if (valor is num) return valor.toDouble();
  return double.tryParse('$valor');
}
