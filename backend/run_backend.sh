#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ENV_FILE=".env"
if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERROR: No se encontró $ENV_FILE en $SCRIPT_DIR"
  echo "Crea el archivo .env con tus variables SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_BUCKET, SUPABASE_PUBLIC_BUCKET y SUPABASE_PASSWORD."
  exit 1
fi

COMMAND="${1:-help}"

activate_venv() {
  if [[ ! -d ".venv" ]]; then
    echo "ERROR: No existe el entorno virtual .venv. Ejecuta '$0 install' primero."
    exit 1
  fi
  # shellcheck disable=SC1091
  source ".venv/bin/activate"
}

case "$COMMAND" in
  install)
    echo "Instalando el entorno de Python y dependencias..."
    python3 -m venv .venv
    # shellcheck disable=SC1091
    source .venv/bin/activate
    python -m pip install --upgrade pip
    python -m pip install -r requirements.txt
    echo "Instalación completada. Usa '$0 start' para arrancar el servidor."
    ;;

  start)
    activate_venv
    echo "Arrancando backend en http://127.0.0.1:8000..."
    exec uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
    ;;

  test)
    activate_venv
    echo "Compilando backend..."
    python -m py_compile app/main.py app/routers/download.py app/services/tiktok_downloader.py app/models/download.py
    echo "Compilación correcta."
    ;;

  health)
    activate_venv
    echo "Verificando endpoint /health..."
    python - <<'PY'
import os
from dotenv import load_dotenv
load_dotenv('.env')
from fastapi.testclient import TestClient
from app.main import app
client = TestClient(app)
response = client.get('/health')
print(response.status_code, response.json())
PY
    ;;

  help|--help|-h)
    cat <<'USAGE'
Uso: ./run_backend.sh <comando>

Comandos:
  install   Crea .venv e instala dependencias.
  start     Arranca el backend con uvicorn.
  test      Compila todos los ficheros Python del backend.
  health    Ejecuta una comprobación rápida de /health.
  help      Muestra esta ayuda.
USAGE
    ;;

  *)
    echo "Comando desconocido: $COMMAND"
    echo "Usa '$0 help' para ver las opciones."
    exit 1
    ;;
esac
