import 'package:flutter/material.dart';

import '../../core/widgets/widgets.dart';
import '../../data/app_services.dart';
import '../../data/models/trap.dart';
import '../../data/repositories/field_repositories.dart';
import '../../shared/shared.dart';
import '../agronomist/agronomist_controller.dart';

String _errorTexto(Object e) =>
    e is DataException ? e.message : 'No se pudo completar la operación.';

TrapChoice? _elegir(List<TrapChoice> opciones, int? preferido) {
  if (opciones.isEmpty) return null;
  for (final o in opciones) {
    if (o.id == preferido && o.active) return o;
  }
  for (final o in opciones) {
    if (o.active) return o;
  }
  return opciones.first;
}

TrapChoice? _porTexto(List<TrapChoice> opciones, String? texto) {
  if (texto == null) return _elegir(opciones, null);
  final buscado = texto.trim().toLowerCase();
  for (final o in opciones) {
    if (o.label.trim().toLowerCase() == buscado) return o;
  }
  return _elegir(opciones, null);
}

double? _decimal(String text) =>
    double.tryParse(text.trim().replaceAll(',', '.'));

/// Formulario de alta de trampa (QA-06). Solo agrónomo/administrador.
class TrapCreateScreen extends StatefulWidget {
  const TrapCreateScreen({super.key, this.lotId});
  final String? lotId;

  @override
  State<TrapCreateScreen> createState() => _TrapCreateScreenState();
}

class _TrapCreateScreenState extends State<TrapCreateScreen> {
  final _formKey = GlobalKey<FormState>();
  final _codigo = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  final _referencia = TextEditingController();
  DateTime _fecha = DateTime.now();

