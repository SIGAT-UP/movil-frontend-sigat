#!/usr/bin/env bash
# Instalación y verificación en loop para SIGAT móvil (Flutter).
# Uso:
#   bash movil-frontend-sigat/scripts/instalar_y_verificar.sh [opciones]
# Opciones:
#   --solo-verificar        No instala Flutter/SDK; solo valida y ejecuta checks.
#   --build-apk             Genera APK debug al final (requiere Android toolchain).
#   --api-url URL           URL de API para build/run (default: http://10.0.2.2:8000/api/v1).
#   --max-intentos N        Reintentos por paso (default: 3).
#   --flutter-dir DIR       Directorio de instalación/uso de Flutter (default: $HOME/.local/share/flutter).
#   --skip-format           Omite verificación de formato.
#   --help                  Muestra ayuda.
#
# Salida/logs: movil-frontend-sigat/build/verificacion/

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT_DIR="$(cd "$APP_DIR/.." && pwd)"
OUT_DIR="$APP_DIR/build/verificacion"
RESUMEN="$OUT_DIR/resumen.txt"
LOG_DIR="$OUT_DIR/logs"
mkdir -p "$LOG_DIR"

SOLO_VERIFICAR=0
BUILD_APK=0
SKIP_FORMAT=0
MAX_INTENTOS=3
API_URL="${API_URL:-http://10.0.2.2:8000/api/v1}"
FLUTTER_DIR="${FLUTTER_DIR:-$HOME/.local/share/flutter}"
FLUTTER_CHANNEL="${FLUTTER_CHANNEL:-stable}"

usage() {
  sed -n '2,30p' "$0"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --solo-verificar) SOLO_VERIFICAR=1; shift ;;
    --build-apk) BUILD_APK=1; shift ;;
    --skip-format) SKIP_FORMAT=1; shift ;;
    --api-url) API_URL="$2"; shift 2 ;;
    --max-intentos) MAX_INTENTOS="$2"; shift 2 ;;
    --flutter-dir) FLUTTER_DIR="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Opción desconocida: $1"; usage; exit 2 ;;
  esac
done

timestamp() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
log() { echo "[$(timestamp)] $*" | tee -a "$RESUMEN"; }
warn() { echo "[$(timestamp)] WARN: $*" | tee -a "$RESUMEN" >&2; }
err() { echo "[$(timestamp)] ERROR: $*" | tee -a "$RESUMEN" >&2; }

have() { command -v "$1" >/dev/null 2>&1; }

{
  echo "=== SIGAT móvil - instalación/verificación ==="
  echo "fecha=$(timestamp)"
  echo "app_dir=$APP_DIR"
  echo "api_url=$API_URL"
  echo "max_intentos=$MAX_INTENTOS"
  echo "solo_verificar=$SOLO_VERIFICAR"
  echo "build_apk=$BUILD_APK"
  echo "flutter_dir=$FLUTTER_DIR"
} > "$RESUMEN"

FALLOS=()
BLOQUEOS=()

add_bloqueo() { BLOQUEOS+=("$1"); warn "$1"; }
add_fallo() { FALLOS+=("$1"); err "$1"; }

run_step() {
  local name="$1"; shift
  local intento=1
  local log_file="$LOG_DIR/${name}.log"
  : > "$log_file"
  while [[ $intento -le $MAX_INTENTOS ]]; do
    log "==> $name (intento $intento/$MAX_INTENTOS)"
    if (cd "$APP_DIR" && "$@") >"$log_file" 2>&1; then
      log "OK   $name"
      return 0
    fi
    local rc=$?
    warn "FALLA $name (rc=$rc). Ver $log_file"
    # mostrar últimas líneas útiles
    tail -n 20 "$log_file" | sed 's/^/  | /' | tee -a "$RESUMEN" || true
    if [[ $intento -lt $MAX_INTENTOS ]]; then
      local espera=$((intento * 5))
      log "Reintentando $name en ${espera}s..."
      sleep "$espera"
    fi
    intento=$((intento + 1))
  done
  add_fallo "$name"
  return 1
}

