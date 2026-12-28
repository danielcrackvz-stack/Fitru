import 'package:kufi_core/kufi_core.dart';
import 'package:test/test.dart';

void main() {
  test('PaymentQR lee senderBankCode, senderName y paymentTime', () {
    final pago = PagoQrBaneco.fromJson({
      'qrId': '21061401016000000006',
      'transactionId': '1236342',
      'paymentDate': '2021-06-14T00:00:00',
      'paymentTime': '17:06:29',
      'currency': 'BOB',
      'amount': 1,
      'senderBankCode': '1016',
      'senderName': 'PEDRO PEREZ',
      'senderDocumentId': '0',
      'senderAccount': '******1913',
      'description': 'Ejemplo generacion de QR',
      'branchCode': 'E0001',
    });
    expect(pago.senderBankCode, '1016');
    expect(pago.senderName, 'PEDRO PEREZ');
    expect(pago.paymentTime, '17:06:29');
    expect(pago.horaRecibo, '2021-06-14 17:06:29');
    expect(pago.amount, 1);
  });

  test('PaymentQR conserva respaldos si el banco manda nombres viejos', () {
    final pago = PagoQrBaneco.fromJson({
      'originBank': 'Banco Union',
      'originName': 'ANA LOPEZ',
      'paymentDate': '2021-06-14T00:00:00',
      'amount': 2.5,
    });
    expect(pago.senderBankCode, 'Banco Union');
    expect(pago.senderName, 'ANA LOPEZ');
    expect(pago.horaRecibo, '2021-06-14T00:00:00');
  });

  test('statusQR usa statusQrCode y el primer pago de la lista', () {
    final consulta = consultaEstadoDesde({
      'statusQrCode': 1,
      'payment': [
        {
          'qrId': '21061401016000000006',
          'paymentTime': '17:06:29',
          'senderBankCode': '1016',
          'senderName': 'PEDRO PEREZ',
          'amount': 1.2,
        },
      ],
      'responseCode': 0,
      'message': '',
    });
    expect(consulta.pagado, isTrue);
    expect(consulta.pago?.senderName, 'PEDRO PEREZ');
    expect(consulta.pago?.senderBankCode, '1016');
    expect(consulta.pago?.paymentTime, '17:06:29');
  });

  test('el estado 9 queda marcado como anulado', () {
    final consulta = consultaEstadoDesde({
      'statusQRCode': 9,
      'responseCode': 0,
      'message': '',
    });
    expect(consulta.anulado, isTrue);
    expect(consulta.statusQrCode, EstadoQrBaneco.anulado);
  });

  test('responseCode distinto de cero muestra el message del banco', () {
    expect(
      () => exigirExitoBaneco({'responseCode': 12, 'message': 'QR vencido'}),
      throwsA(
        isA<ErrorBaneco>().having((e) => e.mensaje, 'mensaje', 'QR vencido'),
      ),
    );
  });

  test('HTTP 401 se trata como sesión vencida', () {
    expect(
      () => exigirExitoBaneco({'message': 'Unauthorized'}, codigoHttp: 401),
      throwsA(isA<ErrorBaneco>().having((e) => e.codigoHttp, 'http', 401)),
    );
  });

  test('amount viaja como decimal de máximo 2 cifras', () {
    expect(montoParaBaneco(1.2), 1.2);
    expect(montoParaBaneco(1.239), 1.24);
    expect(montoParaBaneco(20), 20);
    expect(montosIguales(1.2, 1.20), isTrue);
    expect(montosIguales(1.2, 1.21), isFalse);
  });
}
