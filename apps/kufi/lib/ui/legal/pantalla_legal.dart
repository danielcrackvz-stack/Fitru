import 'package:flutter/material.dart';

import '../widgets.dart';

const textoTerminos =
    '''
1. Subí es la billetera para pagar el pasaje del trufi y del micro en Santa Cruz de la Sierra, en alianza con Banco Económico.

2. El pasaje se confirma en tu teléfono. Un cobro con la misma clave no se descuenta dos veces. La micro cuesta Bs 3,50. El trufi va de Bs 4,50 a Bs 6,00 según el largo de la línea. De 22:00 a 05:00 el trufi suma Bs 1,00.

3. La recarga se hace con el QR de Banco Económico. El dinero acreditado queda en tu saldo de Subí para pagar el pasaje.

4. Podés borrar la cuenta desde el perfil. En este teléfono se eliminan tu nombre, teléfono, carnet y el PIN. El libro contable no se edita: si ya se sincronizó, se anonimiza.

5. Ley 164: NFC y Bluetooth son opcionales y se pueden revocar en los permisos del teléfono.
''';

const textoPrivacidad =
    '''
Responsable: Subí, en Santa Cruz de la Sierra, junto con Banco Económico para la recarga.

Datos: nombre, correo, celular, carnet, PIN (solo como hash con sal en el almacenamiento seguro) y, si aceptás, Bluetooth y NFC.

Para qué: crear la cuenta, recargar, cobrar el pasaje y avisarte del saldo. No vendemos estos datos.

Base: tu consentimiento al registrarte y al activar cada permiso.

Conservación: el PIN vive en el almacenamiento seguro del teléfono. Al borrar la cuenta se elimina de este aparato.

Derechos: podés pedir acceso, corrección o eliminación desde el perfil o escribiendo a hola@subi.app.

La protección de datos personales en Bolivia se interpreta junto con la Constitución y la Ley 164.
''';

class PantallaLegal extends StatelessWidget {
  const PantallaLegal({required this.titulo, required this.cuerpo, super.key});

  final String titulo;
  final String cuerpo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const BotonAtras(), title: Text(titulo)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [Text(cuerpo)],
      ),
    );
  }
}
