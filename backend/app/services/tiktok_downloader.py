import json
import logging
import os
import re
import time
import unicodedata
from collections.abc import Callable
from datetime import datetime
from pathlib import Path
from urllib.parse import quote

import requests
import yt_dlp

try:
    from ..models.download import DownloadResponse, VideoInfo
except ImportError:  # pragma: no cover - fallback for local/script execution
    from app.models.download import DownloadResponse, VideoInfo


logger = logging.getLogger(__name__)


class TikTokDownloadError(Exception):
    pass


ProgressCallback = Callable[[float, str], None]

VIDEO_EXTENSIONS = {".mp4", ".webm", ".mkv", ".mov"}

# Supabase Storage still rejects many non-ASCII / special chars with InvalidKey.
_SAFE_KEY_RE = re.compile(r"[^A-Za-z0-9._-]+")


def sanitize_storage_filename(filename: str) -> str:
    """Return an S3/Supabase-safe object filename (basename only)."""
    raw_name = Path(filename).name
    stem = Path(raw_name).stem
    suffix = Path(raw_name).suffix.lower()
    if suffix not in VIDEO_EXTENSIONS:
        suffix = ".mp4"

    normalized = unicodedata.normalize("NFKD", stem)
    ascii_stem = normalized.encode("ascii", "ignore").decode("ascii")
    ascii_stem = _SAFE_KEY_RE.sub("-", ascii_stem).strip(".-_")
    if not ascii_stem:
        ascii_stem = f"video-{datetime.utcnow().strftime('%Y%m%d%H%M%S')}"

    # Keep keys reasonably short for Storage constraints.
    ascii_stem = ascii_stem[:80].rstrip(".-_")
    return f"{ascii_stem}{suffix}"


def _encode_object_path(object_name: str) -> str:
    """Encode each path segment but keep '/' so Storage folders work."""
    return "/".join(quote(segment, safe="") for segment in object_name.split("/"))


def _request_error_detail(exc: requests.RequestException) -> str:
    if isinstance(exc, requests.HTTPError) and exc.response is not None:
        body = (exc.response.text or "")[:300]
        return f"{exc.response.status_code}: {body or exc}"
    return str(exc)


