enum TipoPasaje { adulto, estudiante, nino, adultoMayor }

extension TipoPasajeTexto on TipoPasaje {
  String get id {
    switch (this) {
      case TipoPasaje.adulto:
        return 'adulto';
      case TipoPasaje.estudiante:
        return 'estudiante';
      case TipoPasaje.nino:
        return 'nino';
      case TipoPasaje.adultoMayor:
        return 'adulto_mayor';
    }
  }

  String get etiqueta {
    switch (this) {
      case TipoPasaje.adulto:
        return 'Adulto';
      case TipoPasaje.estudiante:
        return 'Estudiante';
      case TipoPasaje.nino:
        return 'Niño';
      case TipoPasaje.adultoMayor:
        return 'Adulto mayor';
    }
  }

  static TipoPasaje desdeId(String id) {
    switch (id) {
      case 'estudiante':
        return TipoPasaje.estudiante;
      case 'nino':
      case 'niño':
        return TipoPasaje.nino;
      case 'adulto_mayor':
      case 'adultoMayor':
        return TipoPasaje.adultoMayor;
      default:
        return TipoPasaje.adulto;
    }
  }
}

class Tarifa {
  const Tarifa({required this.tipo, required this.centavos});

  final TipoPasaje tipo;
  final int centavos;

  Map<String, dynamic> toJson() => {'tipo': tipo.id, 'centavos': centavos};

  factory Tarifa.fromJson(Map<String, dynamic> json) {
    return Tarifa(
      tipo: TipoPasajeTexto.desdeId(json['tipo'] as String),
      centavos: (json['centavos'] as num).toInt(),
    );
  }
}

/// Tarifas sacadas del diseño. Están por confirmar con cada asociación.
class TablaTarifas {
  const TablaTarifas({
    required this.tarifas,
    this.nota = 'Montos del diseño, por confirmar con la asociación.',
  });

  final List<Tarifa> tarifas;
  final String nota;

  static const porDefecto = TablaTarifas(
    tarifas: [
      Tarifa(tipo: TipoPasaje.adulto, centavos: 230),
      Tarifa(tipo: TipoPasaje.estudiante, centavos: 100),
      Tarifa(tipo: TipoPasaje.nino, centavos: 100),
      Tarifa(tipo: TipoPasaje.adultoMayor, centavos: 150),
    ],
  );

  int montoDe(TipoPasaje tipo) {
    for (final tarifa in tarifas) {
      if (tarifa.tipo == tipo) return tarifa.centavos;
    }
    throw StateError('No hay tarifa para ${tipo.id}');
  }

  TablaTarifas reemplazar(TipoPasaje tipo, int centavos) {
    if (centavos <= 0) {
      throw ArgumentError('La tarifa tiene que ser mayor que cero.');
    }
    return TablaTarifas(
      nota: nota,
      tarifas: [
        for (final tarifa in tarifas)
          if (tarifa.tipo == tipo)
            Tarifa(tipo: tipo, centavos: centavos)
          else
            tarifa,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'nota': nota,
        'tarifas': tarifas.map((t) => t.toJson()).toList(),
      };

  factory TablaTarifas.fromJson(Map<String, dynamic> json) {
    final lista = (json['tarifas'] as List)
        .map((e) => Tarifa.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    return TablaTarifas(
      tarifas: lista,
      nota: json['nota'] as String? ?? TablaTarifas.porDefecto.nota,
    );
  }
}

/// Micro o trufi según el nombre de la línea.
///
/// El CSV no trae el tipo de vehículo: `tipo_entidad` es Asociación o
/// Cooperativa. «Línea …» y los anillos (1er, 2do, 3er, 4to) son micros.
/// El resto, que empieza por «Trufi», es trufi.
enum TipoLinea { micro, trufi }

TipoLinea tipoDeLinea(String nombre) {
  final limpio = nombre.trim().toLowerCase();
  if (limpio.startsWith('línea') ||
      limpio.startsWith('linea') ||
      limpio.contains('anillo')) {
    return TipoLinea.micro;
  }
  return TipoLinea.trufi;
}

/// Desde las 22:00 inclusive hasta las 05:00 exclusive, en hora local.
bool esHorarioNocturno(DateTime cuando) {
  final hora = cuando.toLocal().hour;
  return hora >= 22 || hora < 5;
}

class TarifaViaje {
  const TarifaViaje({
    required this.centavos,
    required this.tipo,
    required this.recargoNocturno,
  });

  final int centavos;
  final TipoLinea tipo;

  /// 0 de día. 100 en un trufi de noche. El micro no suma recargo.
  final int recargoNocturno;

  bool get esNocturna => recargoNocturno > 0;
}

/// Micro: Bs 3,50. Trufi según el largo del recorrido: menos de 10 km Bs 4,50,
/// menos de 16 km Bs 5,00, menos de 22 km Bs 5,50, y de ahí Bs 6,00.
/// Sin km, el trufi queda en Bs 5,00. De 22:00 a 05:00 el trufi suma Bs 1,00.
TarifaViaje tarifaDeLinea({
  required String nombre,
  required double kilometros,
  required DateTime cuando,
}) {
  final tipo = tipoDeLinea(nombre);
  final base = tipo == TipoLinea.micro ? 350 : _trufiPorKm(kilometros);
  final recargo = tipo == TipoLinea.trufi && esHorarioNocturno(cuando) ? 100 : 0;
  return TarifaViaje(centavos: base + recargo, tipo: tipo, recargoNocturno: recargo);
}

int _trufiPorKm(double kilometros) {
  if (kilometros <= 0) return 500;
  if (kilometros < 10) return 450;
  if (kilometros < 16) return 500;
  if (kilometros < 22) return 550;
  return 600;
}
