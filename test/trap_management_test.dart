import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vigilancia_durazno/data/app_services.dart';
import 'package:vigilancia_durazno/data/models/trap.dart';

import 'support/backend_de_prueba.dart';

/// QA-06: el agrónomo gestiona trampas (opciones, alta, edición y reubicación).
void main() {
  late BackendDePrueba backend;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backend = BackendDePrueba();
    final clave = backend.crearCuenta(
      usuario: 'agro.prueba',
      nombre: 'Agrónomo Prueba',
      rol: 'AGRONOMO_SUPERVISOR',
      id: 7,
    );
    backend.conectarApp();
    AppServices.session.value = await AppServices.auth.login(
      username: 'agro.prueba',
      password: clave,
      remember: false,
    );
  });

  tearDown(() {
    AppServices.session.value = null;
  });

  test(
    'opciones, alta, edición y reubicación usan los endpoints reales',
    () async {
      backend.respuestasExtra['GET /trampas/opciones'] = {
        'tipos': [
          {'id': 1, 'descripcion': 'Jackson', 'activo': true},
        ],
        'atrayentes': [
          {'id': 2, 'descripcion': 'Metil eugenol', 'activo': true},
        ],
        'estados': [
          {'id': 1, 'descripcion': 'activo', 'activo': true},
          {'id': 2, 'descripcion': 'inactivo', 'activo': true},
        ],
        'vigencias': [
          {'id': 1, 'descripcion': 'Vigilancia oficial', 'activo': true},
        ],
        'tecnicos': [
          {'id': 3, 'descripcion': 'Ana Técnica', 'activo': true},
        ],
        'tecnico_predio_id': 3,
      };
      final opciones = await AppServices.traps.getOptions(lotId: '10');
      expect(opciones.tipos.single.label, 'Jackson');
      expect(opciones.tecnicos.single.id, 3);
      expect(opciones.tecnicoPredioId, 3);

      final trampaJson = {
        'tram_id': 50,
        'tram_codigo': '54518-602-001',
        'tipo': 'Jackson',
        'lote_id': 10,
        'pred_id': 2,
        'longitud': -72.65,
        'latitud': 7.37,
        'celda': null,
        'estado': 'activo',
        'atrayente': 'Metil eugenol',
        'ubic_id': 99,
        'dentro_del_lote': true,
        'ultima_lectura': null,
        'ultima_lectura_especimenes': null,
      };
      backend.respuestasExtra['POST /trampas'] = trampaJson;
      final creada = await AppServices.traps.createTrap(
        TrapCreateInput(
          code: '54518-602-001',
          typeId: 1,
          attractantId: 2,
          location: TrapLocationInput(
            lotId: '10',
            date: DateTime(2026, 12, 16),
            vigilanceId: 1,
            technicianId: 3,
            lat: 7.37,
            lng: -72.65,
          ),
        ),
      );
      expect(creada.id, '50');
      expect(creada.icaCode, '54518-602-001');
      final cuerpoAlta =
          backend.cuerpos['POST /trampas'] as Map<String, dynamic>;
      expect(cuerpoAlta['tram_codigo'], '54518-602-001');
      final ubicacion = cuerpoAlta['ubicacion'] as Map<String, dynamic>;
      expect(ubicacion['lote_id'], 10);
      expect(ubicacion['tecn_id'], 3);
      expect(ubicacion['ubic_fecha'], '2026-12-16');

      backend.respuestasExtra['PATCH /trampas/50'] = {
        ...trampaJson,
        'estado': 'inactivo',
      };
      final editada = await AppServices.traps.updateTrap(
        '50',
        const TrapUpdateInput(attractantId: 2, stateId: 2, technicianId: 3),
      );
      expect(editada.active, false);
      expect(backend.cuerpos['PATCH /trampas/50'], {
        'atra_id': 2,
        'esta_id': 2,
        'tecn_id_estado': 3,
      });

      backend.respuestasExtra['POST /trampas/50/ubicaciones'] = {
        'ubic_id': 100,
      };
      await AppServices.traps.relocateTrap(
        '50',
        TrapLocationInput(
          lotId: '10',
          date: DateTime(2026, 12, 17),
          vigilanceId: 1,
          technicianId: 3,
          lat: 7.38,
          lng: -72.66,
          reference: 'Borde norte',
        ),
      );
      expect(backend.peticiones, contains('POST /trampas/50/ubicaciones'));
      final cuerpoReubicacion = backend.cuerpos['POST /trampas/50/ubicaciones']
          as Map<String, dynamic>;
      expect(cuerpoReubicacion['ubic_lat'], 7.38);
      expect(cuerpoReubicacion['ubic_referencia'], 'Borde norte');
    },
  );
}
