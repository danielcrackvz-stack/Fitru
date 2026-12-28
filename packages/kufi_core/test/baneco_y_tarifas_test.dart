import 'dart:convert';
import 'dart:typed_data';

import 'package:kufi_core/kufi_core.dart';
import 'package:test/test.dart';

void main() {
  test('el ejemplo del manual de Baneco descifra a 1234', () {
    const llave = '40A318B299F245C2B697176723088629';
    final cifrado = CifradoBaneco(llave);
    expect(
      cifrado.descifrar('KJAzqjmwjxIOqVo5J3IH0/7fGmNdzuyszrlqexVSeos='),
      '1234',
    );
  });

  test('cifrar 1234 con el IV del manual reproduce el vector', () {
    const llave = '40A318B299F245C2B697176723088629';
    const vector = 'KJAzqjmwjxIOqVo5J3IH0/7fGmNdzuyszrlqexVSeos=';
    final bytes = base64Decode(vector);
    final iv = Uint8List.fromList(bytes.sublist(0, 16));
    expect(CifradoBaneco(llave).cifrar('1234', iv: iv), vector);
  });

  test('cifrar y descifrar vuelve al texto', () {
    final cifrado = CifradoBaneco('40A318B299F245C2B697176723088629');
    final ida = cifrado.cifrar('texto-de-prueba', iv: ivFijoParaPruebas());
    expect(cifrado.descifrar(ida), 'texto-de-prueba');
  });

  test('la tarifa distingue micro, trufi por km y la noche', () {
    final dia = DateTime(2026, 11, 22, 12);
    final noche = DateTime(2026, 11, 22, 22);
    final madrugada = DateTime(2026, 11, 23, 4, 59);
    final manana = DateTime(2026, 11, 23, 5);
    expect(tipoDeLinea('Línea 15 Amarillo (U)'), TipoLinea.micro);
    expect(tipoDeLinea('1er Anillo Blanco (ATL)'), TipoLinea.micro);
    expect(tipoDeLinea('Trufi Los Piyos Blanco'), TipoLinea.trufi);
    expect(
      tarifaDeLinea(
        nombre: '2do Anillo',
        kilometros: 11,
        cuando: noche,
      ).centavos,
      350,
    );
    expect(
      tarifaDeLinea(nombre: 'Trufi corto', kilometros: 8, cuando: dia).centavos,
      450,
    );
    expect(
      tarifaDeLinea(
        nombre: 'Trufi medio',
        kilometros: 15.86,
        cuando: dia,
      ).centavos,
      500,
    );
    expect(
      tarifaDeLinea(
        nombre: 'Trufi largo',
        kilometros: 18,
        cuando: dia,
      ).centavos,
      550,
    );
    expect(
      tarifaDeLinea(
        nombre: 'Trufi muy largo',
        kilometros: 30,
        cuando: dia,
      ).centavos,
      600,
    );
    final nocturna = tarifaDeLinea(
      nombre: 'Trufi Los Piyos Blanco',
      kilometros: 16.45,
      cuando: noche,
    );
    expect(nocturna.centavos, 650);
    expect(nocturna.esNocturna, isTrue);
    expect(
      tarifaDeLinea(
        nombre: 'Trufi Los Piyos Blanco',
        kilometros: 16.45,
        cuando: madrugada,
      ).esNocturna,
      isTrue,
    );
    expect(
      tarifaDeLinea(
        nombre: 'Trufi Los Piyos Blanco',
        kilometros: 16.45,
        cuando: manana,
      ).esNocturna,
      isFalse,
    );
  });

  test('el libro de QR no acredita dos veces la misma clave', () {
    final libro = LibroAcreditaciones();
    expect(libro.acreditar('qr-1'), isTrue);
    expect(libro.acreditar('qr-1'), isFalse);
    expect(libro.acreditar('  '), isFalse);
    expect(libro.acreditar('qr-2'), isTrue);
  });
}
