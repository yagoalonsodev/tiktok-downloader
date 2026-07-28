from pathlib import Path

from dotenv import load_dotenv
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

# Load backend/.env when running locally (cwd may not be backend/).
_env_path = Path(__file__).resolve().parents[1] / ".env"
load_dotenv(_env_path)
load_dotenv()

try:
    from .routers.download import router as download_router
except ImportError:  # pragma: no cover - fallback for local/script execution
    from app.routers.download import router as download_router

app = FastAPI(
    title="TikTok Downloader API",
    description="API para descargar vídeos de TikTok",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(download_router)


@app.get("/")
def root() -> dict[str, object]:
    return {
        "name": "TikTok Downloader API",
        "status": "ok",
        "docs": "/docs",
        "health": "/health",
        "endpoints": {
            "download": "POST /api/videos/download",
            "download_progress": "POST /api/videos/download/progress",
            "info": "POST /api/videos/info",
            "list": "GET /api/videos",
            "file": "GET /api/videos/files/{filename}",
            "cleanup": "POST /api/videos/cleanup",
        },
    }


@app.get("/health")
def health_check() -> dict[str, str]:
    try:
        from .services.tiktok_downloader import SupabaseStorageClient
    except ImportError:  # pragma: no cover
        from app.services.tiktok_downloader import SupabaseStorageClient

    storage = SupabaseStorageClient()
    return {
        "status": "ok",
        "storage": "enabled" if storage.enabled else "disabled",
        "bucket": storage.bucket if storage.enabled else "",
    }
