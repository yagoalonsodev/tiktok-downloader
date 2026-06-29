from collections.abc import Callable
from datetime import datetime
from pathlib import Path

import yt_dlp

from app.models.download import DownloadResponse, VideoInfo


class TikTokDownloadError(Exception):
    pass


ProgressCallback = Callable[[float, str], None]

VIDEO_EXTENSIONS = {".mp4", ".webm", ".mkv", ".mov"}


class TikTokDownloaderService:
    def __init__(self, output_dir: Path | None = None) -> None:
        self._output_dir = output_dir or Path("downloads")
        self._output_dir.mkdir(parents=True, exist_ok=True)

    @property
    def output_dir(self) -> Path:
        return self._output_dir

    def _build_ydl_opts(self, progress_hook: ProgressCallback | None = None) -> dict:
        opts: dict = {
            "outtmpl": str(self._output_dir / "%(title)s.%(ext)s"),
            "format": "best",
            "quiet": True,
            "no_warnings": True,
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

    def _video_info_from_file(self, path: Path) -> VideoInfo:
        stat = path.stat()
        return VideoInfo(
            title=path.stem,
            filename=path.name,
            duration=None,
            uploader=None,
            size=stat.st_size,
        )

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

        file_path = Path(filename)
        if progress_hook is not None:
            progress_hook(100.0, "Descarga completada.")

        video = VideoInfo(
            title=info.get("title", "Sin título"),
            filename=file_path.name,
            duration=info.get("duration"),
            uploader=info.get("uploader"),
            size=file_path.stat().st_size if file_path.exists() else None,
        )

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

    def list_downloads(self) -> list[VideoInfo]:
        videos: list[VideoInfo] = []

        for path in self._output_dir.iterdir():
            if not path.is_file() or path.suffix.lower() not in VIDEO_EXTENSIONS:
                continue

            stat = path.stat()
            videos.append(
                VideoInfo(
                    title=path.stem,
                    filename=path.name,
                    duration=None,
                    uploader=None,
                    size=stat.st_size,
                )
            )

        videos.sort(key=lambda video: self._output_dir.joinpath(video.filename).stat().st_mtime, reverse=True)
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

    def file_modified_at(self, filename: str) -> datetime:
        return datetime.fromtimestamp(self.get_file_path(filename).stat().st_mtime)