check_cmd() {
  local cmd="$1" hint="$2"
  if have "$cmd"; then
    log "OK prerequisito: $cmd ($(command -v "$cmd"))"
    return 0
  fi
  add_bloqueo "Falta prerequisito '$cmd'. $hint"
  return 1
}

log "Comprobando prerequisitos base..."
check_cmd git "Instala git." || true
check_cmd curl "Instala curl para descargar Flutter/paquetes." || true
check_cmd unzip "Instala unzip (requerido por Flutter)." || true
check_cmd xz "Instala xz-utils/xz (requerido por Flutter)." || true

# Java/Android solo si se va a compilar APK
if [[ $BUILD_APK -eq 1 ]]; then
  if have java; then
    log "OK prerequisito: java ($(command -v java))"
  else
    add_bloqueo "Falta Java (JDK 17 recomendado) para compilar APK."
  fi
fi

ensure_flutter() {
  if have flutter; then
    log "Flutter detectado en PATH: $(command -v flutter)"
    return 0
  fi
  if [[ -x "$FLUTTER_DIR/bin/flutter" ]]; then
    export PATH="$FLUTTER_DIR/bin:$PATH"
    log "Flutter detectado en $FLUTTER_DIR"
    return 0
  fi
  if [[ $SOLO_VERIFICAR -eq 1 ]]; then
    add_bloqueo "Flutter no está instalado. Ejecuta sin --solo-verificar o instala Flutter manualmente."
    return 1
  fi

  log "Flutter no encontrado. Intentando instalación local en $FLUTTER_DIR ..."
  mkdir -p "$(dirname "$FLUTTER_DIR")"
  local archive="/tmp/flutter-${FLUTTER_CHANNEL}-linux.tar.xz"
  local url="https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.38.5-stable.tar.xz"
  # URL puede cambiar; se permite sobreescribir con FLUTTER_TARBALL_URL
  url="${FLUTTER_TARBALL_URL:-$url}"

  if [[ ! -d "$FLUTTER_DIR" ]]; then
    if ! have curl; then
      add_bloqueo "No se puede descargar Flutter porque falta curl."
      return 1
    fi
    log "Descargando Flutter desde: $url"
    if ! curl -fL --retry 3 --retry-delay 5 -o "$archive" "$url"; then
      add_bloqueo "No se pudo descargar Flutter. Descárgalo manualmente desde https://docs.flutter.dev/get-started/install/linux"
      return 1
    fi
    log "Extrayendo Flutter..."
    if ! tar -xf "$archive" -C "$(dirname "$FLUTTER_DIR")"; then
      add_bloqueo "No se pudo extraer Flutter en $(dirname "$FLUTTER_DIR")."
      return 1
    fi
    # el tarball crea carpeta flutter
    if [[ ! -d "$FLUTTER_DIR" && -d "$(dirname "$FLUTTER_DIR")/flutter" ]]; then
      if [[ "$FLUTTER_DIR" != "$(dirname "$FLUTTER_DIR")/flutter" ]]; then
        mv "$(dirname "$FLUTTER_DIR")/flutter" "$FLUTTER_DIR"
      fi
    fi
  fi

  if [[ -x "$FLUTTER_DIR/bin/flutter" ]]; then
    export PATH="$FLUTTER_DIR/bin:$PATH"
    log "Flutter instalado en $FLUTTER_DIR"
    return 0
  fi
  add_bloqueo "No se encontró ejecutable flutter en $FLUTTER_DIR/bin/flutter"
  return 1
}

ensure_flutter || true

