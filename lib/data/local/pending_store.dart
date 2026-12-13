import 'dart:convert';

import '../../core/utils/canonical_json.dart';
import 'offline_database.dart';

/// Qué tipo de registro quedó guardado en el teléfono esperando al servidor.
/// Cada uno corresponde a una entidad de `POST /sincronizacion/lotes` (`EntidadSync`).
enum PendingKind {
  lectura('lectura_trampa', 'Lectura de trampa'),
  justificacion('lectura_trampa', 'Trampa no leída'),

  visitaCampo('visita', 'Visita de campo'),

  visita('visita', 'Historial de visita'),
  resultadoLote('planificacion_lote', 'Resultado de actividad'),
  aplicacion('aplicacion_fitosanitaria', 'Aplicación fitosanitaria'),
  cosecha('cosecha', 'Cosecha');

  const PendingKind(this.entity, this.label);

  /// Nombre de la entidad en el contrato de sincronización del backend.
  final String entity;
  final String label;

  static PendingKind fromName(String v) => PendingKind.values
      .firstWhere((k) => k.name == v, orElse: () => PendingKind.lectura);
}

/// Exact request committed before contacting the server. A crash at any point
/// after this write leaves the outcome unknown, not a new draft.
class PendingAttempt {
  const PendingAttempt(this.deviceId, this.operation, this.revision);

  final String deviceId;
  final Map<String, dynamic> operation;
  final String? revision;

  Map<String, dynamic> toJson() => {
        'device_id': deviceId,
        'operation': operation,
        'revision': revision,
      };

  factory PendingAttempt.fromJson(Map<String, dynamic> json) => PendingAttempt(
        json['device_id'] as String,
        Map<String, dynamic>.from(json['operation'] as Map),
        json['revision'] as String?,
      );
}

/// Registro capturado en el teléfono y TODAVÍA NO CONFIRMADO por el servidor.
///
/// Nunca se marca como enviado sin una respuesta del backend: mientras exista aquí,
/// la app lo muestra como «Guardado en este teléfono · pendiente de enviar».
class PendingRecord {
  const PendingRecord({
    required this.id,
    required this.ownerId,
    required this.kind,
    required this.label,
    required this.observedAt,
    required this.payload,
    this.lotId,
    this.lastError,
    this.lastAttemptAt,
    this.attempt,
    this.rejected = false,
    String? revision,
  }) : _revision = revision;

  PendingRecord._copia(
    PendingRecord original, {
    required String? revision,
    required this.lastError,
    required this.lastAttemptAt,
    required this.attempt,
    required this.rejected,
  })  : id = original.id,
        ownerId = original.ownerId,
        kind = original.kind,
        label = original.label,
        observedAt = original.observedAt,
        payload = original.payload,
        lotId = original.lotId,
        _revision = revision;

  /// Identificador lógico generado en el teléfono (será `*_registro_id` en el servidor).
  final String id;

  /// Usuario que lo capturó: cada usuario solo ve y envía lo suyo.
  final String ownerId;
  final PendingKind kind;
  final String label;
  final DateTime observedAt;

  /// Datos capturados, en el formato del modelo de la app.
  final Map<String, dynamic> payload;
  final String? lotId;

  /// Último motivo por el que no se pudo enviar (sin conexión, servidor no disponible…).
  final String? lastError;
  final DateTime? lastAttemptAt;

  // Distingue guardados con el mismo id, incluso si el contenido no cambió.
  // Solo cambia al guardar una captura, no al registrar un intento de sincronización.
  final String? _revision;

  final PendingAttempt? attempt;
  final bool rejected;

  PendingRecord _nuevaCaptura({PendingAttempt? anterior}) =>
      PendingRecord._copia(
        this,
        revision: CanonicalJson.generarUuidV4(),
        lastError: lastError,
        lastAttemptAt: lastAttemptAt,
        attempt: anterior,
        rejected: rejected,
      );

  PendingRecord _preparar(String deviceId, Map<String, dynamic> operation) =>
      PendingRecord._copia(this,
          revision: _revision,
          lastError: null,
          lastAttemptAt: DateTime.now(),
          attempt: PendingAttempt(deviceId, operation, _revision),
          rejected: false);