class SupabaseStorageClient:
    def __init__(self) -> None:
        self.base_url = os.getenv("SUPABASE_URL", "").rstrip("/")
        self.bucket = os.getenv("SUPABASE_BUCKET", "videos").strip() or "videos"
        self.service_key = os.getenv("SUPABASE_SERVICE_ROLE_KEY", "").strip()
        self.public_bucket = os.getenv("SUPABASE_PUBLIC_BUCKET", "false").lower() == "true"
        self.enabled = bool(self.base_url and self.bucket and self.service_key)

        if self.base_url and self.bucket and not self.service_key:
            logger.warning(
                "Supabase Storage desactivado: falta SUPABASE_SERVICE_ROLE_KEY"
            )

    def _headers(self, content_type: str | None = None) -> dict[str, str]:
        headers: dict[str, str] = {
            "apikey": self.service_key,
            "Authorization": f"Bearer {self.service_key}",
        }
        if content_type:
            headers["Content-Type"] = content_type
        return headers

    def _object_url(self, object_name: str) -> str:
        return (
            f"{self.base_url}/storage/v1/object/"
            f"{self.bucket}/{_encode_object_path(object_name)}"
        )

    def _authenticated_object_url(self, object_name: str) -> str:
        return (
            f"{self.base_url}/storage/v1/object/authenticated/"
            f"{self.bucket}/{_encode_object_path(object_name)}"
        )

    def upload_file(self, file_path: Path, object_name: str) -> str:
        if not self.enabled:
            raise TikTokDownloadError("Supabase Storage no está configurado.")

        if not file_path.exists() or not file_path.is_file():
            raise TikTokDownloadError(f"Archivo local no encontrado: {file_path.name}")

        try:
            with file_path.open("rb") as fh:
                response = requests.post(
                    self._object_url(object_name),
                    headers={
                        **self._headers("application/octet-stream"),
                        "x-upsert": "true",
                    },
                    data=fh,
                    timeout=120,
                )
            response.raise_for_status()
        except requests.RequestException as exc:
            raise TikTokDownloadError(
                f"Error al subir el vídeo a Supabase Storage: {_request_error_detail(exc)}"
            ) from exc

        return self.get_access_url(object_name)

    def upload_json(self, object_name: str, payload: dict) -> None:
        if not self.enabled:
            return

        body = json.dumps(payload).encode("utf-8")
        headers = {
            **self._headers("application/json"),
            "x-upsert": "true",
            "cache-control": "no-cache",
        }

        try:
            # PUT is the reliable upsert path for existing objects in Supabase Storage.
            response = requests.put(
                self._object_url(object_name),
                headers=headers,
                data=body,
                timeout=30,
            )
            if response.status_code == 404:
                response = requests.post(
                    self._object_url(object_name),
                    headers=headers,
                    data=body,
                    timeout=30,
                )
            response.raise_for_status()
        except requests.RequestException as exc:
            raise TikTokDownloadError(
                f"Error al guardar metadata en Supabase Storage: {_request_error_detail(exc)}"
            ) from exc

    def load_json(self, object_name: str) -> dict | None:
        if not self.enabled:
            return None

        try:
            # Prefer public/signed URLs: the authenticated object endpoint can
            # serve stale CDN content for this project and break list/cleanup.
            if self.public_bucket:
                url = f"{self.public_url(object_name)}?t={int(time.time() * 1000)}"
                response = requests.get(url, timeout=30)
            else:
                url = self.create_signed_url(object_name, expires_in=60)
                response = requests.get(url, timeout=30)

            if response.status_code == 404:
                return None
            response.raise_for_status()
            return response.json()
        except (requests.RequestException, TikTokDownloadError, ValueError, json.JSONDecodeError):
            return None

    def list_objects(self, prefix: str = "") -> list[str]:
        if not self.enabled:
            return []

        names: list[str] = []
        offset = 0
        limit = 100

        try:
            while True:
                response = requests.post(
                    f"{self.base_url}/storage/v1/object/list/{self.bucket}",
                    headers=self._headers("application/json"),
                    json={
                        "prefix": prefix,
                        "limit": limit,
                        "offset": offset,
                        "sortBy": {"column": "name", "order": "asc"},
                    },
                    timeout=30,
                )
                response.raise_for_status()
                payload = response.json()
                if not isinstance(payload, list) or not payload:
                    break

                for item in payload:
                    if not isinstance(item, dict):
                        continue
                    name = item.get("name")
                    if not name or str(name).endswith("/"):
                        continue
                    # Folder placeholders in Storage usually have id=null and no metadata.
                    if item.get("id") is None and item.get("metadata") is None:
                        continue
                    full_name = f"{prefix}{name}" if prefix else name
                    names.append(full_name)

                if len(payload) < limit:
                    break
                offset += limit
        except requests.RequestException:
            return names

        return names

    def delete_objects(self, object_names: list[str]) -> bool:
        if not self.enabled or not object_names:
            return False

        try:
            response = requests.delete(
                f"{self.base_url}/storage/v1/object/{self.bucket}",
                headers=self._headers("application/json"),
                json={"prefixes": object_names},
                timeout=30,
            )
            return response.status_code in {200, 204}
        except requests.RequestException:
            return False

    def public_url(self, object_name: str) -> str:
        return (
            f"{self.base_url}/storage/v1/object/public/"
            f"{self.bucket}/{_encode_object_path(object_name)}"
        )

    def create_signed_url(self, object_name: str, expires_in: int = 3600) -> str:
        try:
            response = requests.post(
                (
                    f"{self.base_url}/storage/v1/object/sign/"
                    f"{self.bucket}/{_encode_object_path(object_name)}"
                ),
                headers=self._headers("application/json"),
                json={"expiresIn": expires_in},
                timeout=30,
            )
            response.raise_for_status()
            payload = response.json()
            signed_path = payload.get("signedURL") or payload.get("signedUrl")
            if not signed_path:
                raise TikTokDownloadError("Supabase no devolvió signed URL.")
            if signed_path.startswith("http://") or signed_path.startswith("https://"):
                return signed_path
            return f"{self.base_url}/storage/v1{signed_path}"
        except requests.RequestException as exc:
            raise TikTokDownloadError(
                f"Error al crear signed URL en Supabase: {_request_error_detail(exc)}"
            ) from exc

    def get_access_url(self, object_name: str) -> str:
        if self.public_bucket:
            return self.public_url(object_name)
        return self.create_signed_url(object_name)

    def object_exists(self, object_name: str) -> bool:
        if not self.enabled:
            return False

        try:
            response = requests.head(
                self._authenticated_object_url(object_name),
                headers=self._headers(),
                timeout=15,
            )
            if response.status_code == 200:
                return True
            # Some Storage setups reject HEAD; fall back to a tiny GET.
            response = requests.get(
                self._authenticated_object_url(object_name),
                headers={**self._headers(), "Range": "bytes=0-0"},
                timeout=15,
            )
            return response.status_code in {200, 206}
        except requests.RequestException:
            return False


