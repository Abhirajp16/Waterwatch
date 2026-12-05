"""
Water problem report endpoints: list/search, detail, create (multipart
with photo), nearby query, my reports, community confirmations.
"""
import math
from datetime import datetime

from fastapi import APIRouter, Depends, File, Form, HTTPException, Query, UploadFile, status
from sqlalchemy import or_
from sqlalchemy.orm import Session, joinedload

from ..database import get_db
from ..models import (
    ReportConfirmation,
    ReportHistory,
    ReportImage,
    ReportStatus,
    User,
    UserRole,
    WaterReport,
)
from ..schemas import ConfirmIn, ConfirmationOut, ReportCreateIn, ReportOut
from ..security import get_current_user, get_optional_user
from ..serializers import confirmation_out, report_out
from ..services import storage
from ..services.geo import bounding_box, haversine_m, to_wkt
from ..services.notify import notify, notify_nearby_users

router = APIRouter(prefix="/reports", tags=["Reports"])

STATUS_VALUES = {s.value for s in ReportStatus}


def _get_report(db: Session, report_id: int) -> WaterReport:
    report = (
        db.query(WaterReport)
        .options(
            joinedload(WaterReport.images),
            joinedload(WaterReport.confirmations).joinedload(ReportConfirmation.user),
            joinedload(WaterReport.author),
            joinedload(WaterReport.category),
            joinedload(WaterReport.department),
        )
        .filter(WaterReport.id == report_id)
        .first()
    )
    if report is None:
        raise HTTPException(status_code=404, detail="Report not found")
    return report


