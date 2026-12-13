import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vigilancia_durazno/app/routes.dart';
import 'package:vigilancia_durazno/data/app_services.dart';
import 'package:vigilancia_durazno/features/planning/planning_inbox_card.dart';
import 'package:vigilancia_durazno/features/planning/planning_inbox_controller.dart';
import 'package:vigilancia_durazno/features/planning/report_lot_result_screen.dart';

import 'support/backend_de_prueba.dart';

Map<String, dynamic> plan(int id, String nombre) => {
      'plan_id': id,
      'tipo': 'tecnico',
      'rol_destinatario': 'TECNICO',
      'usua_id_destinatario': 3,
      'destinatario': 'Técnico',
      'plan_actividad': nombre,
      'plan_fecha_inicio': '2026-11-22',
      'plan_creada_en': '2026-11-15T10:00:00Z',
      'plan_estado': 'pendiente',
      'lotes': ['CAMPO'],
      'lote_ids': [12],
    };

const _sync = '4869b290-ac63-4d8c-aaf6-b62ddcc99b97';

Map<String, dynamic> detalle(Map<String, dynamic> resumen) => {
      ...resumen,
      'resultados_lote': [
        {
          'lote_id': 12,
          'lote_codigo': 'CAMPO',
          'plal_estado': 'pendiente',
          'plal_sync_id': _sync,
        }
      ]
    };

Future<BackendDePrueba> iniciar() async {
  final backend = BackendDePrueba();
  final clave = backend.crearCuenta(
      usuario: 'tec.campo', nombre: 'Técnico', rol: 'TECNICO', id: 3);
  backend.conectarApp();
  AppServices.isOnline.value = true;
  addTearDown(() {
    AppServices.session.value = null;
    AppServices.isOnline.value = true;
  });
  AppServices.session.value = await AppServices.auth
      .login(username: 'tec.campo', password: clave, remember: false);
  return backend;
}

const inicio = MaterialApp(
  home: Scaffold(body: PlanningInboxCard(subtitle: 'Trabajo de campo')),
  onGenerateRoute: AppRoutes.onGenerateRoute,
);

void main() {
  test('una recarga con cursor repetido conserva la copia completa anterior',
      () async {
    final backend = await iniciar();
    final anterior = plan(7, 'Disponible offline');
    backend.respuestasExtra['GET /planificaciones'] = {
      'items': [anterior]
    };
    backend.respuestasExtra['GET /planificaciones/7'] = detalle(anterior);
    final ctrl = PlanningInboxController.instance;
    await ctrl.load(prepareOffline: true);
    final nueva = plan(8, 'Descarga incompleta');
    backend.respuestasExtra['GET /planificaciones'] = {
      'items': [nueva],
      'siguiente': 'repetido',
    };
    backend.respuestasExtra[
        'GET /planificaciones?bandeja=recibidas&cursor=repetido'] = {
      'items': <Object>[],
      'siguiente': 'repetido'
    };
    await ctrl.load(prepareOffline: true);
    expect(ctrl.error, contains('cursor repetido'));
    expect(ctrl.items.map((p) => p.id), ['7']);
    expect(backend.peticiones, isNot(contains('GET /planificaciones/8')));
    ctrl.reset();
    AppServices.isOnline.value = false;
    await ctrl.load();
    expect(ctrl.items.map((p) => p.id), ['7']);
  });

  test(
      'si falla un detalle nuevo no se publica la descarga parcial ni se mezcla otra cuenta',
      () async {
    final backend = await iniciar();
    final anterior = plan(7, 'Disponible offline');
    backend.respuestasExtra['GET /planificaciones'] = {
      'items': [anterior]
    };
    backend.respuestasExtra['GET /planificaciones/7'] = detalle(anterior);
    final ctrl = PlanningInboxController.instance;
    await ctrl.load(prepareOffline: true);
    final nueva = plan(8, 'Falla su detalle');
    backend.respuestasExtra['GET /planificaciones'] = {
      'items': [anterior, nueva]
    };
    await ctrl.load(prepareOffline: true);
    expect(ctrl.preparationMessage, contains('última copia'));
    expect(ctrl.items.map((p) => p.id), ['7']);
    final clave = backend.crearCuenta(
        usuario: 'otro.campo', nombre: 'Otro', rol: 'TECNICO', id: 4);
    AppServices.session.value = await AppServices.auth
        .login(username: 'otro.campo', password: clave, remember: false);
    AppServices.isOnline.value = false;
    await ctrl.load();
    expect(ctrl.items, isEmpty);
  });

  testWidgets('precarga varias páginas y permite navegar offline tras reset',
      (tester) async {
    final backend = (await tester.runAsync(iniciar))!;
    final primero = plan(7, 'Actividad Alfa');
    final segundo = plan(8, 'Actividad Beta');
    backend.respuestasExtra['GET /planificaciones'] = {
      'items': [primero],
      'siguiente': 'cursor-pagina-2',
    };
    backend.respuestasExtra[
        'GET /planificaciones?bandeja=recibidas&cursor=cursor-pagina-2'] = {
      'items': [segundo],
      'siguiente': null,
    };
    backend.respuestasExtra['GET /planificaciones/7'] = detalle(primero);
    backend.respuestasExtra['GET /planificaciones/8'] = detalle(segundo);

    await tester.pumpWidget(inicio);
    await tester.pumpAndSettle();
    expect(backend.peticiones,
        containsAll(['GET /planificaciones/7', 'GET /planificaciones/8']));
    await tester.pumpWidget(const SizedBox.shrink());
    PlanningInboxController.instance.reset();
    backend.sinRed = true;
    AppServices.isOnline.value = false;
    await tester.pumpWidget(inicio);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planificaciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Actividad Beta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Informar resultado'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportLotResultScreen), findsOneWidget);
  });
}
