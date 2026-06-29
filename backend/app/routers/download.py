import asyncio
import json
from concurrent.futures import ThreadPoolExecutor

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.responses import FileResponse, StreamingResponse

from app.models.download import (
    DownloadRequest,
    DownloadResponse,
    DownloadedVideosResponse,
    VideoInfo,
)
from app.services.tiktok_downloader import TikTokDownloadError, TikTokDownloaderService

router = APIRouter(prefix="/api/videos", tags=["videos"])
_executor = ThreadPoolExecutor(max_workers=2)


def get_downloader_service() -> TikTokDownloaderService:
    return TikTokDownloaderService()


@router.post("/download", response_model=DownloadResponse)
def download_video(
    request: DownloadRequest,
    service: TikTokDownloaderService = Depends(get_downloader_service),
) -> DownloadResponse:
    try:
        return service.download(str(request.url))
    except TikTokDownloadError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc


@router.post("/download/progress")
async def download_video_with_progress(
    request: DownloadRequest,
    service: TikTokDownloaderService = Depends(get_downloader_service),
) -> StreamingResponse:
    async def event_stream():
        loop = asyncio.get_running_loop()
        queue: asyncio.Queue[dict] = asyncio.Queue()

        def progress_hook(percent: float, message: str) -> None:
            loop.call_soon_threadsafe(
                queue.put_nowait,
                {
                    "status": "downloading",
                    "progress": round(percent, 1),
                    "message": message,
                    "video": None,
                },
            )

        def run_download() -> None:
            try:
                result = service.download(str(request.url), progress_hook=progress_hook)
                payload = {
                    "status": "complete",
                    "progress": 100.0,
                    "message": result.message,
                    "video": result.video.model_dump() if result.video else None,
                }
            except TikTokDownloadError as exc:
                payload = {
                    "status": "error",
                    "progress": 0.0,
                    "message": str(exc),
                    "video": None,
                }
            loop.call_soon_threadsafe(queue.put_nowait, payload)

        loop.run_in_executor(_executor, run_download)

        yield f"data: {json.dumps({'status': 'starting', 'progress': 0.0, 'message': 'Iniciando descarga...', 'video': None})}\n\n"

        while True:
            event = await queue.get()
            yield f"data: {json.dumps(event)}\n\n"
            if event["status"] in {"complete", "error"}:
                break

    return StreamingResponse(
        event_stream(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )


@router.post("/info", response_model=VideoInfo)
def get_video_info(
    request: DownloadRequest,
    service: TikTokDownloaderService = Depends(get_downloader_service),
) -> VideoInfo:
    try:
        return service.get_info(str(request.url))
    except TikTokDownloadError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(exc),
        ) from exc


@router.get("", response_model=DownloadedVideosResponse)
def list_downloaded_videos(
    service: TikTokDownloaderService = Depends(get_downloader_service),
) -> DownloadedVideosResponse:
    return DownloadedVideosResponse(videos=service.list_downloads())


@router.get("/files/{filename}")
def get_video_file(
    filename: str,
    service: TikTokDownloaderService = Depends(get_downloader_service),
) -> FileResponse:
    try:
        file_path = service.get_file_path(filename)
    except TikTokDownloadError as exc:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=str(exc),
        ) from exc

    media_type = "video/mp4"
    if file_path.suffix.lower() == ".webm":
        media_type = "video/webm"

    return FileResponse(
        path=file_path,
        media_type=media_type,
        filename=file_path.name,
    )
