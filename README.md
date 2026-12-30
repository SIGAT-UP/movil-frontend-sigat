# 🍑 SIGAT Móvil — Vigilancia fitosanitaria del durazno

Aplicación móvil del sistema **SIGAT (Sistema de Información para la Gestión y Análisis Territorial)**, orientada al seguimiento fitosanitario del cultivo de durazno y al monitoreo de la mosca del Mediterráneo (*Ceratitis capitata*).

Desarrollada con **Flutter y Dart**, permite gestionar y consultar información relacionada con la vigilancia de cultivos, inspección de trampas, actividades de campo y seguimiento fitosanitario.

La aplicación forma parte de una plataforma integral que conecta los procesos realizados desde dispositivos móviles con los servicios del backend y la plataforma web de SIGAT.

## 🎯 Objetivo del proyecto

Facilitar el registro, consulta y seguimiento de información fitosanitaria en campo, proporcionando herramientas digitales para apoyar las actividades de técnicos, productores y agrónomos.

SIGAT Móvil busca centralizar la información del cultivo, mejorar el seguimiento de las actividades realizadas y facilitar el acceso a los datos necesarios para la vigilancia fitosanitaria.

## 👥 Perfiles de usuario

La aplicación organiza sus funcionalidades de acuerdo con los diferentes perfiles:

- **Técnico:** realiza actividades de campo, inspecciones, identificación de trampas y registro de lecturas y evidencias.
- **Productor:** consulta información relacionada con su cultivo y registra actividades productivas, como aplicaciones y cosechas.
- **Agrónomo:** consulta información fitosanitaria, revisa registros y participa en actividades de planificación y seguimiento.

Cada perfil cuenta con opciones de navegación y funcionalidades según sus responsabilidades dentro del sistema.

## ✨ Funcionalidades principales

- **Autenticación:** inicio y cierre de sesión, validación de credenciales y recuperación de sesiones.
- **Gestión de lotes:** acceso a la información de los lotes asociados a las actividades de vigilancia.
- **Monitoreo de trampas:** identificación y seguimiento de trampas utilizadas en el control fitosanitario.
- **Registro de lecturas:** captura de información obtenida durante las inspecciones.
- **Visitas de campo:** seguimiento de las actividades realizadas durante las jornadas de inspección.
- **Evidencias fotográficas:** captura y selección de imágenes para respaldar los registros.
- **Actividades del productor:** registro de aplicaciones y cosechas.
- **Planificación:** consulta y gestión de actividades asignadas.
- **Revisiones:** consulta y seguimiento de registros realizados en campo.
- **Notificaciones:** bandeja de avisos relacionados con las actividades del sistema.
- **Sincronización:** gestión de registros locales pendientes de enviar al servidor.

## 🌱 Características de la aplicación

- Interfaz organizada y adaptable a dispositivos móviles.
- Navegación diferenciada según el perfil de usuario.
- Formularios con validaciones para facilitar el registro de información.
- Lectura de códigos QR para identificar trampas.
- Captura y selección de fotografías como evidencia.
- Consulta de estados de conexión.
- Almacenamiento local de registros pendientes.
- Manejo de mensajes de confirmación, advertencias y errores.
- Integración con los servicios centrales de SIGAT.

## 🛠️ Tecnologías y versiones (actuales)

- **Flutter SDK**: `>=3.38.0` (requerido por `pubspec.yaml`)
- **Dart SDK**: `>=3.4.0 <4.0.0`
- **Dependencias clave**:
  - `http` (API REST)
  - `flutter_secure_storage` (tokens/sesión segura)
  - `shared_preferences` / `sqlite3` / `path_provider` (persistencia local)
  - `connectivity_plus` (estado de conexión)
  - `mobile_scanner` (QR trampas)
  - `image_picker` / `file_selector` (evidencias/documentos)
  - `pdf` / `printing` (PDF)
  - `maplibre_gl` (mapas)

Configuración de API (`--dart-define=API_URL=...`):
- En **debug/profile**, si no se define `API_URL`, usa por defecto:
  - Android emulador: `http://10.0.2.2:8000/api/v1`
  - otros: `http://localhost:8000/api/v1`
- En **release/producción**, `API_URL` es obligatoria y debe ser HTTPS.

## 🏗️ Arquitectura del proyecto

La aplicación está organizada por módulos y capas para facilitar mantenimiento e integración con SIGAT.

```text
┌──────────────────────────────┐
│         SIGAT MÓVIL          │
│ Técnico · Productor · Agro   │
└──────────────┬───────────────┘
               │
┌──────────────▼───────────────┐
│   UI / Features / Navegación │
└──────────────┬───────────────┘
               │
┌──────────────▼───────────────┐
│ Datos (API + local + sync)   │
│ repositorios/modelos/cola    │
└──────────────┬───────────────┘
               │ HTTP JSON (/api/v1)
┌──────────────▼───────────────┐
│         API SIGAT            │
└──────────────┬───────────────┘
               │
┌──────────────▼───────────────┐
│   PostgreSQL/PostGIS (BD)    │
└──────────────────────────────┘
```

La app móvil no accede directamente a la base de datos; la comunicación y validaciones de negocio pasan por la API.

## 📁 Estructura del proyecto

