import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/utils/app_log.dart';
import '../../data/app_services.dart';
import '../../data/local/pending_store.dart';
import '../../data/local/planning_detail_cache.dart';
import '../../data/models/planning.dart';
import '../../data/models/user_session.dart';
import '../../data/repositories/field_repositories.dart';

/// Resultado guardado en el teléfono, todavía sin confirmar por el servidor.
class _LocalResult {
  const _LocalResult({
    required this.syncId,
    required this.lotId,
    required this.executed,
    this.justification,
    this.error,
    this.uncertain = false,
  });

  final String syncId;
  final String? lotId;
  final bool executed;
  final String? justification;
  final String? error;
  final bool uncertain;
}

enum _Preparation { missing, downloading, incomplete, available, stale }

/// Planificaciones que RECIBE el usuario autenticado (técnico o productor).
///
/// La bandeja trae resúmenes. Conservamos aparte el detalle con resultados para
/// que una nueva carga de la bandeja no reemplace los resultados por lote.
class PlanningInboxController extends ChangeNotifier {
  PlanningInboxController._() {
    AppServices.session.addListener(reset);
    AppServices.planningSyncChanges.addListener(() {
      unawaited(_reconciliar(AppServices.planningSyncChanges.value));
    });
  }
  static final instance = PlanningInboxController._();

  List<Planning> items = [];
  final _details = <String, Planning>{};
  final _detailRequests = <String, Object>{};
  final _pendingResults = <String, Map<String, _LocalResult>>{};
  Object? _inboxRequest;
  int _sessionGeneration = 0;
  bool loading = false;
  bool responding = false;
  bool lastResultQueuedOffline = false;
  String? error;

  String? get _userId => AppServices.session.value?.userId;
  bool get _isTechnician => AppServices.session.value?.role == UserRole.tecnico;
  _Preparation _preparation = _Preparation.missing;

  String? get preparationMessage => !_isTechnician
      ? null
      : switch (_preparation) {
          _Preparation.missing =>
            'Sin planificaciones descargadas para trabajar sin conexión.',
          _Preparation.downloading =>
            'Preparando planificaciones para trabajar sin conexión…',
          _Preparation.incomplete => 'Preparación offline incompleta.',
          _Preparation.available => 'Planificaciones disponibles sin conexión.',
          _Preparation.stale =>
            'Se conserva la última copia; no se pudo actualizar.',
        };

  static final _uuid =
      RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$');

  bool hasDetail(String id) => _details.containsKey(id);

  /// Hay resultados de esta planificación guardados en el teléfono sin confirmar.
  bool hasPendingResults(String planningId) =>
      _pendingResults[planningId]?.isNotEmpty ?? false;

  /// El lote tiene un resultado local esperando confirmación del servidor.
  bool hasPendingResult(String planningId, String? syncId) =>
      syncId != null &&
      syncId.isNotEmpty &&
      (_pendingResults[planningId]?.containsKey(syncId) ?? false);

  int get pendingCount =>
      items.where((p) => p.status == PlanningStatus.pendiente).length;

  Planning? confirmedById(String id) =>
      _details[id] ?? items.where((p) => p.id == id).firstOrNull;

  Planning? byId(String id) {
    final canonical = confirmedById(id);
    if (canonical == null) return null;
    return (_pendingResults[id]?.values ?? const <_LocalResult>[])
        .fold<Planning>(canonical, _conResultadoLocal);
  }

  String? localStatus(String id, String? syncId) {
    final local = _pendingResults[id]?[syncId];
    if (local == null) return null;
    if (local.uncertain) return 'Envío sin confirmación';
    if (local.error != null) return local.error;
    return 'Pendiente de enviar';
  }

  Future<void> _reconciliar(Set<String> ids) async {
    final generation = _sessionGeneration;
    for (final id in ids) {
      if (!_isTechnician || generation != _sessionGeneration) return;
      try {
        await loadDetail(id);
      } catch (e) {
        AppLog.error('PlanningInbox.reconcile', e);
        if (generation != _sessionGeneration) return;
        await _cargarPendientesDelPlan(id);
        if (generation == _sessionGeneration) notifyListeners();
      }
    }
  }

