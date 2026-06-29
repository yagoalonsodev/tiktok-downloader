from pydantic import BaseModel, Field, HttpUrl


class DownloadRequest(BaseModel):
    url: HttpUrl = Field(..., description="URL del vídeo de TikTok")


class VideoInfo(BaseModel):
    title: str
    filename: str
    duration: int | None = None
    uploader: str | None = None
    size: int | None = None


class DownloadResponse(BaseModel):
    success: bool
    message: str
    video: VideoInfo | None = None


class ProgressEvent(BaseModel):
    status: str
    progress: float
    message: str
    video: VideoInfo | None = None


class DownloadedVideosResponse(BaseModel):
    videos: list[VideoInfo]