@router.get("", response_model=list[ReportOut])
def list_reports(
    db: Session = Depends(get_db),
    category_id: int | None = Query(default=None),
    status_filter: str | None = Query(default=None, alias="status"),
    q: str | None = Query(default=None, min_length=1, max_length=120,
                          description="Search title / address / report code"),
    lat: float | None = Query(default=None, ge=-90, le=90),
    lng: float | None = Query(default=None, ge=-180, le=180),
    radius_m: float = Query(default=5000, gt=0, le=100_000),
    verified_only: bool = Query(default=False),
    limit: int = Query(default=200, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
):
    """Public feed used by the map and lists. Supports category, status,
    free-text search and a geographic radius filter."""
    query = db.query(WaterReport).options(
        joinedload(WaterReport.images),
        joinedload(WaterReport.confirmations).joinedload(ReportConfirmation.user),
        joinedload(WaterReport.author),
        joinedload(WaterReport.category),
        joinedload(WaterReport.department),
    )

    if category_id:
        query = query.filter(WaterReport.category_id == category_id)
    if status_filter:
        if status_filter not in STATUS_VALUES:
            raise HTTPException(status_code=400, detail=f"Invalid status '{status_filter}'")
        query = query.filter(WaterReport.status == ReportStatus(status_filter))
    if verified_only:
        query = query.filter(WaterReport.is_verified.is_(True))
    if q:
        like = f"%{q.strip()}%"
        query = query.filter(
            or_(
                WaterReport.title.ilike(like),
                WaterReport.location_address.ilike(like),
                WaterReport.report_code.ilike(like),
                WaterReport.description.ilike(like),
            )
        )

    # Geographic pre-filter with a bounding box, then precise Haversine
    if lat is not None and lng is not None:
        min_lat, max_lat, min_lng, max_lng = bounding_box(lat, lng, radius_m)
        query = query.filter(
            WaterReport.latitude >= min_lat,
            WaterReport.latitude <= max_lat,
            WaterReport.longitude >= min_lng,
            WaterReport.longitude <= max_lng,
        )

    rows = (
        query.order_by(WaterReport.created_at.desc())
        .offset(offset)
        .limit(limit)
        .all()
    )

    if lat is not None and lng is not None:
        rows = [
            r
            for r in rows
            if haversine_m(lat, lng, r.latitude, r.longitude) <= radius_m
        ]

    return [report_out(r) for r in rows]


@router.get("/mine", response_model=list[ReportOut])
def my_reports(
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
    status_filter: str | None = Query(default=None, alias="status"),
):
    """Reports submitted by the authenticated user."""
    query = (
        db.query(WaterReport)
        .options(
            joinedload(WaterReport.images),
            joinedload(WaterReport.confirmations).joinedload(ReportConfirmation.user),
            joinedload(WaterReport.author),
            joinedload(WaterReport.category),
            joinedload(WaterReport.department),
        )
        .filter(WaterReport.user_id == user.id)
    )
    if status_filter:
        if status_filter not in STATUS_VALUES:
            raise HTTPException(status_code=400, detail=f"Invalid status '{status_filter}'")
        query = query.filter(WaterReport.status == ReportStatus(status_filter))
    rows = query.order_by(WaterReport.created_at.desc()).all()
    return [report_out(r) for r in rows]


@router.get("/stats/summary", response_model=dict)
def summary(
    db: Session = Depends(get_db),
    user: User | None = Depends(get_optional_user),
    lat: float | None = Query(default=None, ge=-90, le=90),
    lng: float | None = Query(default=None, ge=-180, le=180),
    radius_m: float = Query(default=5000, gt=0, le=100_000),
):
    """Home-screen counters: total / pending / resolved / nearby."""
    total = db.query(WaterReport).count()
    resolved = db.query(WaterReport).filter(WaterReport.status == ReportStatus.RESOLVED).count()
    rejected = db.query(WaterReport).filter(WaterReport.status == ReportStatus.REJECTED).count()
    pending = total - resolved - rejected

    nearby = 0
    ref_lat, ref_lng = lat, lng
    if (ref_lat is None or ref_lng is None) and user and user.home_lat is not None:
        ref_lat, ref_lng = user.home_lat, user.home_lng
    if ref_lat is not None and ref_lng is not None:
        min_lat, max_lat, min_lng, max_lng = bounding_box(ref_lat, ref_lng, radius_m)
        candidates = (
            db.query(WaterReport)
            .filter(
                WaterReport.latitude >= min_lat,
                WaterReport.latitude <= max_lat,
                WaterReport.longitude >= min_lng,
                WaterReport.longitude <= max_lng,
            )
            .all()
        )
        nearby = sum(
            1
            for r in candidates
            if haversine_m(ref_lat, ref_lng, r.latitude, r.longitude) <= radius_m
        )

    return {
        "total_reports": total,
        "pending_reports": pending,
        "resolved_reports": resolved,
        "rejected_reports": rejected,
        "nearby_reports": nearby,
    }


@router.get("/{report_id}", response_model=ReportOut)
def get_report(report_id: int, db: Session = Depends(get_db)):
    return report_out(_get_report(db, report_id))


@router.post("", response_model=ReportOut, status_code=status.HTTP_201_CREATED)
async def create_report(
    # multipart/form-data: JSON fields + optional image file
    category_id: int = Form(...),
    title: str = Form(...),
    description: str = Form(...),
    latitude: float = Form(...),
    longitude: float = Form(...),
    location_address: str | None = Form(default=None),
    image: UploadFile | None = File(default=None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Submit a new water problem (photo optional but recommended)."""
    # Validate the JSON part with the same rules used elsewhere
    payload = ReportCreateIn(
        category_id=category_id,
        title=title.strip(),
        description=description.strip(),
        latitude=latitude,
        longitude=longitude,
        location_address=(location_address or None),
    )

    from ..models import ReportCategory

    category = (
        db.query(ReportCategory)
        .filter(ReportCategory.id == payload.category_id, ReportCategory.is_active.is_(True))
        .first()
    )
    if category is None:
        raise HTTPException(status_code=400, detail="Unknown problem category")

    if not (-90 <= payload.latitude <= 90 and -180 <= payload.longitude <= 180):
        raise HTTPException(status_code=400, detail="Invalid GPS coordinates")

    # Duplicate submission guard: same user + same category + same spot (~50 m)
    existing = (
        db.query(WaterReport)
        .filter(
            WaterReport.user_id == user.id,
            WaterReport.category_id == payload.category_id,
        )
        .all()
    )
    for r in existing:
        if haversine_m(payload.latitude, payload.longitude, r.latitude, r.longitude) < 50 and (
            r.title.lower() == payload.title.lower()
        ):
            raise HTTPException(
                status_code=409,
                detail=f"Duplicate report: {r.report_code} already covers this issue",
            )

    # Unique report code: WTR-YYYYMMDD-XXXXXX
    now = datetime.utcnow()
    code = f"WTR-{now.strftime('%Y%m%d')}-{now.microsecond % 1_000_000:06d}"
    while db.query(WaterReport).filter(WaterReport.report_code == code).first():
        now = datetime.utcnow()
        code = f"WTR-{now.strftime('%Y%m%d')}-{now.microsecond % 1_000_000:06d}"

    report = WaterReport(
        report_code=code,
        user_id=user.id,
        category_id=payload.category_id,
        title=payload.title,
        description=payload.description,
        latitude=payload.latitude,
        longitude=payload.longitude,
        location_address=payload.location_address,
        location_wkt=to_wkt(payload.latitude, payload.longitude),
        status=ReportStatus.SUBMITTED,
        created_at=now,
    )
    db.add(report)
    db.flush()

    # Optional photo
    if image is not None and image.filename:
        meta = storage.save_upload(image)
        db.add(ReportImage(report_id=report.id, **meta))

    # 1) confirm to the reporter
    notify(
        db,
        user_id=user.id,
        title="Report submitted ✔",
        body=f"Your report {code} ('{payload.title}') was received and is now Submitted.",
        ntype="SUBMITTED",
        report_id=report.id,
    )
    # 2) alert people nearby
    notify_nearby_users(
        db,
        lat=payload.latitude,
        lng=payload.longitude,
        title="New water problem nearby",
        body=f"A {category.name.lower()} was reported near you: {payload.title}",
        ntype="NEARBY",
        report_id=report.id,
        exclude_user_id=user.id,
    )

    db.commit()
    return report_out(_get_report(db, report.id))


@router.post("/{report_id}/confirm", response_model=ReportOut)
def confirm_report(
    report_id: int,
    payload: ConfirmIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Community verification - each user may confirm a report once."""
    report = _get_report(db, report_id)

    if report.user_id == user.id:
        raise HTTPException(status_code=400, detail="You cannot confirm your own report")

    already = (
        db.query(ReportConfirmation)
        .filter(
            ReportConfirmation.report_id == report_id,
            ReportConfirmation.user_id == user.id,
        )
        .first()
    )
    if already:
        raise HTTPException(
            status_code=409, detail="You have already confirmed this problem"
        )

    db.add(
        ReportConfirmation(
            report_id=report_id,
            user_id=user.id,
            comment=(payload.comment or None),
        )
    )

    # Let the reporter know the community is backing their report
    confirmations_count = len(report.confirmations) + 1
    if confirmations_count in (3, 10):
        notify(
            db,
            user_id=report.user_id,
            title="Your report is gaining support",
            body=f"{confirmations_count} neighbours confirmed '{report.title}'.",
            ntype="STATUS_CHANGED",
            report_id=report.id,
        )
    db.commit()
    return report_out(_get_report(db, report_id))


@router.delete("/{report_id}/confirm", response_model=ReportOut)
def unconfirm_report(
    report_id: int,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    report = _get_report(db, report_id)
    row = (
        db.query(ReportConfirmation)
        .filter(
            ReportConfirmation.report_id == report_id,
            ReportConfirmation.user_id == user.id,
        )
        .first()
    )
    if row is None:
        raise HTTPException(status_code=404, detail="You have not confirmed this report")
    db.delete(row)
    db.commit()
    return report_out(_get_report(db, report_id))


@router.get("/{report_id}/confirmations", response_model=list[ConfirmationOut])
def list_confirmations(report_id: int, db: Session = Depends(get_db)):
    report = _get_report(db, report_id)
    return [confirmation_out(c) for c in report.confirmations]


@router.post("/{report_id}/complete", response_model=ReportOut)
async def complete_report(
    report_id: int,
    image: UploadFile = File(...),
    comment: str | None = Form(default=None),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Reporter declares the work finished, attaching a proof photo.

    Workflow (option B): the department has been sent (status In Progress),
    the reporter uploads a photo of the fixed problem -> status moves to
    "Citizen Confirmed" and every admin is notified to review the proof and
    resolve the report. Only the reporter may do this, and only while the
    report is In Progress.
    """
    report = _get_report(db, report_id)

    if report.user_id != user.id:
        raise HTTPException(
            status_code=403,
            detail="Only the reporter can mark this report as completed",
        )
    if report.status != ReportStatus.IN_PROGRESS:
        raise HTTPException(
            status_code=409,
            detail=(
                f"This report is '{report.status.value}' - it can only be marked "
                "as completed while work is In Progress."
            ),
        )
    if image is None or not image.filename:
        raise HTTPException(
            status_code=400,
            detail="A completion photo is required as proof of the work done",
        )

    # Magic-byte validated (raises 415 for unsupported formats)
    meta = storage.save_upload(image)
    db.add(ReportImage(report_id=report.id, **meta))

    old = report.status
    report.status = ReportStatus.CITIZEN_CONFIRMED
    note = "Citizen marked the work as completed"
    if comment and comment.strip():
        note += f": {comment.strip()}"

    db.add(
        ReportHistory(
            report_id=report.id,
            actor_user_id=user.id,
            old_status=old.value,
            new_status=report.status.value,
            note=note,
        )
    )

    # 1) every admin gets a review task
    admins = (
        db.query(User)
        .filter(User.role == UserRole.ADMIN, User.is_active.isnot(False))
        .all()
    )
    for admin in admins:
        notify(
            db,
            user_id=admin.id,
            title=f"Work completion reported: {report.report_code}",
            body=(
                f"{user.full_name} says the work on '{report.title}' is done - "
                "review the proof photo and resolve."
            ),
            ntype="STATUS_CHANGED",
            report_id=report.id,
        )
    # 2) reporter gets a receipt
    notify(
        db,
        user_id=report.user_id,
        title="Completion submitted for review ✔",
        body=(
            f"Your proof photo for {report.report_code} was sent to the "
            "admin for verification."
        ),
        ntype="STATUS_CHANGED",
        report_id=report.id,
    )

    db.commit()
    return report_out(_get_report(db, report_id))


@router.get("/{report_id}/history", response_model=list[dict])
def report_history(report_id: int, db: Session = Depends(get_db)):
    """Public status timeline for a report (oldest first).

    Reports are open data, so the status history is readable by anyone; the
    report itself 404s first if it does not exist.
    """
    _get_report(db, report_id)
    rows = (
        db.query(ReportHistory)
        .filter(ReportHistory.report_id == report_id)
        .order_by(ReportHistory.created_at.asc())
        .all()
    )
    return [
        {
            "id": r.id,
            "old_status": r.old_status,
            "new_status": r.new_status,
            "note": r.note,
            "actor_user_id": r.actor_user_id,
            "created_at": r.created_at.isoformat(),
        }
        for r in rows
    ]