```text
movil-frontend-sigat/
│
├── android/                 # Configuración de Android
├── ios/                     # Configuración de iOS
│
├── assets/
│   ├── images/              # Logos e imágenes de la aplicación
│   └── maps/                # Recursos de mapas
│
├── lib/
│   ├── app/                 # Configuración y navegación
│   ├── contracts/           # Contratos/interfaces
│   ├── core/                # Tema, configuración y utilidades
│   ├── data/                # Modelos, repositorios y fuentes de datos
│   ├── features/            # Módulos y funcionalidades por perfil
│   └── shared/              # Elementos compartidos
│
├── scripts/
│   └── instalar_y_verificar.sh  # Instalación/verificación en loop
│
├── pubspec.yaml             # Dependencias y configuración
├── pubspec.lock             # Versiones de dependencias
└── README.md                # Documentación del proyecto
```

## 🚀 Instalación y uso en local

Sigue estos pasos para ejecutar el proyecto en tu entorno de desarrollo.

### Requisitos previos

- **Flutter 3.38+** (Dart 3.10+ incluido).
- **Android Studio** y Android SDK (para emulador/APK Android).
- **Git**.
- Emulador Android o dispositivo físico.
- Backend SIGAT en ejecución (local o remoto).

### Opción recomendada (script automático)

El repo incluye un script que instala/verifica en loop y guarda logs (`build/verificacion/`):

```bash
bash scripts/instalar_y_verificar.sh
```

Qué hace (con reintentos por paso):
- verifica prerequisitos (`git`, `curl/unzip`, `java`)
- instala Flutter (si falta, salvo `--solo-verificar`)
- ejecuta `flutter doctor`, `flutter pub get`, `flutter analyze`, `flutter test`
- verifica conectividad al backend (`/api/v1/salud`)
- opcionalmente construye APK y/o ejecuta la app

Opciones útiles:

```bash
# Solo verificar (no instala Flutter)
bash scripts/instalar_y_verificar.sh --solo-verificar

# Verificar y generar APK debug
API_URL=http://10.0.2.2:8000/api/v1 bash scripts/instalar_y_verificar.sh --build-apk

# Ejecutar en dispositivo/emulador detectado
API_URL=http://10.0.2.2:8000/api/v1 bash scripts/instalar_y_verificar.sh --ejecutar
```

### Instalación manual

**1. Clonar el repositorio**

```bash
git clone <URL_DEL_REPOSITORIO_MOVIL>
cd movil-frontend-sigat
```

**2. Instalar las dependencias**

```bash
flutter pub get
```

**3. Configurar la conexión con el backend**

La app usa `API_URL` (Dart define) como base de la API.

Emulador Android (backend en tu PC):

```bash
flutter run --dart-define=API_URL=http://10.0.2.2:8000/api/v1
```

Dispositivo físico (misma red Wi-Fi que tu PC):

```bash
flutter run --dart-define=API_URL=http://<IP_DE_TU_PC>:8000/api/v1
```

Notas:
- En Android release, la URL debe ser HTTPS.
- Si hay error de conexión, revisa firewall/puerto 8000 y que la API esté levantada.

**4. Ejecutar la aplicación**

```bash
flutter run
```

**5. Verificación rápida**

```bash
flutter analyze
flutter test
```

> En esta versión limpia del repo se prioriza el código de ejecución; si no hay carpeta `test/`, usa el script de verificación o ejecuta solo `flutter analyze`.

**6. Generar APK de depuración**

```bash
flutter build apk --debug --dart-define=API_URL=http://10.0.2.2:8000/api/v1
```

El archivo APK se genera en:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

## 👤 Usuarios QA (desarrollo/pruebas)

Si el backend se inicializó con `alembic upgrade head` en desarrollo/pruebas, ya existen usuarios QA (semilla automática e idempotente):

- `admin.qa` / `QaSigat2026!Admin` (ADMINISTRADOR)
- `agronomo.qa` / `QaSigat2026!Agro` (AGRONOMO_SUPERVISOR)
- `tecnico.qa` / `QaSigat2026!Tec` (TECNICO)
- `productor.qa` / `QaSigat2026!Prod` (PRODUCTOR)

Datos QA incluidos para primer flujo: centro/departamento/municipio, predio/lote, asignaciones, trampa/ubicación y planificación. No incluye capturas/visitas/lecturas (se hacen en la prueba).

## 🔐 Seguridad y protección de información

La aplicación incorpora mecanismos para proteger la información de sesión y controlar el acceso a las funcionalidades.

- Almacenamiento seguro de tokens de autenticación.
- Control de acceso según el perfil del usuario.
- Separación de registros locales por usuario.
- Validación de información antes de guardar registros.
- Uso de HTTPS en compilaciones de producción.
- Protección de archivos de configuración y claves privadas.

Las credenciales y claves de firma deben configurarse localmente y nunca publicarse en el repositorio.

## 🔄 Integración con el backend

SIGAT Móvil se comunica con el backend central del sistema para consultar información y realizar operaciones.

Algunas funcionalidades ya cuentan con integración, mientras que otras dependen de la implementación y disponibilidad de los servicios correspondientes en el servidor.

Los registros que todavía no han sido enviados se conservan como pendientes en el dispositivo. Solo se consideran sincronizados cuando el servidor confirma correctamente la operación.

## 🧪 Verificación y calidad

Comandos útiles:

```bash
flutter analyze
flutter test
flutter pub get
```

El script `scripts/instalar_y_verificar.sh` automatiza estas verificaciones con reintentos y guarda evidencia en `build/verificacion/`.

## 📌 Estado del proyecto

SIGAT Móvil se encuentra en desarrollo e integración con los demás componentes de la plataforma SIGAT.

La disponibilidad de determinadas funciones depende de los servicios implementados en el backend. La aplicación contempla esta situación mediante estados informativos y conserva como pendientes los registros que todavía no han sido confirmados por el servidor.

---

**SIGAT Móvil — Vigilancia fitosanitaria del cultivo de durazno.**