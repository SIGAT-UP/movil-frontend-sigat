import 'dart:typed_data';

import '../models/planning.dart';

/// Contrato de las planificaciones (asignaciones a técnicos y planeaciones a
/// productores). Un solo contrato para los dos casos.
///
/// Rutas del backend (`contracts/openapi.json`):
///   GET   /planificaciones?bandeja=recibidas      -> getReceived
///   GET   /planificaciones?bandeja=creadas        -> getCreated
///   GET   /planificaciones/{id}                   -> getDetail
///   POST  /planificaciones                        -> create
///   POST  /planificaciones/{id}/aceptacion        -> accept
///   POST  /planificaciones/{id}/rechazo           -> reject
///   GET   /planificaciones/destinatarios          -> getRecipients
///   GET   /planificaciones/lotes-asignables       -> getAssignableLotChoices
///   POST  /planificaciones/{id}/lotes/{lote}/resultado -> reportLotResult
///   POST  /archivos + PUT /archivos/{id}/contenido -> documento de instrucciones
///
/// El servidor deduce el usuario del token, comprueba que solo el destinatario
/// productor puede responder y que solo un Agrónomo puede crear.
abstract class PlanningRepository {
  /// Planificaciones dirigidas a este usuario (técnico o productor).
  Future<List<Planning>> getReceived(String userId);

  /// Detalle de una planificación, incluidos los resultados de sus lotes.
  Future<Planning> getDetail(String planningId);

  /// Planificaciones creadas por el Agrónomo.
  Future<List<Planning>> getCreated();

  /// Personas a las que se puede dirigir una planificación.
  Future<List<Recipient>> getRecipients(PlanningTarget target);

  /// Lotes disponibles para asignar (nombres, para llamadas existentes).
  Future<List<String>> getAssignableLots();

  /// Opciones de asignación con el ID estable de cada lote.
  Future<List<PlanningLot>> getAssignableLotChoices();

  Future<Planning> create(Planning planning);

  /// Descarga el documento de instrucciones ya almacenado en el servidor.
  /// [archId] es el `arch_id_documento` que entrega la planificación.
  Future<Uint8List> downloadDocument(String archId);

  /// Solo el PRODUCTOR acepta. La actividad de un técnico ya nace autorizada:
  /// el repositorio lanza [StateError] si se intenta aceptarla o rechazarla.
  Future<Planning> accept(String planningId);

  /// `reason` es obligatorio: sin motivo no se puede rechazar.
  Future<Planning> reject(String planningId, String reason);

  /// El TÉCNICO registra el resultado de SU actividad en un lote
  /// (BD `planificacion_lote.plal_estado`). Reglas de la BD:
  ///  * solo el técnico destinatario, solo mientras la actividad está pendiente;
  ///  * un lote se resuelve UNA sola vez;
  ///  * "no ejecutada" exige justificación;
  ///  * cuando todos los lotes tienen resultado, la actividad pasa a completada.
  /// [lotId] identifica un lote de esta planificación. Si no se indica,
  /// [lotName] debe identificar un único lote dentro de ella.
  Future<Planning> reportLotResult(
    String planningId,
    String lotName, {
    required bool executed,
    String? justification,
    String? lotId,
  });

  /// Guarda el resultado de un lote para enviarlo cuando haya conexión.
  /// Solo se usa sin red: el servidor lo aplica por la entidad `planificacion_lote`.
  ///
  /// [syncId] es el `plal_sync_id` que asigna el servidor al lote en el detalle de
  /// la planificación. Es obligatorio: el teléfono nunca inventa ese identificador.
  Future<void> queueLotResult(
    String planningId, {
    required String loteId,
    required String syncId,
    String? lotName,
    required bool executed,
    String? justification,
  });
}
