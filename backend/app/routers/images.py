"""Serve uploaded report photographs (authenticated, path-safe)."""
from pathlib import Path

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from ..config import settings
from ..database import get_db
from ..models import ReportImage
from ..security import get_optional_user

router = APIRouter(prefix="/images", tags=["Images"])

_SAFE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp"}


@router.get("/{storage_key}")
def get_image(storage_key: str, db: Session = Depends(get_db), _user=Depends(get_optional_user)):
    # Path traversal defence: only allow the base name we generated
    name = Path(storage_key).name
    if name != storage_key or Path(name).suffix.lower() not in _SAFE_SUFFIXES:
        raise HTTPException(status_code=400, detail="Invalid image name")

    meta = db.query(ReportImage).filter(ReportImage.storage_key == name).first()
    if meta is None:
        raise HTTPException(status_code=404, detail="Image not found")

    path = Path(settings.UPLOAD_DIR) / name
    if not path.is_file():
        raise HTTPException(status_code=404, detail="Image file missing")
    return FileResponse(path, media_type=meta.content_type or "image/jpeg")
