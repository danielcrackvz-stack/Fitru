import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart';

/// AES-256-CBC como lo pide el API Market de Baneco.
///
/// La llave son 32 caracteres ASCII, sin pasarlos por hex. El IV de 16 bytes
/// va al frente del ciphertext. El relleno es PKCS7. El resultado es base64.
class CifradoBaneco {
  CifradoBaneco(String llaveAscii) : _llave = Key.fromUtf8(llaveAscii) {
    if (llaveAscii.length != 32) {
      throw ArgumentError('La llave AES tiene que tener 32 caracteres.');
    }
  }

  final Key _llave;

  String cifrar(String texto, {Uint8List? iv}) {
    final vector = iv == null ? IV.fromSecureRandom(16) : IV(iv);
    final cifrado = Encrypter(AES(_llave, mode: AESMode.cbc, padding: 'PKCS7'));
    final cuerpo = cifrado.encrypt(texto, iv: vector).bytes;
    return base64Encode(Uint8List.fromList([...vector.bytes, ...cuerpo]));
  }

  String descifrar(String base64) {
    final bytes = base64Decode(base64);
    if (bytes.length < 17) {
      throw FormatException('El texto cifrado es demasiado corto.');
    }
    final vector = IV(Uint8List.fromList(bytes.sublist(0, 16)));
    final cuerpo = Encrypted(Uint8List.fromList(bytes.sublist(16)));
    final cifrado = Encrypter(AES(_llave, mode: AESMode.cbc, padding: 'PKCS7'));
    return cifrado.decrypt(cuerpo, iv: vector);
  }
}

/// Libro de acreditaciones por QR. La misma clave no suma dos veces.
class LibroAcreditaciones {
  final Set<String> _aplicadas = {};

  bool get estaVacio => _aplicadas.isEmpty;

  /// Devuelve true solo la primera vez que se acredita [clave].
  bool acreditar(String clave) {
    final limpia = clave.trim();
    if (limpia.isEmpty) return false;
    return _aplicadas.add(limpia);
  }
}

Uint8List ivFijoParaPruebas() {
  final random = Random(7);
  return Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
}