  PendingRecord withError(String error) => PendingRecord._copia(
        this,
        revision: _revision,
        lastError: error,
        lastAttemptAt: DateTime.now(),
        attempt: attempt,
        rejected: rejected,
      );

  PendingRecord _resolver({required bool rejected, String? error}) =>
      PendingRecord._copia(this,
          revision: _revision,
          lastError: error,
          lastAttemptAt: DateTime.now(),
          attempt: null,
          rejected: rejected);

  bool _esLaMismaCaptura(PendingRecord otra) =>
      id == otra.id && ownerId == otra.ownerId && _revision == otra._revision;

  Map<String, dynamic> toJson() => {
        'id': id,
        'owner_id': ownerId,
        'kind': kind.name,
        'label': label,
        'observed_at': observedAt.toIso8601String(),
        'payload': payload,
        'lot_id': lotId,
        'last_error': lastError,
        'last_attempt_at': lastAttemptAt?.toIso8601String(),
        if (_revision != null) 'revision': _revision,
        if (attempt != null) 'attempt': attempt!.toJson(),
        if (rejected) 'rejected': true,
      };

  factory PendingRecord.fromJson(Map<String, dynamic> j) => PendingRecord(
        id: j['id'] as String,
        ownerId: j['owner_id'] as String,
        kind: PendingKind.fromName(j['kind'] as String),
        label: j['label'] as String,
        observedAt: DateTime.parse(j['observed_at'] as String),
        payload: Map<String, dynamic>.from(j['payload'] as Map),
        lotId: j['lot_id'] as String?,
        lastError: j['last_error'] as String?,
        lastAttemptAt: j['last_attempt_at'] == null
            ? null
            : DateTime.parse(j['last_attempt_at'] as String),
        revision: j['revision'] as String?,
        attempt: j['attempt'] == null
            ? null
            : PendingAttempt.fromJson(
                Map<String, dynamic>.from(j['attempt'] as Map)),
        rejected: j['rejected'] == true,
      );
}

/// Cola de registros pendientes de sincronizar, guardada en el teléfono.
abstract class PendingStore {
  /// Pendientes de [ownerId], del más antiguo al más reciente.
  Future<List<PendingRecord>> forOwner(String ownerId);

  Future<bool> _actualizar(bool Function(List<PendingRecord>) editar);

  /// Replaces the draft, not an already transmitted or uncertain request.
  Future<void> put(PendingRecord record) async {
    await _actualizar((lista) {
      final anterior = lista.where((r) => r.id == record.id).firstOrNull;
      _noDeOtroDueno([if (anterior != null) anterior], record);
      lista.removeWhere((r) => r.id == record.id);
      lista.add(record._nuevaCaptura(anterior: anterior?.attempt));
      return true;
    });
  }

  /// Quita una captura local que se está reemplazando.
  Future<void> remove(String id) async {
    await _actualizar((lista) {
      final total = lista.length;
      lista.removeWhere((r) => r.id == id);
      return lista.length != total;
    });
  }

  /// Aplica el resultado solo si la captura leída con [forOwner] sigue vigente.
  Future<bool> applySyncResult(PendingRecord captura, {String? error}) =>
      _actualizar((lista) {
        final index = lista.indexWhere(captura._esLaMismaCaptura);
        if (index < 0) return false;
        if (error == null) {
          lista.removeAt(index);
        } else {
          lista[index] = lista[index].withError(error);
        }
        return true;
      });

  Future<bool> confirmUnsentDraft(PendingRecord draft) => _actualizar((lista) {
        final index = lista.indexWhere(draft._esLaMismaCaptura);
        if (index < 0 || lista[index].attempt != null || lista[index].rejected)
          return false;
        lista.removeAt(index);
        return true;
      });

  /// Rebinds only a uniquely identified legacy draft, with IDs verified online.
  Future<bool> recoverLegacyResult(PendingRecord legacy, String syncId) =>
      _actualizar((lista) {
        final index = lista.indexWhere(legacy._esLaMismaCaptura);
        final canonicalId = 'plal-$syncId';
        if (index < 0 ||
            lista[index].attempt != null ||
            lista.any((p) => p.id == canonicalId)) return false;
        final old = lista[index];
        lista[index] = PendingRecord(
          id: canonicalId,
          ownerId: old.ownerId,
          kind: old.kind,
          label: old.label,
          observedAt: old.observedAt,
          lotId: old.lotId,
          payload: {
            ...old.payload,
            'plal_sync_id': syncId,
            'intencion_v2': true
          },
        )._nuevaCaptura();
        return true;
      });

