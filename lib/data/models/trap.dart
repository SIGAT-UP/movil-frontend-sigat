/// Trampa Jackson ubicada en un lote.
class Trap {
  const Trap({
    required this.id,
    required this.icaCode,
    required this.label,
    required this.lotId,
    required this.type,
    required this.lat,
    required this.lng,
    this.gridCell,
    this.lastReadingDate,
    this.lastCaptures,
    this.active = true,
    this.attractant,
  });

  final String id;
  final String icaCode; // 54518-602-5 (BD: tram_codigo, el que trae el QR)
  final String label; // ICA-005 (nombre corto)
  final String lotId;
  final String type; // Jackson (impar) o McPhail (par)
  final double lat;
  final double lng;
  final String? gridCell; // C3
  final DateTime? lastReadingDate;
  final int? lastCaptures;
  final bool active;
  final String? attractant;

  factory Trap.fromJson(Map<String, dynamic> j) => Trap(
        id: j['id'].toString(),
        icaCode: j['ica_code'] as String,
        label: j['label'] as String,
        lotId: j['lot_id'].toString(),
        type: j['type'] as String? ?? 'Jackson',
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        gridCell: j['grid_cell'] as String?,
        lastReadingDate: j['last_reading_date'] == null
            ? null
            : DateTime.parse(j['last_reading_date'] as String),
        lastCaptures: j['last_captures'] as int?,
        active: j['active'] as bool? ?? true,
        attractant: j['attractant'] as String?,
      );
}

/// Resultado de buscar una trampa por código (QR o manual) con sus validaciones.
/// Construye una Trap desde una fila de `v_trampa_app` (lo que devuelve `GET /traps`).
/// `tram_codigo` es el código oficial (`54518-602-5`); la etiqueta corta se deriva del número.
Trap trapFromApi(Map<String, dynamic> j) {
  final codigo = j['tram_codigo'].toString();
  final numero = codigo.split('-').last.padLeft(3, '0');
  return Trap(
    id: j['tram_id'].toString(),
    icaCode: codigo,
    label: 'ICA-$numero',
    lotId: j['lote_id'].toString(),
    type: j['tipo'] as String? ?? 'Jackson',
    lat: (j['latitud'] as num).toDouble(),
    lng: (j['longitud'] as num).toDouble(),
    gridCell: j['celda'] as String?,
    lastReadingDate: j['ultima_lectura'] == null
        ? null
        : DateTime.parse(j['ultima_lectura'] as String),
    lastCaptures: (j['ultima_lectura_especimenes'] as num?)?.toInt(),
    active: (j['estado'] as String? ?? 'activo') == 'activo',
    attractant: j['atrayente'] as String?,
  );
}

class TrapLookup {
  const TrapLookup({
    required this.trap,
    required this.belongsToActiveLot,
    required this.insideLot,
    required this.inCatalog,
  });

  final Trap trap;
  final bool belongsToActiveLot;

  /// Ubicación del dispositivo dentro del lote (GPS). null = no verificado.
  final bool? insideLot;
  final bool inCatalog;

  bool get allValid => belongsToActiveLot && (insideLot ?? false) && inCatalog;
}

/// Estado de cada trampa durante la visita del lote.
enum TrapVisitState { pendiente, registrada, justificada }

/// Opción de un catálogo o de un técnico para los formularios de trampa.
class TrapChoice {
  const TrapChoice({required this.id, required this.label, this.active = true});

  final int id;
  final String label;
  final bool active;

  factory TrapChoice.fromJson(Map<String, dynamic> j) => TrapChoice(
        id: (j['id'] as num).toInt(),
        label: (j['descripcion'] as String? ?? '').trim(),
        active: j['activo'] as bool? ?? true,
      );
}

class TrapOptions {
  const TrapOptions({
    required this.tipos,
    required this.atrayentes,
    required this.estados,
    required this.vigencias,
    required this.tecnicos,
    this.tecnicoPredioId,
  });

  final List<TrapChoice> tipos;
  final List<TrapChoice> atrayentes;
  final List<TrapChoice> estados;
  final List<TrapChoice> vigencias;
  final List<TrapChoice> tecnicos;
  final int? tecnicoPredioId;

  factory TrapOptions.fromJson(Map<String, dynamic> j) {
    List<TrapChoice> lista(String clave) => [
          for (final x in (j[clave] as List? ?? const []))
            if (x is Map<String, dynamic>) TrapChoice.fromJson(x),
        ];
    return TrapOptions(
      tipos: lista('tipos'),
      atrayentes: lista('atrayentes'),
      estados: lista('estados'),
      vigencias: lista('vigencias'),
      tecnicos: lista('tecnicos'),
      tecnicoPredioId: (j['tecnico_predio_id'] as num?)?.toInt(),
    );
  }
}

String _fechaApi(DateTime fecha) =>
    '${fecha.year.toString().padLeft(4, '0')}-${fecha.month.toString().padLeft(2, '0')}-${fecha.day.toString().padLeft(2, '0')}';

class TrapLocationInput {
  const TrapLocationInput({
    required this.lotId,
    required this.date,
    required this.vigilanceId,
    required this.technicianId,
    required this.lat,
    required this.lng,
    this.reference,
  });

  final String lotId;
  final DateTime date;
  final int vigilanceId;
  final int technicianId;
  final double lat;
  final double lng;
  final String? reference;

  Map<String, dynamic> toJson() => {
        'lote_id': int.parse(lotId),
        'ubic_fecha': _fechaApi(date),
        'vigi_id': vigilanceId,
        'tecn_id': technicianId,
        'ubic_lat': double.parse(lat.toStringAsFixed(5)),
        'ubic_long': double.parse(lng.toStringAsFixed(5)),
        if (reference != null && reference!.trim().isNotEmpty)
          'ubic_referencia': reference!.trim(),
      };
}

class TrapCreateInput {
  const TrapCreateInput({
    required this.code,
    required this.typeId,
    required this.attractantId,
    required this.location,
  });

  final String code;
  final int typeId;
  final int attractantId;
  final TrapLocationInput location;

  Map<String, dynamic> toJson() => {
        'tram_codigo': code.trim(),
        'tipt_id': typeId,
        'atra_id': attractantId,
        'ubicacion': location.toJson(),
      };
}

class TrapUpdateInput {
  const TrapUpdateInput({this.attractantId, this.stateId, this.technicianId});

  final int? attractantId;
  final int? stateId;
  final int? technicianId;

  Map<String, dynamic> toJson() => {
        if (attractantId != null) 'atra_id': attractantId,
        if (stateId != null) 'esta_id': stateId,
        if (technicianId != null) 'tecn_id_estado': technicianId,
      };
}