class TikTokDownloaderService:
    def __init__(self, output_dir: Path | None = None) -> None:
        if output_dir is None:
            output_dir = Path(os.getenv("DOWNLOADS_DIR", "/tmp/tiktok-downloads"))
        self._output_dir = output_dir
        self._output_dir.mkdir(parents=True, exist_ok=True)
        self._storage = SupabaseStorageClient()

    @property
    def output_dir(self) -> Path:
        return self._output_dir

    def _build_ydl_opts(self, progress_hook: ProgressCallback | None = None) -> dict:
        # Use extractor id (ASCII) instead of title to avoid InvalidKey on upload.
        opts: dict = {
            "outtmpl": str(self._output_dir / "%(id)s.%(ext)s"),
            "format": "best",
            "quiet": True,
            "no_warnings": True,
            "restrictfilenames": True,
        }

        if progress_hook is not None:

            def hook(status: dict) -> None:
                if status.get("status") == "downloading":
                    total = status.get("total_bytes") or status.get("total_bytes_estimate") or 0
                    downloaded = status.get("downloaded_bytes") or 0
                    if total > 0:
                        percent = min((downloaded / total) * 100, 99.0)
                        progress_hook(percent, "Descargando vídeo...")
                elif status.get("status") == "finished":
                    progress_hook(99.0, "Procesando archivo...")

            opts["progress_hooks"] = [hook]

        return opts

    def _finalize_local_file(self, file_path: Path, info: dict) -> Path:
        """Rename downloaded file to a Supabase-safe filename."""
        video_id = str(info.get("id") or "").strip()
        preferred = video_id if video_id else file_path.stem
        safe_name = sanitize_storage_filename(f"{preferred}{file_path.suffix or '.mp4'}")
        target = self._output_dir / safe_name

        if file_path.resolve() == target.resolve():
            return target

        if target.exists():
            target.unlink()

        file_path.rename(target)
        return target

    def download(
        self,
        url: str,
        progress_hook: ProgressCallback | None = None,
    ) -> DownloadResponse:
        ydl_opts = self._build_ydl_opts(progress_hook)

        try:
            with yt_dlp.YoutubeDL(ydl_opts) as ydl:
                info = ydl.extract_info(url, download=True)
                if info is None:
                    raise TikTokDownloadError("No se pudo obtener información del vídeo.")
                filename = ydl.prepare_filename(info)
        except TikTokDownloadError:
            raise
        except Exception as exc:
            raise TikTokDownloadError(str(exc)) from exc

        file_path = self._finalize_local_file(Path(filename), info)
        if progress_hook is not None:
            progress_hook(100.0, "Descarga completada.")

        video = VideoInfo(
            title=info.get("title", "Sin título"),
            filename=file_path.name,
            duration=info.get("duration"),
            uploader=info.get("uploader"),
            size=file_path.stat().st_size if file_path.exists() else None,
        )

        self._store_video_metadata(video)

        return DownloadResponse(
            success=True,
            message="Vídeo descargado correctamente.",
            video=video,
        )

    def get_info(self, url: str) -> VideoInfo:
        ydl_opts = {
            "quiet": True,
            "no_warnings": True,
        }

        try:
            with yt_dlp.YoutubeDL(ydl_opts) as ydl:
                info = ydl.extract_info(url, download=False)
        except Exception as exc:
            raise TikTokDownloadError(str(exc)) from exc

        if info is None:
            raise TikTokDownloadError("No se pudo obtener información del vídeo.")

        return VideoInfo(
            title=info.get("title", "Sin título"),
            filename="",
            duration=info.get("duration"),
            uploader=info.get("uploader"),
            size=None,
        )

    def _store_video_metadata(self, video: VideoInfo) -> None:
        if not self._storage.enabled:
            return

        safe_filename = sanitize_storage_filename(video.filename)
        object_name = f"videos/{safe_filename}"
        local_path = self._output_dir / video.filename
        if not local_path.exists():
            local_path = self._output_dir / safe_filename

        self._storage.upload_file(local_path, object_name)

        # Keep API/list filenames aligned with the Storage key.
        video.filename = safe_filename

        existing = self._storage.load_json("metadata/videos.json") or {"videos": []}
        entries = [
            item
            for item in existing.get("videos", [])
            if isinstance(item, dict) and item.get("filename") != safe_filename
        ]
        entries.append(
            {
                "title": video.title,
                "filename": safe_filename,
                "duration": video.duration,
                "uploader": video.uploader,
                "size": video.size,
                "object_name": object_name,
                "created_at": datetime.utcnow().isoformat(),
            }
        )
        self._storage.upload_json("metadata/videos.json", {"videos": entries})

    def list_downloads(self) -> list[VideoInfo]:
        metadata = self._storage.load_json("metadata/videos.json")
        if metadata and isinstance(metadata.get("videos"), list):
            videos: list[VideoInfo] = []
            for item in metadata["videos"]:
                if not isinstance(item, dict):
                    continue
                filename = item.get("filename", "")
                if not filename:
                    continue
                videos.append(
                    VideoInfo(
                        title=item.get("title", "Sin título"),
                        filename=filename,
                        duration=item.get("duration"),
                        uploader=item.get("uploader"),
                        size=item.get("size"),
                    )
                )
            return sorted(videos, key=lambda video: video.filename, reverse=True)

        videos: list[VideoInfo] = []

        if self._output_dir.exists():
            for path in self._output_dir.iterdir():
                if not path.is_file() or path.suffix.lower() not in VIDEO_EXTENSIONS:
                    continue

                videos.append(
                    VideoInfo(
                        title=path.stem,
                        filename=path.name,
                        duration=None,
                        uploader=None,
                        size=path.stat().st_size,
                    )
                )

            videos.sort(
                key=lambda video: self._output_dir.joinpath(video.filename).stat().st_mtime,
                reverse=True,
            )
        return videos

    def get_file_path(self, filename: str) -> Path:
        safe_name = Path(filename).name
        if safe_name != filename:
            raise TikTokDownloadError("Nombre de archivo no válido.")

        file_path = self._output_dir / safe_name
        if not file_path.exists() or not file_path.is_file():
            raise TikTokDownloadError("Archivo no encontrado.")

        if file_path.suffix.lower() not in VIDEO_EXTENSIONS:
            raise TikTokDownloadError("Tipo de archivo no permitido.")

        return file_path.resolve()

    def get_file_url(self, filename: str) -> str:
        safe_name = Path(filename).name
        if safe_name != filename:
            raise TikTokDownloadError("Nombre de archivo no válido.")

        if self._storage.enabled:
            object_name = f"videos/{safe_name}"
            if self._storage.object_exists(object_name):
                return self._storage.get_access_url(object_name)

            # Fallback to local file if upload never reached storage.
            local_path = self._output_dir / safe_name
            if local_path.exists() and local_path.is_file():
                return local_path.as_posix()

            raise TikTokDownloadError("Archivo no encontrado en el bucket.")

        return self.get_file_path(filename).as_posix()

    def cleanup_downloads(self) -> None:
        if self._storage.enabled:
            to_delete = self._storage.list_objects("videos/")
            to_delete.extend(self._storage.list_objects("metadata/"))
            if to_delete:
                self._storage.delete_objects(to_delete)
            # Always rewrite metadata last so list/cleanup stay consistent.
            self._storage.upload_json("metadata/videos.json", {"videos": []})

        if self._output_dir.exists():
            for path in self._output_dir.iterdir():
                if path.is_file() and path.suffix.lower() in VIDEO_EXTENSIONS:
                    path.unlink(missing_ok=True)

    def file_modified_at(self, filename: str) -> datetime:
        return datetime.fromtimestamp(self.get_file_path(filename).stat().st_mtime)
