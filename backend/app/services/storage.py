"""
Secure image storage service.

Files are stored inside settings.UPLOAD_DIR with a server-generated
random file name (the original name is never used for the path, which
prevents path traversal / overwrite attacks). Only whitelisted image
types are accepted and the file size is capped.

Swap this module for Azure Blob Storage / AWS S3 by implementing the
same three functions (save, delete, public_url).
"""
import io
import shutil
import uuid
from pathlib import Path

from fastapi import HTTPException, UploadFile

from ..config import settings

ALLOWED_TYPES = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
}
MAX_BYTES = settings.MAX_UPLOAD_MB * 1024 * 1024

# Cheap magic-byte sniffing so a .exe renamed to .jpg is rejected
_MAGIC = {
    b"\xff\xd8\xff": "image/jpeg",
    b"\x89PNG\r\n\x1a\n": "image/png",
    b"RIFF": "image/webp",  # further checked below
}


def _sniff(head: bytes) -> str | None:
    if head.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return "image/webp"
    return None


def save_upload(file: UploadFile) -> dict:
    """Validate and persist an uploaded image. Returns metadata dict."""
    if file is None:
        raise HTTPException(status_code=400, detail="No image file provided")

    # Some clients send a wrong/missing MIME type ("image/jpg", "text/plain",
    # application/octet-stream or nothing at all), so the *bytes* are what we
    # trust: sniff the magic numbers and use the detected type for storage.
    declared = (file.content_type or "").lower().strip()
    if declared == "image/jpg":
        declared = "image/jpeg"

    # Read at most MAX_BYTES + 1 to detect oversize uploads without loading forever
    data = file.file.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise HTTPException(
            status_code=413,
            detail=f"Image exceeds the {settings.MAX_UPLOAD_MB} MB limit",
        )
    if len(data) < 64:
        raise HTTPException(status_code=400, detail="Image file is empty or corrupt")

    detected = _sniff(data[:16])
    if detected is None:
        # Not JPEG/PNG/WebP by content (e.g. HEIC photo or an executable)
        if declared.startswith("image/"):
            raise HTTPException(
                status_code=415,
                detail="Unsupported image format. Use JPEG, PNG or WebP.",
            )
        raise HTTPException(
            status_code=415,
            detail="Only JPEG, PNG or WebP images are allowed",
        )
    # The sniffed bytes are authoritative (phones frequently send a filename or
    # MIME header that disagrees with the real content - e.g. "photo.jpg"
    # containing PNG data). Executables can never get past the sniff above.

    content_type = detected  # actual format, regardless of what the client declared
    ext = ALLOWED_TYPES[content_type]
    storage_key = f"{uuid.uuid4().hex}{ext}"
    dest = Path(settings.UPLOAD_DIR) / storage_key
    dest.parent.mkdir(parents=True, exist_ok=True)
    # Write via a temp name then rename (atomic-ish) to avoid partial files
    tmp = dest.with_suffix(dest.suffix + ".part")
    with open(tmp, "wb") as fh:
        fh.write(data)
    tmp.replace(dest)

    return {
        "storage_key": storage_key,
        "original_name": (file.filename or "image")[:255],
        "content_type": content_type,
        "size_bytes": len(data),
    }


def delete_upload(storage_key: str) -> None:
    """Remove a stored file; ignores missing files."""
    # storage_key is generated server-side, but sanitize anyway
    name = Path(storage_key).name
    target = Path(settings.UPLOAD_DIR) / name
    try:
        target.unlink(missing_ok=True)
    except OSError:
        pass


def public_url(storage_key: str) -> str:
    return f"{settings.API_PREFIX}/images/{Path(storage_key).name}"


def clear_all() -> None:
    """Used by tests."""
    up = Path(settings.UPLOAD_DIR)
    if up.exists():
        shutil.rmtree(up, ignore=True)
    up.mkdir(parents=True, exist_ok=True)


def is_image_bytes(data: bytes) -> bool:  # pragma: no cover - helper for tests
    return _sniff(data[:16]) is not None


def to_bytesio(data: bytes) -> io.BytesIO:  # pragma: no cover
    return io.BytesIO(data)
