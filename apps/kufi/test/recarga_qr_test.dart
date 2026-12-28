import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kufi/alcance.dart';
import 'package:kufi/estado/estado_kufi.dart';
import 'package:kufi/servicios/pasarela_banco.dart';
import 'package:kufi/tema.dart';
import 'package:kufi/ui/pasajero/pantalla_recarga_banco.dart';

class _PasarelaFalsa implements PasarelaBanco {
  _PasarelaFalsa(this.estado);

  EstadoQr estado;
  var consultas = 0;

  @override
  Future<void> cancelarQr(String qrId) async {}

  @override
  Future<EstadoQr> estadoQr(String qrId) async {
    consultas += 1;
    return estado;
  }

  @override
  Future<QrGenerado> generarQr({
    required double monto,
    required String descripcion,
  }) async {
    return QrGenerado(
      qrId: 'qr-ui',
      imagenBase64: '',
      transactionId: 'SUBI-UI',
      monto: monto,
      vence: DateTime.now().add(const Duration(minutes: 15)),
    );
  }
}

void main() {
  testWidgets('el estado 9 detiene el QR y avisa que fue anulado', (
    tester,
  ) async {
    final estado = EstadoKufi.paraPruebas(onboardingListo: true);
    await estado.entrar('1234');
    final pasarela = _PasarelaFalsa(const EstadoQr(codigo: 9));
    await tester.pumpWidget(
      MaterialApp(
        theme: temaKufi(),
        home: KufiScope(
          estado: estado,
          child: PantallaRecarga(pasarela: pasarela),
        ),
      ),
    );
    await tester.tap(find.text('Generar QR'));
    await tester.pump();
    await tester.pump();
    expect(find.text('El QR fue anulado.'), findsOneWidget);
    expect(find.text('QR anulado', skipOffstage: false), findsOneWidget);
    expect(pasarela.consultas, 1);
  });
}