  TrapOptions? _opciones;
  Object? _errorCarga;
  TrapChoice? _tipo;
  TrapChoice? _atra;
  TrapChoice? _tecnico;
  TrapChoice? _vigilancia;
  bool _guardando = false;
  String? _errorGuardar;
  String? _lotId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  @override
  void dispose() {
    _codigo.dispose();
    _lat.dispose();
    _lng.dispose();
    _referencia.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _errorCarga = null;
      _opciones = null;
    });
    try {
      final lotId =
          widget.lotId ?? await AgronomistController.instance.ensureLot();
      final o = await AppServices.traps.getOptions(lotId: lotId);
      if (o.tipos.isEmpty ||
          o.atrayentes.isEmpty ||
          o.tecnicos.isEmpty ||
          o.vigencias.isEmpty) {
        throw const DataException(
          'Faltan catálogos o técnicos activos para crear trampas.',
        );
      }
      if (!mounted) return;
      setState(() {
        _lotId = lotId;
        _opciones = o;
        _tipo = _elegir(o.tipos, null);
        _atra = _elegir(o.atrayentes, null);
        _tecnico = _elegir(o.tecnicos, o.tecnicoPredioId);
        _vigilancia = _elegir(o.vigencias, null);
      });
    } catch (e) {
      if (mounted) setState(() => _errorCarga = e);
    }
  }

  Future<void> _guardar() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final o = _opciones;
    final tipo = _tipo;
    final atra = _atra;
    final tecnico = _tecnico;
    final vigilancia = _vigilancia;
    final lat = _decimal(_lat.text);
    final lng = _decimal(_lng.text);
    if (o == null ||
        tipo == null ||
        atra == null ||
        tecnico == null ||
        vigilancia == null ||
        lat == null ||
        lng == null ||
        _lotId == null) {
      setState(
        () => _errorGuardar =
            'Completa tipo, atrayente, técnico, vigilancia y coordenadas.',
      );
      return;
    }
    setState(() {
      _guardando = true;
      _errorGuardar = null;
    });
    try {
      await AppServices.traps.createTrap(
        TrapCreateInput(
          code: _codigo.text.trim(),
          typeId: tipo.id,
          attractantId: atra.id,
          location: TrapLocationInput(
            lotId: _lotId!,
            date: _fecha,
            vigilanceId: vigilancia.id,
            technicianId: tecnico.id,
            lat: lat,
            lng: lng,
            reference: _referencia.text,
          ),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _errorGuardar = _errorTexto(e));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _opciones;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: const SimpleAppBar(title: 'Nueva trampa'),
      body: _errorCarga != null
          ? ErrorState(
              error: _errorCarga,
              what: 'las opciones de trampa',
              onRetry: _cargar,
            )
          : o == null
              ? const AppLoader()
              : Form(
                  key: _formKey,
                  child: ResponsiveBody(
                    child: ListView(
                      padding: const EdgeInsets.all(AppSpacing.screenH),
                      children: [
                        AlertBanner(
                          type: AlertType.info,
                          title: 'Código ICA y ubicación',
                          message:
                              'El código debe respetar el formato Divipola-ruta-número y la paridad del tipo de trampa.',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppTextField(
                          label: 'Código ICA',
                          controller: _codigo,
                          hint: 'Ej. 54518-602-001',
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Ingresa el código ICA'
                              : null,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDropdownField<TrapChoice>(
                          label: 'Tipo de trampa',
                          value: _tipo ?? o.tipos.first,
                          items: o.tipos,
                          itemLabel: (x) => x.label,
                          onChanged: (v) => setState(() => _tipo = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDropdownField<TrapChoice>(
                          label: 'Atrayente',
                          value: _atra ?? o.atrayentes.first,
                          items: o.atrayentes,
                          itemLabel: (x) => x.label,
                          onChanged: (v) => setState(() => _atra = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDropdownField<TrapChoice>(
                          label: 'Técnico responsable',
                          value: _tecnico ?? o.tecnicos.first,
                          items: o.tecnicos,
                          itemLabel: (x) =>
                              x.active ? x.label : '${x.label} (inactivo)',
                          onChanged: (v) => setState(() => _tecnico = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDropdownField<TrapChoice>(
                          label: 'Vigilancia',
                          value: _vigilancia ?? o.vigencias.first,
                          items: o.vigencias,
                          itemLabel: (x) => x.label,
                          onChanged: (v) => setState(() => _vigilancia = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDateField(
                          label: 'Fecha de instalación',
                          value: _fecha,
                          lastDate: DateTime.now(),
                          onChanged: (v) {
                            if (v != null) setState(() => _fecha = v);
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: AppTextField(
                                label: 'Latitud',
                                controller: _lat,
                                hint: '7.37500',
                                keyboardType: TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                ),
                                validator: (v) {
                                  final n = _decimal(v ?? '');
                                  if (n == null || n < -90 || n > 90) {
                                    return 'Latitud inválida';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: AppTextField(
                                label: 'Longitud',
                                controller: _lng,
                                hint: '-72.65000',
                                keyboardType: TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                ),
                                validator: (v) {
                                  final n = _decimal(v ?? '');
                                  if (n == null || n < -180 || n > 180) {
                                    return 'Longitud inválida';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppTextField(
                          label: 'Referencia de ubicación (opcional)',
                          controller: _referencia,
                          hint: 'Ej. borde norte del lote',
                        ),
                        if (_errorGuardar != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          AlertBanner(
                            title: 'No se pudo crear la trampa',
                            message: _errorGuardar,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
      bottomNavigationBar: BottomActions(
        children: [
          PrimaryButton(
            label: 'Crear trampa',
            icon: Icons.add,
            isLoading: _guardando,
            loadingLabel: 'Creando...',
            color: AppColors.primaryDark,
            onPressed: o == null ? null : _guardar,
          ),
          SecondaryButton(
            label: 'Cancelar',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Edición de atrayente y estado de una trampa (QA-06).
class TrapEditScreen extends StatefulWidget {
  const TrapEditScreen({super.key, required this.trap});
  final Trap trap;

  @override
  State<TrapEditScreen> createState() => _TrapEditScreenState();
}

class _TrapEditScreenState extends State<TrapEditScreen> {
  TrapOptions? _opciones;
  Object? _errorCarga;
  TrapChoice? _atra;
  TrapChoice? _estado;
  TrapChoice? _tecnico;
  bool _guardando = false;
  String? _errorGuardar;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    setState(() {
      _errorCarga = null;
      _opciones = null;
    });
    try {
      final o = await AppServices.traps.getOptions(lotId: widget.trap.lotId);
      if (o.atrayentes.isEmpty || o.estados.isEmpty || o.tecnicos.isEmpty) {
        throw const DataException(
          'Faltan catálogos o técnicos activos para editar trampas.',
        );
      }
      if (!mounted) return;
      setState(() {
        _opciones = o;
        _atra = _porTexto(o.atrayentes, widget.trap.attractant);
        _estado = _porTexto(
          o.estados,
          widget.trap.active ? 'activo' : 'inactivo',
        );
        _tecnico = _elegir(o.tecnicos, o.tecnicoPredioId);
      });
    } catch (e) {
      if (mounted) setState(() => _errorCarga = e);
    }
  }

  Future<void> _guardar() async {
    final atra = _atra;
    final estado = _estado;
    final tecnico = _tecnico;
    if (atra == null || estado == null || tecnico == null) {
      setState(
        () => _errorGuardar =
            'Selecciona atrayente, estado y técnico responsable.',
      );
      return;
    }
    setState(() {
      _guardando = true;
      _errorGuardar = null;
    });
    try {
      await AppServices.traps.updateTrap(
        widget.trap.id,
        TrapUpdateInput(
          attractantId: atra.id,
          stateId: estado.id,
          technicianId: tecnico.id,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _errorGuardar = _errorTexto(e));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _opciones;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: const SimpleAppBar(title: 'Editar trampa'),
      body: _errorCarga != null
          ? ErrorState(
              error: _errorCarga,
              what: 'las opciones de trampa',
              onRetry: _cargar,
            )
          : o == null
              ? const AppLoader()
              : ResponsiveBody(
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.screenH),
                    children: [
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.trap.label, style: AppText.h2),
                            const SizedBox(height: 4),
                            Text(
                              'Código ICA ${widget.trap.icaCode} · ${widget.trap.type}',
                              style: AppText.caption,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppDropdownField<TrapChoice>(
                        label: 'Atrayente',
                        value: _atra ?? o.atrayentes.first,
                        items: o.atrayentes,
                        itemLabel: (x) => x.label,
                        onChanged: (v) => setState(() => _atra = v),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppDropdownField<TrapChoice>(
                        label: 'Estado',
                        value: _estado ?? o.estados.first,
                        items: o.estados,
                        itemLabel: (x) => x.label,
                        onChanged: (v) => setState(() => _estado = v),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppDropdownField<TrapChoice>(
                        label: 'Técnico responsable del cambio',
                        value: _tecnico ?? o.tecnicos.first,
                        items: o.tecnicos,
                        itemLabel: (x) =>
                            x.active ? x.label : '${x.label} (inactivo)',
                        onChanged: (v) => setState(() => _tecnico = v),
                      ),
                      if (_errorGuardar != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        AlertBanner(
                          title: 'No se pudo editar la trampa',
                          message: _errorGuardar,
                        ),
                      ],
                    ],
                  ),
                ),
      bottomNavigationBar: BottomActions(
        children: [
          PrimaryButton(
            label: 'Guardar cambios',
            isLoading: _guardando,
            loadingLabel: 'Guardando...',
            color: AppColors.primaryDark,
            onPressed: o == null ? null : _guardar,
          ),
          SecondaryButton(
            label: 'Cancelar',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// Reubicación de una trampa: nueva fecha, lote, técnico y coordenadas (QA-06).
class TrapRelocateScreen extends StatefulWidget {
  const TrapRelocateScreen({super.key, required this.trap});
  final Trap trap;

  @override
  State<TrapRelocateScreen> createState() => _TrapRelocateScreenState();
}

class _TrapRelocateScreenState extends State<TrapRelocateScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _lote = TextEditingController(text: widget.trap.lotId);
  late final _lat = TextEditingController(
    text: widget.trap.lat.toStringAsFixed(5),
  );
  late final _lng = TextEditingController(
    text: widget.trap.lng.toStringAsFixed(5),
  );
  final _referencia = TextEditingController();
  DateTime _fecha = DateTime.now();

  TrapOptions? _opciones;
  Object? _errorCarga;
  TrapChoice? _tecnico;
  TrapChoice? _vigilancia;
  bool _guardando = false;
  String? _errorGuardar;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  @override
  void dispose() {
    _lote.dispose();
    _lat.dispose();
    _lng.dispose();
    _referencia.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _errorCarga = null;
      _opciones = null;
    });
    try {
      final o = await AppServices.traps.getOptions(lotId: widget.trap.lotId);
      if (o.tecnicos.isEmpty || o.vigencias.isEmpty) {
        throw const DataException(
          'Faltan técnicos o vigencias activas para reubicar trampas.',
        );
      }
      if (!mounted) return;
      setState(() {
        _opciones = o;
        _tecnico = _elegir(o.tecnicos, o.tecnicoPredioId);
        _vigilancia = _elegir(o.vigencias, null);
      });
    } catch (e) {
      if (mounted) setState(() => _errorCarga = e);
    }
  }

  Future<void> _guardar() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final tecnico = _tecnico;
    final vigilancia = _vigilancia;
    final lat = _decimal(_lat.text);
    final lng = _decimal(_lng.text);
    if (tecnico == null || vigilancia == null || lat == null || lng == null) {
      setState(
        () => _errorGuardar =
            'Selecciona técnico y vigilancia, y revisa las coordenadas.',
      );
      return;
    }
    setState(() {
      _guardando = true;
      _errorGuardar = null;
    });
    try {
      await AppServices.traps.relocateTrap(
        widget.trap.id,
        TrapLocationInput(
          lotId: _lote.text.trim(),
          date: _fecha,
          vigilanceId: vigilancia.id,
          technicianId: tecnico.id,
          lat: lat,
          lng: lng,
          reference: _referencia.text,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _errorGuardar = _errorTexto(e));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _opciones;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: const SimpleAppBar(title: 'Reubicar trampa'),
      body: _errorCarga != null
          ? ErrorState(
              error: _errorCarga,
              what: 'las opciones de trampa',
              onRetry: _cargar,
            )
          : o == null
              ? const AppLoader()
              : Form(
                  key: _formKey,
                  child: ResponsiveBody(
                    child: ListView(
                      padding: const EdgeInsets.all(AppSpacing.screenH),
                      children: [
                        AlertBanner(
                          type: AlertType.info,
                          title:
                              '${widget.trap.label} · ${widget.trap.icaCode}',
                          message:
                              'Se cierra la ubicación vigente y se registra la nueva. El historial no se borra.',
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppTextField(
                          label: 'ID del lote',
                          controller: _lote,
                          keyboardType: TextInputType.number,
                          validator: (v) {
                            final n = int.tryParse((v ?? '').trim());
                            return n == null || n < 1
                                ? 'Ingresa un lote válido'
                                : null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDropdownField<TrapChoice>(
                          label: 'Técnico responsable',
                          value: _tecnico ?? o.tecnicos.first,
                          items: o.tecnicos,
                          itemLabel: (x) =>
                              x.active ? x.label : '${x.label} (inactivo)',
                          onChanged: (v) => setState(() => _tecnico = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDropdownField<TrapChoice>(
                          label: 'Vigilancia',
                          value: _vigilancia ?? o.vigencias.first,
                          items: o.vigencias,
                          itemLabel: (x) => x.label,
                          onChanged: (v) => setState(() => _vigilancia = v),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppDateField(
                          label: 'Fecha de reubicación',
                          value: _fecha,
                          lastDate: DateTime.now(),
                          onChanged: (v) {
                            if (v != null) setState(() => _fecha = v);
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: AppTextField(
                                label: 'Latitud',
                                controller: _lat,
                                keyboardType: TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                ),
                                validator: (v) {
                                  final n = _decimal(v ?? '');
                                  if (n == null || n < -90 || n > 90) {
                                    return 'Latitud inválida';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: AppTextField(
                                label: 'Longitud',
                                controller: _lng,
                                keyboardType: TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: true,
                                ),
                                validator: (v) {
                                  final n = _decimal(v ?? '');
                                  if (n == null || n < -180 || n > 180) {
                                    return 'Longitud inválida';
                                  }
                                  return null;
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        AppTextField(
                          label: 'Referencia de ubicación (opcional)',
                          controller: _referencia,
                          hint: 'Ej. cambio de borde del lote',
                        ),
                        if (_errorGuardar != null) ...[
                          const SizedBox(height: AppSpacing.md),
                          AlertBanner(
                            title: 'No se pudo reubicar la trampa',
                            message: _errorGuardar,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
      bottomNavigationBar: BottomActions(
        children: [
          PrimaryButton(
            label: 'Reubicar trampa',
            icon: Icons.edit_location_alt_outlined,
            isLoading: _guardando,
            loadingLabel: 'Reubicando...',
            color: AppColors.primaryDark,
            onPressed: o == null ? null : _guardar,
          ),
          SecondaryButton(
            label: 'Cancelar',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
