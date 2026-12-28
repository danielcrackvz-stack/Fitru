import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kufi/servicios/pasarela_banco.dart';
import 'package:kufi_core/kufi_core.dart';

void main() {
  test('generateQR manda amount numérico y lee el QR', () async {
    late Map<String, dynamic> cuerpo;
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/authenticate')) {
        return http.Response(
          jsonEncode({'token': 'jwt-1', 'responseCode': 0, 'message': ''}),
          200,
        );
      }
      cuerpo = jsonDecode(pedido.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'qrId': 'qr-1',
          'qrImage': 'abc',
          'responseCode': 0,
          'message': '',
        }),
        200,
      );
    });
    final pasarela = PasarelaSandboxDirecta(
      base: 'https://banco.test/ApiGateway/',
      usuario: 'user',
      password: 'pass',
      llave: '40A318B299F245C2B697176723088629',
      cuenta: '123456',
      cliente: cliente,
    );
    final qr = await pasarela.generarQr(monto: 20, descripcion: 'Recarga Subí');
    expect(qr.qrId, 'qr-1');
    expect(cuerpo['amount'], 20);
    expect(cuerpo['amount'], isA<num>());
    expect(cuerpo['amount'], isNot(isA<String>()));
  });

  test('statusQR usa senderBankCode, senderName y paymentTime', () async {
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/authenticate')) {
        return http.Response(
          jsonEncode({'token': 'jwt-1', 'responseCode': 0, 'message': ''}),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'statusQrCode': 1,
          'payment': [
            {
              'senderBankCode': '1016',
              'senderName': 'PEDRO PEREZ',
              'paymentDate': '2021-06-14T00:00:00',
              'paymentTime': '17:06:29',
              'amount': 1.2,
            },
          ],
          'responseCode': 0,
          'message': '',
        }),
        200,
      );
    });
    final pasarela = PasarelaSandboxDirecta(
      base: 'https://banco.test/ApiGateway/',
      usuario: 'user',
      password: 'pass',
      llave: '40A318B299F245C2B697176723088629',
      cuenta: '123456',
      cliente: cliente,
    );
    final estado = await pasarela.estadoQr('qr-1');
    expect(estado.pagado, isTrue);
    expect(estado.banco, '1016');
    expect(estado.nombre, 'PEDRO PEREZ');
    expect(estado.hora, '2021-06-14 17:06:29');
    expect(estado.monto, 1.2);
  });

  test('el estado 9 se informa como anulado', () async {
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/authenticate')) {
        return http.Response(
          jsonEncode({'token': 'jwt-1', 'responseCode': 0, 'message': ''}),
          200,
        );
      }
      return http.Response(
        jsonEncode({'statusQrCode': 9, 'responseCode': 0, 'message': ''}),
        200,
      );
    });
    final pasarela = PasarelaSandboxDirecta(
      base: 'https://banco.test/ApiGateway/',
      usuario: 'user',
      password: 'pass',
      llave: '40A318B299F245C2B697176723088629',
      cuenta: '123456',
      cliente: cliente,
    );
    final estado = await pasarela.estadoQr('qr-1');
    expect(estado.anulado, isTrue);
  });

  test('responseCode distinto de cero muestra el message del banco', () async {
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/authenticate')) {
        return http.Response(
          jsonEncode({'token': 'jwt-1', 'responseCode': 0, 'message': ''}),
          200,
        );
      }
      return http.Response(
        jsonEncode({'responseCode': 7, 'message': 'Cuenta inválida'}),
        200,
      );
    });
    final pasarela = PasarelaSandboxDirecta(
      base: 'https://banco.test/ApiGateway/',
      usuario: 'user',
      password: 'pass',
      llave: '40A318B299F245C2B697176723088629',
      cuenta: '123456',
      cliente: cliente,
    );
    expect(
      () => pasarela.generarQr(monto: 10, descripcion: 'x'),
      throwsA(
        isA<ErrorBaneco>().having(
          (e) => e.mensaje,
          'mensaje',
          'Cuenta inválida',
        ),
      ),
    );
  });

  test('un 401 reautentica y reintenta una vez', () async {
    var autenticaciones = 0;
    var consultas = 0;
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/authenticate')) {
        autenticaciones += 1;
        return http.Response(
          jsonEncode({
            'token': 'jwt-$autenticaciones',
            'responseCode': 0,
            'message': '',
          }),
          200,
        );
      }
      consultas += 1;
      if (consultas == 1) {
        expect(pedido.headers['Authorization'], 'Bearer jwt-1');
        return http.Response('{"message":"expired"}', 401);
      }
      expect(pedido.headers['Authorization'], 'Bearer jwt-2');
      return http.Response(
        jsonEncode({'statusQrCode': 0, 'responseCode': 0, 'message': ''}),
        200,
      );
    });
    final pasarela = PasarelaSandboxDirecta(
      base: 'https://banco.test/ApiGateway/',
      usuario: 'user',
      password: 'pass',
      llave: '40A318B299F245C2B697176723088629',
      cuenta: '123456',
      cliente: cliente,
    );
    final estado = await pasarela.estadoQr('qr-1');
    expect(estado.pendiente, isTrue);
    expect(autenticaciones, 2);
    expect(consultas, 2);
  });

  test('el backend manda bearer y no envía cuentaId en el cuerpo', () async {
    late http.Request generar;
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/api/auth/sesion')) {
        expect(pedido.headers['Authorization'], 'Bearer app-key');
        return http.Response(jsonEncode({'token': 'sesion-1'}), 200);
      }
      generar = pedido;
      return http.Response(
        jsonEncode({
          'qrId': 'qr-9',
          'qrImage': 'img',
          'transactionId': 'SUBI1',
          'vence': '2026-12-28T12:00:00.000',
        }),
        200,
      );
    });
    final pasarela = PasarelaBackend(
      'https://subi.example',
      cliente: cliente,
      cuentaId: 'pasajero-demo',
      telefono: '70123445',
      appKey: 'app-key',
    );
    final qr = await pasarela.generarQr(
      monto: 15.5,
      descripcion: 'Recarga Subí',
    );
    expect(qr.qrId, 'qr-9');
    expect(generar.headers['Authorization'], 'Bearer sesion-1');
    expect(generar.headers['X-Subi-Session'], 'sesion-1');
    final cuerpo = jsonDecode(generar.body) as Map<String, dynamic>;
    expect(cuerpo.containsKey('cuentaId'), isFalse);
    expect(cuerpo['monto'], 15.5);
  });

  test('el backend reabre la sesión si el QR responde 401', () async {
    var sesiones = 0;
    var intentos = 0;
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/api/auth/sesion')) {
        sesiones += 1;
        return http.Response(jsonEncode({'token': 'sesion-$sesiones'}), 200);
      }
      intentos += 1;
      if (intentos == 1) return http.Response('{"message":"vencida"}', 401);
      expect(pedido.headers['Authorization'], 'Bearer sesion-2');
      return http.Response(
        jsonEncode({
          'statusQrCode': 1,
          'senderBankCode': '1016',
          'senderName': 'PEDRO PEREZ',
          'paymentTime': '10:00:00',
          'amount': 10,
        }),
        200,
      );
    });
    final pasarela = PasarelaBackend(
      'https://subi.example',
      cliente: cliente,
      cuentaId: 'pasajero-demo',
      appKey: 'app-key',
    );
    final estado = await pasarela.estadoQr('qr-1');
    expect(estado.pagado, isTrue);
    expect(estado.nombre, 'PEDRO PEREZ');
    expect(sesiones, 2);
  });

  test('cancelar del backend usa DELETE /api/qr/cancelar/:qrId', () async {
    late http.Request cancelar;
    final cliente = MockClient((pedido) async {
      if (pedido.url.path.endsWith('/api/auth/sesion')) {
        return http.Response(jsonEncode({'token': 'sesion-1'}), 200);
      }
      cancelar = pedido;
      return http.Response(jsonEncode({'ok': true, 'responseCode': 0}), 200);
    });
    final pasarela = PasarelaBackend(
      'https://subi.example',
      cliente: cliente,
      cuentaId: 'pasajero-demo',
      appKey: 'app-key',
    );
    await pasarela.cancelarQr('qr-77');
    expect(cancelar.method, 'DELETE');
    expect(cancelar.url.path, '/api/qr/cancelar/qr-77');
  });
}
