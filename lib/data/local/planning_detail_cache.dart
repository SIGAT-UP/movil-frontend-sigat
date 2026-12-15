import 'offline_cache.dart';
import 'offline_database.dart';

/// Copia del detalle de una planificación, con la fecha en que se obtuvo.
class CachedPlanningDetail {
  const CachedPlanningDetail(this.datos, this.guardadoEn);

  /// Detalle serializado, tal como lo guardó la app.
  final Map<String, dynamic> datos;
  final DateTime guardadoEn;
}

/// Última copia del detalle por usuario y planificación, para poder informar
/// resultados por lote después de reiniciar la app sin conexión.
class PlanningDetailCache {
  PlanningDetailCache({OfflineDatabase? database})
      : _cache = OfflineCache(OfflineDatabase.planningDetails, database);

  final OfflineCache _cache;
  static const _inbox = '@inbox';

  Future<void> saveInbox(String owner, List<Map<String, dynamic>> items,
          Map<String, Map<String, dynamic>> details,
          {bool complete = true}) =>
      _cache.save(
          owner,
          _inbox,
          {
            'items': items,
            'details': details,
            'complete': complete,
          },
          requireDurableWrite: true);

  Future<CachedPlanningDetail?> readInbox(String owner) async {
    final entry = await _cache.read(owner, _inbox);
    return entry == null ? null : CachedPlanningDetail(entry.$1, entry.$2);
  }

  Future<void> revoke(String owner, {String? planId}) async {
    final inbox = await readInbox(owner);
    final items = planId == null
        ? <Map<String, dynamic>>[]
        : [
            for (final item in (inbox?.datos['items'] as List? ?? const []))
              if (item is Map && item['id']?.toString() != planId)
                Map<String, dynamic>.from(item),
          ];
    final details = planId == null
        ? <String, Map<String, dynamic>>{}
        : {
            for (final entry
                in (inbox?.datos['details'] as Map? ?? const {}).entries)
              if (entry.key != planId)
                entry.key.toString():
                    Map<String, dynamic>.from(entry.value as Map),
          };
    await saveInbox(owner, items, details, complete: false);
  }

  Future<void> save(
          String owner, String planningId, Map<String, dynamic> datos) =>
      _cache.save(owner, planningId, datos);

  Future<CachedPlanningDetail?> read(String owner, String planningId) async {
    final inbox = await readInbox(owner);
    final detalles = inbox?.datos['details'] as Map?;
    final preparado = detalles?[planningId];
    // An authorized inbox supersedes stand-alone copies of removed plans.
    if (inbox != null && preparado is! Map) return null;
    final entrada = await _cache.read(owner, planningId);
    if (entrada != null &&
        (inbox == null || entrada.$2.isAfter(inbox.guardadoEn))) {
      return CachedPlanningDetail(entrada.$1, entrada.$2);
    }
    return preparado is Map && inbox != null
        ? CachedPlanningDetail(
            Map<String, dynamic>.from(preparado), inbox.guardadoEn)
        : null;
  }
}