  Future<PendingRecord?> prepareAttempt(PendingRecord draft, String deviceId,
      Map<String, dynamic> operation) async {
    PendingRecord? prepared;
    await _actualizar((lista) {
      final index = lista.indexWhere(draft._esLaMismaCaptura);
      if (index < 0) return false;
      final current = lista[index];
      if (current.rejected) return false;
      if (current.attempt != null) {
        prepared = current;
        return false;
      }
      prepared = lista[index] = current._preparar(deviceId, operation);
      return true;
    });
    return prepared;
  }

  Future<bool> resolveAttempt(PendingRecord sent,
          {required bool applied, required bool definitive, String? error}) =>
      _actualizar((lista) {
        final attempt = sent.attempt!;
        final index = lista.indexWhere((record) =>
            record.id == sent.id &&
            record.ownerId == sent.ownerId &&
            record.attempt?.operation['cliente_id'] ==
                attempt.operation['cliente_id']);
        if (index < 0) return false;
        final current = lista[index];
        final unchanged = current._revision == attempt.revision;
        if (applied && unchanged) {
          lista.removeAt(index);
        } else if (applied) {
          lista[index] = current._resolver(
              rejected: true,
              error:
                  'El servidor confirmó la captura anterior. La edición local no fue enviada.');
        } else if (definitive) {
          lista[index] = current._resolver(rejected: unchanged, error: error);
        } else if (error != null) {
          lista[index] = current.withError(error);
        } else {
          return false;
        }
        return true;
      });
}

/// Cola persistente en SQLite cifrado. Las fotos solo se referencian por ruta.
class SqlitePendingStore extends PendingStore {
  SqlitePendingStore({OfflineDatabase? database})
      : _db = database ?? OfflineDatabase.shared;

  final OfflineDatabase _db;

  /// Comprueba y lee el formato de la cola anterior sin regenerar las revisiones.
  static List<PendingRecord> decode(String? texto) =>
      texto == null || texto.isEmpty
          ? []
          : [
              for (final x in jsonDecode(texto) as List)
                PendingRecord.fromJson(Map<String, dynamic>.from(x as Map)),
            ];

  @override
  Future<List<PendingRecord>> forOwner(String ownerId) async =>
      decode(await _db.read(OfflineDatabase.pending))
          .where((r) => r.ownerId == ownerId)
          .toList()
        ..sort((a, b) => a.observedAt.compareTo(b.observedAt));

  @override
  Future<bool> _actualizar(bool Function(List<PendingRecord>) cambiar) =>
      _db.edit(OfflineDatabase.pending, (texto) {
        final lista = decode(texto);
        if (!cambiar(lista)) return (texto, false);
        return (jsonEncode([for (final r in lista) r.toJson()]), true);
      });
}

/// Para pruebas: misma semántica, en memoria.
class InMemoryPendingStore extends PendingStore {
  List<PendingRecord> _items = [];

  @override
  Future<List<PendingRecord>> forOwner(String ownerId) async =>
      _items.where((r) => r.ownerId == ownerId).toList()
        ..sort((a, b) => a.observedAt.compareTo(b.observedAt));

  @override
  Future<bool> _actualizar(bool Function(List<PendingRecord>) editar) async {
    final copia = List<PendingRecord>.of(_items);
    if (!editar(copia)) return false;
    _items = copia;
    return true;
  }
}

/// Un registro con el mismo id pero de otro dueño no se reemplaza (se perdería un dato de campo).
void _noDeOtroDueno(Iterable<PendingRecord> existentes, PendingRecord nuevo) {
  for (final e in existentes) {
    if (e.ownerId != nuevo.ownerId) {
      throw StateError(
          'El registro ${nuevo.id} pertenece a otra cuenta y no se reemplaza.');
    }
  }
}