  List<Planning> filtered(PlanningStatus? status) =>
      status == null ? items : items.where((p) => p.status == status).toList();

  Future<void> load({bool prepareOffline = false}) async {
    final id = _userId;
    if (id == null) return;
    final tecnico = _isTechnician;
    final preparar = tecnico && prepareOffline;
    final request = _inboxRequest = Object();
    bool vigente() => _inboxRequest == request;
    final cache = PlanningDetailCache(database: AppServices.offline);
    CachedPlanningDetail? copia;
    loading = true;
    error = null;
    notifyListeners();
    try {
      if (tecnico && (preparar || !AppServices.isOnline.value)) {
        copia = await cache.readInbox(id);
        if (!vigente()) return;
        if (copia != null) {
          items = [
            for (final fila in copia.datos['items'] as List)
              Planning.fromJson(Map<String, dynamic>.from(fila as Map))
          ];
          _preparation = copia.datos['complete'] == true
              ? _Preparation.available
              : _Preparation.incomplete;
        }
        if (!AppServices.isOnline.value) return;
        _preparation = _Preparation.downloading;
        notifyListeners();
      }
      late final List<Planning> received;
      try {
        received = await AppServices.plannings.getReceived(id);
      } on DataException catch (e) {
        if (preparar && vigente() && (e.status == 401 || e.status == 403)) {
          await cache.revoke(id);
          copia = null;
          if (vigente()) {
            items = [];
            _details.clear();
          }
        }
        rethrow;
      }
      if (!vigente()) return;
      if (!preparar) {
        items = received;
        return;
      }
      final details = <String, Map<String, dynamic>>{};
      for (final plan in received.where((p) =>
          p.target == PlanningTarget.tecnico &&
          p.status == PlanningStatus.pendiente)) {
        if (!vigente()) return;
        try {
          final detail = await AppServices.plannings.getDetail(plan.id);
          if (detail.id != plan.id ||
              detail.assignedLots.isEmpty ||
              detail.assignedLots.any((l) =>
                  l.id == null ||
                  (l.result == LotResult.pendiente &&
                      !_uuid.hasMatch(l.syncId ?? '')))) {
            throw const DataException('Hay lotes sin datos de sincronización.');
          }
          details[plan.id] = detail.toJson();
        } on DataException catch (e) {
          if (vigente() &&
              (e.status == 401 || e.status == 403 || e.status == 404)) {
            final revocarTodo = e.status == 401;
            await cache.revoke(id, planId: revocarTodo ? null : plan.id);
            copia = await cache.readInbox(id);
            if (vigente()) {
              if (revocarTodo) {
                items = [];
                _details.clear();
              } else {
                items.removeWhere((p) => p.id == plan.id);
                _details.remove(plan.id);
                _detailRequests.remove(plan.id);
              }
            }
          }
          rethrow;
        }
      }
      if (!vigente()) return;
      await cache.saveInbox(
          id, [for (final plan in received) plan.toJson()], details);
      if (!vigente()) return;
      items = received;
      _preparation = _Preparation.available;
    } catch (e) {
      if (!vigente()) return;
      if (preparar) {
        _preparation = copia?.datos['complete'] == true
            ? _Preparation.stale
            : _Preparation.incomplete;
      }
      error = e is DataException
          ? e.message
          : 'No se pudieron cargar tus planificaciones.';
      AppLog.error('PlanningInbox.load', e);
    } finally {
      if (vigente()) {
        _inboxRequest = null;
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadDetail(String id) async {
    if (_userId == null) throw const DataException('No hay una sesión activa.');
    final request = _detailRequests[id] = Object();
    try {
      if (!AppServices.isOnline.value) {
        final cached = await _leerDetalleGuardado(id);
        if (_detailRequests[id] != request) return;
        if (cached == null) {
          throw const OfflineException(
              'No hay una copia de esta planificación en el teléfono. '
              'Abre el detalle con conexión antes de informar resultados sin red.');
        }
        await _cargarPendientesDelPlan(id);
        if (_detailRequests[id] != request) return;
        _storeUpdated(cached, fromDetail: true);
        notifyListeners();
        return;
      }

      final detail = await AppServices.plannings.getDetail(id);
      if (_detailRequests[id] != request) return;
      if (detail.id != id)
        throw const DataException(
            'El detalle no coincide con la planificación solicitada.');
      if (_isTechnician && detail.status == PlanningStatus.pendiente) {
        await _recuperarCapturasAntiguas(detail);
      }
      if (_detailRequests[id] != request) return;
      await _cargarPendientesDelPlan(id);
      if (_detailRequests[id] != request) return;
      _storeUpdated(detail, fromDetail: true);
      await _guardarDetalle(detail);
      notifyListeners();
    } on OfflineException {
      final cached = await _leerDetalleGuardado(id);
      if (cached == null) rethrow;
      if (_detailRequests[id] != request) return;
      await _cargarPendientesDelPlan(id);
      if (_detailRequests[id] != request) return;
      _storeUpdated(cached, fromDetail: true);
      notifyListeners();
    } on DataException catch (e) {
      if (_detailRequests[id] != request) return;
      if (_isTechnician &&
          (e.status == 401 || e.status == 403 || e.status == 404)) {
        final owner = _userId!;
        final revocarTodo = e.status == 401;
        await PlanningDetailCache(database: AppServices.offline)
            .revoke(owner, planId: revocarTodo ? null : id);
        if (_detailRequests[id] != request) return;
        if (revocarTodo) {
          items = [];
          _details.clear();
        } else {
          items.removeWhere((plan) => plan.id == id);
          _details.remove(id);
        }
        _preparation = _Preparation.incomplete;
        notifyListeners();
      }
      rethrow;
    } catch (_) {
      if (_detailRequests[id] == request) rethrow;
    } finally {
      if (_detailRequests[id] == request) _detailRequests.remove(id);
    }
  }

  Future<Planning?> _leerDetalleGuardado(String id) async {
    final owner = _userId;
    if (owner == null) return null;
    try {
      final entrada = await PlanningDetailCache(database: AppServices.offline)
          .read(owner, id);
      return entrada == null ? null : Planning.fromJson(entrada.datos);
    } catch (error) {
      AppLog.error('PlanningInbox.cache', error);
      return null;
    }
  }

  Future<void> _guardarDetalle(Planning detail) async {
    final owner = _userId;
    if (owner == null) return;
    try {
      await PlanningDetailCache(database: AppServices.offline)
          .save(owner, detail.id, detail.toJson());
    } catch (error) {
      // Es solo un respaldo: no invalida el detalle que ya se mostró.
      AppLog.error('PlanningInbox.cacheSave', error);
    }
  }

  Future<void> _recuperarCapturasAntiguas(Planning detail) async {
    final owner = _userId;
    if (owner == null) return;
    final generation = _sessionGeneration;
    final store = AppServices.pending;
    final captures = await store.forOwner(owner);
    for (final lot in detail.assignedLots) {
      if (generation != _sessionGeneration) return;
      final sync = lot.syncId;
      if (lot.id == null ||
          lot.result != LotResult.pendiente ||
          sync == null ||
          !_uuid.hasMatch(sync)) continue;
      final legacy = captures
          .where((p) =>
              p.kind == PendingKind.resultadoLote &&
              p.attempt == null &&
              p.payload['plan_id']?.toString() == detail.id &&
              p.payload['lote_id']?.toString() == lot.id &&
              !_uuid.hasMatch(p.payload['plal_sync_id']?.toString() ?? '') &&
              (p.payload['plal_estado'] == 'ejecutada' ||
                  (p.payload['plal_estado'] == 'no_ejecutada' &&
                      (p.payload['plal_observacion']
                              ?.toString()
                              .trim()
                              .isNotEmpty ??
                          false))))
          .singleOrNull;
      if (legacy != null) await store.recoverLegacyResult(legacy, sync);
    }
  }

  Future<void> _cargarPendientesDelPlan(String planningId) async {
    final owner = _userId;
    if (owner == null) return;
    final generation = _sessionGeneration;
    try {
      final pendientes = <String, _LocalResult>{};
      final captures = await AppServices.pending.forOwner(owner);
      if (generation != _sessionGeneration) return;
      for (final p in captures) {
        if (p.kind != PendingKind.resultadoLote) continue;
        if ('${p.payload['plan_id']}' != planningId) continue;
        final sync = p.payload['plal_sync_id'];
        if (sync is! String || sync.isEmpty) continue;
        final lote = p.payload['lote_id'];
        pendientes[sync] = _LocalResult(
          syncId: sync,
          lotId: lote == null ? null : '$lote',
          executed: p.payload['plal_estado'] == 'ejecutada',
          justification: p.payload['plal_observacion'] as String?,
          uncertain: p.attempt != null,
          error: p.lastError,
        );
      }
      if (pendientes.isEmpty) {
        _pendingResults.remove(planningId);
      } else {
        _pendingResults[planningId] = pendientes;
      }
    } catch (error) {
      AppLog.error('PlanningInbox.pending', error);
    }
  }

  Future<bool> accept(String id) =>
      _respond(() => AppServices.plannings.accept(id));

  Future<bool> reject(String id, String reason) =>
      _respond(() => AppServices.plannings.reject(id, reason));

  Future<bool> reportLotResult(
    String planningId,
    String lotName, {
    required bool executed,
    String? justification,
    String? lotId,
  }) async {
    lastResultQueuedOffline = false;
    final owner = _userId;
    final generation = _sessionGeneration;
    if (owner == null) return false;
    final plan = confirmedById(planningId);
    final lote = _buscarLote(plan, lotId: lotId, lotName: lotName);
    if (lote == null && (plan != null || !AppServices.isOnline.value)) {
      return _fallarSinCopia(planningId);
    }
    final sync = lote?.syncId?.trim();
    final store = AppServices.pending;
    final capturas = await store.forOwner(owner);
    if (generation != _sessionGeneration) return false;
    final anterior = sync == null
        ? null
        : capturas.where((p) => p.id == 'plal-$sync').firstOrNull;
    if (!AppServices.isOnline.value ||
        anterior?.attempt != null ||
        anterior?.rejected == true) {
      if (lote?.id == null || !_uuid.hasMatch(sync ?? '')) {
        error =
            'Este lote no tiene un identificador de sincronización del servidor. '
            'Actualiza las planificaciones con conexión.';
        notifyListeners();
        return false;
      }
      if (lote!.result != LotResult.pendiente)
        return _fallarSinCopia(planningId);
      return queueLotResult(planningId,
          loteId: lote.id!,
          syncId: sync!,
          lotName: lote.name,
          executed: executed,
          justification: justification);
    }
    return _respond(() async {
      final updated = await AppServices.plannings.reportLotResult(
          planningId, lotName,
          executed: executed,
          justification: justification,
          lotId: lote?.id ?? lotId);
      if (generation != _sessionGeneration) return updated;
      if (anterior != null) {
        // Apply the online acknowledgement to the exact unsent draft only.
        await store.confirmUnsentDraft(anterior);
      }
      if (generation != _sessionGeneration) return updated;
      await _guardarDetalle(updated);
      await _cargarPendientesDelPlan(planningId);
      return updated;
    });
  }

  PlanningLot? _buscarLote(Planning? plan,
      {String? lotId, required String lotName}) {
    if (plan == null) return null;
    return plan.assignedLots
        .where((lote) => lotId != null
            ? lote.id == lotId
            : lote.label == lotName || lote.name == lotName)
        .singleOrNull;
  }

  bool _fallarSinCopia(String planningId) {
    error = AppServices.isOnline.value
        ? 'No se reconoce el lote de esta actividad. Intenta de nuevo.'
        : 'No hay una copia actualizada de esta planificación en el teléfono. '
            'Abre el detalle con conexión antes de informar resultados sin red.';
    lastResultQueuedOffline = false;
    AppLog.error(
      'PlanningInbox.sinCopia',
      'No se pudo resolver el lote con sync id para la planificación $planningId.',
    );
    notifyListeners();
    return false;
  }

  /// Guarda el resultado sin conexión, actualiza la planificación en memoria y
  /// encola la operación `planificacion_lote` para enviarla al reconectar.
  ///
  /// [syncId] es el `plal_sync_id` del servidor: sin él la operación no se
  /// puede enviar, así que nunca se inventa en el teléfono.
  Future<bool> queueLotResult(
    String planningId, {
    required String loteId,
    required String syncId,
    String? lotName,
    required bool executed,
    String? justification,
  }) async {
    if (responding || _userId == null) return false;
    final generation = _sessionGeneration;
    responding = true;
    lastResultQueuedOffline = false;
    error = null;
    notifyListeners();
    try {
      final local = _LocalResult(
        syncId: syncId,
        lotId: loteId.isEmpty ? null : loteId,
        executed: executed,
        justification: justification?.trim(),
      );
      await AppServices.plannings.queueLotResult(
        planningId,
        loteId: loteId,
        syncId: syncId,
        lotName: lotName,
        executed: executed,
        justification: justification,
      );
      if (generation != _sessionGeneration) return false;
      (_pendingResults[planningId] ??= {})[syncId] = local;
      await _cargarPendientesDelPlan(planningId);
      if (generation != _sessionGeneration) return false;
      lastResultQueuedOffline = true;
      return true;
    } catch (e) {
      if (generation != _sessionGeneration) return false;
      error = e is DataException
          ? e.message
          : 'No se pudo guardar el resultado. Intenta de nuevo.';
      AppLog.error('PlanningInbox.queue', e);
      return false;
    } finally {
      if (generation == _sessionGeneration) {
        responding = false;
        notifyListeners();
      }
    }
  }

  /// Superpone un resultado local sobre el estado que conoce el servidor, sin
  /// marcarlo como completado: la planificación solo se completa cuando el
  /// servidor lo confirma.
  Planning _conResultadoLocal(Planning current, _LocalResult local) {
    final nameCounts = <String, int>{};
    for (final name in current.lotNames) {
      nameCounts[name] = (nameCounts[name] ?? 0) + 1;
    }
    final matched = current.assignedLots
        .where((lot) => lot.id == local.lotId && lot.syncId == local.syncId)
        .singleOrNull;
    if (matched == null ||
        matched.result != LotResult.pendiente ||
        local.error != null) {
      return current;
    }
    final key =
        (nameCounts[matched.name] ?? 0) > 1 ? matched.id! : matched.name;

    final nextResults = Map<String, LotResult>.from(current.lotResults)
      ..[key] = local.executed ? LotResult.ejecutada : LotResult.noEjecutada;
    final nextJustifications =
        Map<String, String>.from(current.lotJustifications);
    final motivo = local.justification?.trim();
    if (motivo != null && motivo.isNotEmpty) {
      nextJustifications[key] = motivo;
    } else {
      nextJustifications.remove(key);
    }
    final nextSyncIds = Map<String, String>.from(current.lotSyncIds)
      ..[key] = local.syncId;
    return current.copyWith(
      lotResults: nextResults,
      lotJustifications: nextJustifications,
      lotSyncIds: nextSyncIds,
    );
  }

  void _storeUpdated(Planning updated, {bool fromDetail = false}) {
    if (fromDetail || _details.containsKey(updated.id)) {
      _details[updated.id] = updated;
    }
    final i = items.indexWhere((p) => p.id == updated.id);
    if (i >= 0) items[i] = updated;
  }

  Future<bool> _respond(Future<Planning> Function() action) async {
    if (responding || _userId == null) return false;
    final generation = _sessionGeneration;
    responding = true;
    error = null;
    notifyListeners();
    try {
      if (generation != _sessionGeneration) return false;
      final updated = await action();
      if (generation != _sessionGeneration) return false;
      // La respuesta de escritura es más reciente que cualquier GET en vuelo.
      _detailRequests.remove(updated.id);
      _storeUpdated(updated);
      return true;
    } catch (e) {
      if (generation != _sessionGeneration) return false;
      error = 'No se pudo registrar tu respuesta. Intenta de nuevo.';
      AppLog.error('PlanningInbox.respond', e);
      return false;
    } finally {
      if (generation == _sessionGeneration) {
        responding = false;
        notifyListeners();
      }
    }
  }

  void reset() {
    _sessionGeneration++;
    _inboxRequest = null;
    _detailRequests.clear();
    items = [];
    _details.clear();
    _pendingResults.clear();
    _preparation = _Preparation.missing;
    loading = false;
    responding = false;
    lastResultQueuedOffline = false;
    error = null;
    notifyListeners();
  }
}