if have flutter; then
  export PATH="$FLUTTER_DIR/bin:$PATH"
  log "Flutter version:"
  (flutter --version || true) | tee -a "$RESUMEN"
  log "Dart version:"
  (dart --version || true) | tee -a "$RESUMEN"

  # Precache mínimo para evitar sorpresas; no falla el script completo.
  log "Ejecutando flutter precache (best effort)..."
  (flutter precache --android --linux --web >/tmp/flutter-precache.log 2>&1 && log "OK precache") || warn "precache parcial (ver /tmp/flutter-precache.log)"

  run_step 01_flutter_doctor flutter doctor -v || true
  run_step 02_pub_get flutter pub get || true

  if [[ $SKIP_FORMAT -eq 0 ]]; then
    run_step 03_format dart format --output=none --set-exit-if-changed lib test || true
  else
    log "SKIP 03_format"
  fi

  run_step 04_analyze flutter analyze || true
  run_step 05_test flutter test || true

  # Verificación de configuración API
  log "Verificando API_URL objetivo: $API_URL"
  if [[ "$API_URL" == http://localhost* || "$API_URL" == http://127.* || "$API_URL" == http://10.0.2.2* || "$API_URL" == https://* ]]; then
    log "OK formato API_URL"
  else
    warn "API_URL no parece local/https estándar: $API_URL"
  fi

  # Conectividad backend (best effort)
  if have curl; then
    HEALTH_URL="${API_URL%/api/v1}/api/v1/salud"
    # si API_URL no termina en /api/v1, intentar derivar simple
    if [[ "$API_URL" != */api/v1 ]]; then
      HEALTH_URL="http://localhost:8000/api/v1/salud"
    fi
    log "Comprobando salud backend (best effort): $HEALTH_URL"
    if curl -fsS --max-time 5 "$HEALTH_URL" >"$LOG_DIR/backend_health.json" 2>"$LOG_DIR/backend_health.err"; then
      log "OK backend responde en $HEALTH_URL"
    else
      warn "Backend no accesible en $HEALTH_URL. La app móvil necesita backend activo para login/datos."
    fi
  fi

  # Build APK debug
  if [[ $BUILD_APK -eq 1 ]]; then
    if flutter doctor -v 2>/dev/null | grep -q "Android toolchain" && flutter doctor -v 2>/dev/null | grep -q "Android SDK"; then
      run_step 06_build_apk_debug flutter build apk --debug --dart-define=API_URL="$API_URL" || true
      APK="$APP_DIR/build/app/outputs/flutter-apk/app-debug.apk"
      if [[ -f "$APK" ]]; then
        log "APK generado: $APK"
      else
        warn "No se encontró APK en ruta esperada: $APK"
      fi
    else
      add_bloqueo "No se puede compilar APK: Android toolchain/SDK no configurado. Ejecuta 'flutter doctor' y configura Android Studio/SDK."
    fi
  fi

  # Verificar dispositivos
  log "Dispositivos Flutter detectados:"
  (flutter devices || true) | tee -a "$RESUMEN" "$LOG_DIR/flutter_devices.log" >/dev/null
  tail -n 40 "$LOG_DIR/flutter_devices.log" | sed 's/^/  | /' | tee -a "$RESUMEN" || true
else
  add_bloqueo "No se pudo disponer de Flutter en este entorno."
fi

# Resumen final
log "================ RESUMEN ================"
if [[ ${#BLOQUEOS[@]} -gt 0 ]]; then
  log "Bloqueos detectados (${#BLOQUEOS[@]}):"
  for b in "${BLOQUEOS[@]}"; do log " - $b"; done
fi
if [[ ${#FALLOS[@]} -gt 0 ]]; then
  log "Pasos fallidos (${#FALLOS[@]}):"
  for f in "${FALLOS[@]}"; do log " - $f"; done
fi

if [[ ${#FALLOS[@]} -eq 0 && ${#BLOQUEOS[@]} -eq 0 ]]; then
  log "RESULTADO: OK - móvil verificada."
  exit 0
fi

if [[ ${#FALLOS[@]} -eq 0 && ${#BLOQUEOS[@]} -gt 0 ]]; then
  log "RESULTADO: PARCIAL - script válido, pero el entorno tiene bloqueos externos (SDK/herramientas)."
  exit 10
fi

log "RESULTADO: FALLA - revisa logs en $LOG_DIR"
exit 1
