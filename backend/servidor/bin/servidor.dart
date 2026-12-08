import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:kufi_core/kufi_core.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

/// Servidor mínimo. Las llaves salen del entorno, nunca del código.
///
/// BANECO_BASE_URL, BANECO_USER, BANECO_PASSWORD, BANECO_AES_KEY,
/// BANECO_CUENTA_ABONO.
Future<void> main() async {
  final puerto = int.parse(Platform.environment['PORT'] ?? '8088');
  final baneco = ClienteBaneco.desdeEntorno();
  final libro = LibroAcreditaciones();
  final router = Router()
    ..post('/api/qr/generar', (Request request) async {
      final cuerpo = jsonDecode(await request.readAsString()) as Map;
      final monto = (cuerpo['monto'] as num).toDouble();
      final qr = await baneco.generar(monto, '${cuerpo['descripcion'] ?? 'Recarga Subí'}');
      return Response.ok(jsonEncode(qr), headers: {'content-type': 'application/json'});
    })
    ..get('/api/qr/estado/<qrId>', (Request request, String qrId) async {
      final estado = await baneco.estado(qrId);
      if (estado['statusQrCode'] == 1) libro.acreditar(qrId);
      return Response.ok(jsonEncode(estado), headers: {'content-type': 'application/json'});
    })
    ..post('/api/qr/cancelar', (Request request) async {
      final cuerpo = jsonDecode(await request.readAsString()) as Map;
      await baneco.cancelar('${cuerpo['qrId']}');
      return Response.ok(jsonEncode({'ok': true}), headers: {'content-type': 'application/json'});
    })
    ..post('/api/qrsimple/notifyPaymentQR', (Request request) async {
      final cuerpo = jsonDecode(await request.readAsString()) as Map;
      final pago = cuerpo['payment'];
      final qrId = pago is Map ? '${pago['qrId'] ?? pago['id'] ?? ''}' : '';
      libro.acreditar(qrId);
      return Response.ok(
        jsonEncode({'responseCode': 0, 'message': ''}),
        headers: {'content-type': 'application/json'},
      );
    })
    ..post('/api/retiro', (Request request) async {
      final cuerpo = jsonDecode(await request.readAsString()) as Map;
      final id = await baneco.subirPlanilla(cuerpo);
      return Response.ok(jsonEncode({'id': id}), headers: {'content-type': 'application/json'});
    })
    ..post('/api/notifyStatus', (Request request) async {
      return Response.ok(
        jsonEncode({'responseCode': 0, 'message': ''}),
        headers: {'content-type': 'application/json'},
      );
    });
  final handler = const Pipeline().addMiddleware(logRequests()).addHandler(router.call);
  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, puerto);
  stdout.writeln('Subí escucha en ${server.address.host}:${server.port}');
}

class ClienteBaneco {
  ClienteBaneco({
    required this.base,
    required this.usuario,
    required this.password,
    required this.cuenta,
    required this.cifrado,
  });

  factory ClienteBaneco.desdeEntorno() {
    final llave = Platform.environment['BANECO_AES_KEY'] ?? '';
    return ClienteBaneco(
      base: Platform.environment['BANECO_BASE_URL'] ?? 'https://apimktdesa.baneco.com.bo/ApiGateway/',
      usuario: Platform.environment['BANECO_USER'] ?? '',
      password: Platform.environment['BANECO_PASSWORD'] ?? '',
      cuenta: Platform.environment['BANECO_CUENTA_ABONO'] ?? '',
      cifrado: CifradoBaneco(llave.isEmpty ? '00000000000000000000000000000000' : llave),
    );
  }

  final String base;
  final String usuario;
  final String password;
  final String cuenta;
  final CifradoBaneco cifrado;
  String? token;
  DateTime? vence;

  Uri uri(String camino) => Uri.parse('${base.endsWith('/') ? base : '$base/'}$camino');

  Future<String> autenticar() async {
    final actual = token;
    if (actual != null && vence != null && DateTime.now().isBefore(vence!)) return actual;
    final respuesta = await http.post(
      uri('api/authentication/authenticate'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'userName': usuario, 'password': cifrado.cifrar(password)}),
    );
    final datos = jsonDecode(respuesta.body) as Map;
    token = '${datos['token']}';
    vence = DateTime.now().add(const Duration(minutes: 25));
    return token!;
  }

  Future<Map<String, Object?>> generar(double monto, String descripcion) async {
    final jwt = await autenticar();
    final id = 'SUBI${DateTime.now().millisecondsSinceEpoch}';
    final transactionId = id.length > 30 ? id.substring(0, 30) : id;
    final venceQr = DateTime.now().add(const Duration(minutes: 15));
    final respuesta = await http.post(
      uri('api/qrsimple/generateQR'),
      headers: {'content-type': 'application/json', 'authorization': 'Bearer $jwt'},
      body: jsonEncode({
        'transactionId': transactionId,
        'accountCredit': cifrado.cifrar(cuenta),
        'currency': 'BOB',
        'amount': monto.toStringAsFixed(2),
        'description': descripcion,
        'dueDate':
            '${venceQr.year}-${venceQr.month.toString().padLeft(2, '0')}-${venceQr.day.toString().padLeft(2, '0')}',
        'singleUse': true,
        'modifyAmount': false,
      }),
    );
    final datos = jsonDecode(respuesta.body) as Map;
    return {
      'qrId': datos['qrId'],
      'qrImage': datos['qrImage'],
      'transactionId': transactionId,
      'vence': venceQr.toIso8601String(),
    };
  }

  Future<Map<String, Object?>> estado(String qrId) async {
    final jwt = await autenticar();
    final respuesta = await http.get(
      uri('api/qrsimple/v2/statusQR/$qrId'),
      headers: {'authorization': 'Bearer $jwt'},
    );
    final datos = jsonDecode(respuesta.body) as Map;
    return {
      'statusQrCode': datos['statusQrCode'] ?? 0,
      'banco': datos['payment'] is List && (datos['payment'] as List).isNotEmpty
          ? (datos['payment'] as List).first['originBank']
          : null,
    };
  }

  Future<void> cancelar(String qrId) async {
    final jwt = await autenticar();
    await http.delete(
      uri('api/qrsimple/cancelQR'),
      headers: {'content-type': 'application/json', 'authorization': 'Bearer $jwt'},
      body: jsonEncode({'qrId': qrId}),
    );
  }

  Future<String> subirPlanilla(Map cuerpo) async {
    final jwt = await autenticar();
    final respuesta = await http.post(
      uri('api/batchPayment/upload'),
      headers: {'content-type': 'application/json', 'authorization': 'Bearer $jwt'},
      body: jsonEncode({
        'type': 'PROVIDERS',
        'paymentList': [
          {
            'accountCode': cuerpo['cuenta'],
            'accountTypeCode': cuerpo['tipo'] ?? 'CCAD',
            'bankCode': cuerpo['banco'],
            'beneficiaryName': cuerpo['titular'],
            'amount': cuerpo['monto'],
            'AMLData': cuerpo['aml'] ?? {},
          },
        ],
      }),
    );
    return respuesta.body;
  }
}
