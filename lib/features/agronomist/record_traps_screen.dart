import 'package:flutter/material.dart';

import '../../app/routes.dart';
import '../../core/widgets/widgets.dart';
import '../../data/app_services.dart';
import '../../data/models/trap.dart';
import '../../shared/shared.dart';
import 'agronomist_controller.dart';

/// Trampas de un lote, para consultarlas durante la revisión.
class RecordTrapsScreen extends StatefulWidget {
  const RecordTrapsScreen({
    super.key,
    this.lotId,
    this.title = 'Revisión',
    this.showBack = true,
  });

  /// null = el lote que está consultando el agrónomo (pestaña «Trampas»).
  final String? lotId;

  /// 'Revisión' al llegar desde un registro; 'Trampas' como pestaña del rol.
  final String title;
  final bool showBack;

  @override
  State<RecordTrapsScreen> createState() => _RecordTrapsScreenState();
}

class _RecordTrapsScreenState extends State<RecordTrapsScreen> {
  late Future<List<Trap>> _future = _load();

  Future<List<Trap>> _load() async => AppServices.lots.getTraps(
      widget.lotId ?? await AgronomistController.instance.ensureLot());

  void _reload() => setState(() => _future = _load());

  Future<void> _abrir(String ruta, Object? argumento) async {
    final changed =
        await Navigator.of(context).pushNamed(ruta, arguments: argumento);
    if (changed == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: SimpleAppBar(
        title: widget.title,
        showBack: widget.showBack,
        actions: [
          AppIconButton(
            icon: Icons.add,
            tooltip: 'Nueva trampa',
            onPressed: () async {
              final lotId = widget.lotId ??
                  await AgronomistController.instance.ensureLot();
              if (context.mounted) {
                await _abrir(AppRoutes.agroTrapCreate, lotId);
              }
            },
          ),
        ],
      ),
      body: FutureBuilder<List<Trap>>(
        future: _future,
        builder: (context, snap) => AsyncBody<List<Trap>>(
          snapshot: snap,
          what: 'las trampas',
          onRetry: _reload,
          isEmpty: (t) => t.isEmpty,
          empty: const EmptyState(
            icon: Icons.science_outlined,
            title: 'Sin trampas',
            message: 'Este lote no tiene trampas registradas.',
          ),
          builder: (trampas) => ResponsiveBody(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.screenH),
              children: [
                const SectionTitle('Trampas por lote'),
                const SizedBox(height: AppSpacing.md),
                for (final t in trampas) ...[
                  MenuTile(
                    icon: Icons.lightbulb_outline,
                    title: t.label,
                    subtitle: t.lastReadingDate == null
                        ? 'Sin lecturas · ${t.icaCode}'
                        : 'Última lectura ${Fmt.date(t.lastReadingDate!)} · ${t.icaCode}',
                    onTap: () => Navigator.of(context).pushNamed(
                        AppRoutes.agroRecordReading,
                        arguments: t.id),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Gestionar trampa',
                      onSelected: (accion) => _abrir(
                        accion == 'editar'
                            ? AppRoutes.agroTrapEdit
                            : AppRoutes.agroTrapRelocate,
                        t,
                      ),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'editar',
                          child: Text('Editar atrayente/estado'),
                        ),
                        PopupMenuItem(
                          value: 'reubicar',
                          child: Text('Reubicar'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
