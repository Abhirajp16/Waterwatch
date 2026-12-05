"""
Admin-only endpoints (require role=admin AND an Admins row).
Manage reports: list/search, verify, update status, assign department,
delete invalid/duplicates, view history, manage departments.
"""
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import or_
from sqlalchemy.orm import Session, joinedload

from ..database import get_db
from ..models import (
    Admin,
    Department,
    ReportConfirmation,
    ReportHistory,
    ReportStatus,
    User,
    WaterReport,
)
from ..schemas import (
    DepartmentIn,
    DepartmentOut,
    ReportAssignIn,
    ReportOut,
    ReportStatusIn,
    ReportVerifyIn,
)
from ..security import get_current_admin
from ..serializers import report_out
from ..services import storage
from ..services.notify import notify

router = APIRouter(prefix="/admin", tags=["Admin"])


def _load(db: Session, report_id: int) -> WaterReport:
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


@router.get("/me", response_model=dict)
def admin_me(admin: User = Depends(get_current_admin), db: Session = Depends(get_db)):
    row = db.query(Admin).filter(Admin.user_id == admin.id).one()
    return {
        "user_id": admin.id,
        "full_name": admin.full_name,
        "email": admin.email,
        "title": row.title,
        "department": row.department.name if row.department else None,
        "can_delete_reports": row.can_delete_reports,
        "can_manage_departments": row.can_manage_departments,
    }


# --------------------------------------------------------------------------
# Report management
# --------------------------------------------------------------------------
@router.get("/reports", response_model=list[ReportOut])
def admin_list_reports(
    db: Session = Depends(get_db),
    _admin: User = Depends(get_current_admin),
    status_filter: str | None = Query(default=None, alias="status"),
    category_id: int | None = Query(default=None),
    department_id: int | None = Query(default=None),
    verified: bool | None = Query(default=None),
    q: str | None = Query(default=None, min_length=1, max_length=120),
    limit: int = Query(default=200, ge=1, le=500),
    offset: int = Query(default=0, ge=0),
):
    query = db.query(WaterReport).options(
        joinedload(WaterReport.images),
        joinedload(WaterReport.confirmations).joinedload(ReportConfirmation.user),
        joinedload(WaterReport.author),
        joinedload(WaterReport.category),
        joinedload(WaterReport.department),
    )
    if status_filter:
        try:
            query = query.filter(WaterReport.status == ReportStatus(status_filter))
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Invalid status") from exc
    if category_id:
        query = query.filter(WaterReport.category_id == category_id)
    if department_id:
        query = query.filter(WaterReport.department_id == department_id)
    if verified is not None:
        query = query.filter(WaterReport.is_verified.is_(verified))
    if q:
        like = f"%{q.strip()}%"
        query = query.filter(
            or_(
                WaterReport.title.ilike(like),
                WaterReport.report_code.ilike(like),
                WaterReport.location_address.ilike(like),
                WaterReport.description.ilike(like),
                WaterReport.author.has(User.full_name.ilike(like)),
            )
        )
    rows = (
        query.order_by(WaterReport.created_at.desc()).offset(offset).limit(limit).all()
    )
    return [report_out(r) for r in rows]


@router.patch("/reports/{report_id}/status", response_model=ReportOut)
def update_status(
    report_id: int,
    payload: ReportStatusIn,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Change status, optionally attach/replace the assigned department."""
    report = _load(db, report_id)
    old = report.status

    report.status = payload.status
    if payload.department_id is not None:
        dept = db.get(Department, payload.department_id)
        if dept is None:
            raise HTTPException(status_code=400, detail="Unknown department")
        report.department_id = dept.id

    if payload.status == ReportStatus.RESOLVED:
        report.resolved_at = datetime.utcnow()
        if payload.resolution_notes:
            report.resolution_notes = payload.resolution_notes
    if payload.status == ReportStatus.REJECTED:
        report.resolved_at = None

    db.add(
        ReportHistory(
            report_id=report.id,
            actor_user_id=admin.id,
            old_status=old.value,
            new_status=payload.status.value,
            note=payload.note,
        )
    )

    # Notify the reporter
    notify(
        db,
        user_id=report.user_id,
        title=f"Report {report.report_code}: {payload.status.value}",
        body=(
            (payload.note or f"Your report '{report.title}' is now {payload.status.value}.")
        ),
        ntype="RESOLVED" if payload.status == ReportStatus.RESOLVED else "STATUS_CHANGED",
        report_id=report.id,
    )
    db.commit()
    return report_out(_load(db, report_id))


@router.patch("/reports/{report_id}/verify", response_model=ReportOut)
def verify_report(
    report_id: int,
    payload: ReportVerifyIn,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Mark a report as officially verified (or withdraw verification)."""
    report = _load(db, report_id)
    report.is_verified = payload.is_verified
    db.add(
        ReportHistory(
            report_id=report.id,
            actor_user_id=admin.id,
            old_status=report.status.value,
            new_status=report.status.value,
            note=payload.note
            or ("Verified by authority" if payload.is_verified else "Verification removed"),
        )
    )
    if payload.is_verified and report.status == ReportStatus.SUBMITTED:
        report.status = ReportStatus.UNDER_REVIEW
        notify(
            db,
            user_id=report.user_id,
            title=f"Report {report.report_code} under review",
            body=f"Authorities verified '{report.title}' - our team is reviewing it.",
            ntype="REVIEWED",
            report_id=report.id,
        )
    db.commit()
    return report_out(_load(db, report_id))


@router.patch("/reports/{report_id}/assign", response_model=ReportOut)
def assign_report(
    report_id: int,
    payload: ReportAssignIn,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    report = _load(db, report_id)
    dept = db.get(Department, payload.department_id)
    if dept is None:
        raise HTTPException(status_code=400, detail="Unknown department")
    report.department_id = dept.id
    if report.status == ReportStatus.SUBMITTED:
        report.status = ReportStatus.UNDER_REVIEW
    db.add(
        ReportHistory(
            report_id=report.id,
            actor_user_id=admin.id,
            old_status=None,
            new_status=report.status.value,
            note=f"Assigned to {dept.name}",
        )
    )
    notify(
        db,
        user_id=report.user_id,
        title=f"Report {report.report_code} assigned",
        body=f"'{report.title}' was assigned to {dept.name}.",
        ntype="STATUS_CHANGED",
        report_id=report.id,
    )
    db.commit()
    return report_out(_load(db, report_id))


@router.patch("/reports/{report_id}/forward", response_model=ReportOut)
def forward_report(
    report_id: int,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """One-click "confirm & send": verify the report and forward it to the
    department responsible for its category.

    Example: a Blocked drainage report is confirmed by the admin and sent
    straight to the Sewerage & Drainage Dept. (status -> In Progress).
    """
    report = _load(db, report_id)
    category = report.category
    dept = category.department if category is not None else None

    if dept is None:
        raise HTTPException(
            status_code=400,
            detail=(
                f"No department is linked to category "
                f"'{category.name if category else '?'}' - set one first."
            ),
        )

    old = report.status
    report.is_verified = True
    report.department_id = dept.id
    if report.status in (ReportStatus.SUBMITTED, ReportStatus.UNDER_REVIEW):
        report.status = ReportStatus.IN_PROGRESS

    db.add(
        ReportHistory(
            report_id=report.id,
            actor_user_id=admin.id,
            old_status=old.value,
            new_status=report.status.value,
            note=(
                f"Confirmed and sent to {dept.name} "
                f"(category: {category.name if category else 'n/a'})"
            ),
        )
    )
    notify(
        db,
        user_id=report.user_id,
        title=f"Report {report.report_code} confirmed & forwarded",
        body=(
            f"Your report '{report.title}' was confirmed and sent to "
            f"{dept.name}."
        ),
        ntype="STATUS_CHANGED",
        report_id=report.id,
    )
    db.commit()
    return report_out(_load(db, report_id))


@router.delete("/reports/{report_id}", response_model=dict)
def delete_report(
    report_id: int,
    reason: str = Query(default="Invalid or duplicate", max_length=500),
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    report = _load(db, report_id)
    # Check per-admin permission
    admin_row = db.query(Admin).filter(Admin.user_id == admin.id).one()
    if not admin_row.can_delete_reports:
        raise HTTPException(status_code=403, detail="You may not delete reports")

    if report.user_id != admin.id:
        notify(
            db,
            user_id=report.user_id,
            title=f"Report {report.report_code} removed",
            body=f"Your report was removed by a moderator: {reason}",
            ntype="SYSTEM",
            report_id=None,
        )
    # delete stored photos first
    for img in list(report.images):
        storage.delete_upload(img.storage_key)
    db.delete(report)
    db.commit()
    return {"deleted": True, "report_id": report_id, "reason": reason}


@router.get("/reports/{report_id}/history", response_model=list[dict])
def report_history(
    report_id: int,
    db: Session = Depends(get_db),
    _admin: User = Depends(get_current_admin),
):
    rows = (
        db.query(ReportHistory)
        .filter(ReportHistory.report_id == report_id)
        .order_by(ReportHistory.created_at.desc())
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


# --------------------------------------------------------------------------
# Departments management
# --------------------------------------------------------------------------
@router.get("/departments", response_model=list[DepartmentOut])
def admin_departments(
    db: Session = Depends(get_db), _admin: User = Depends(get_current_admin)
):
    return [DepartmentOut.model_validate(d) for d in db.query(Department).all()]


@router.post("/departments", response_model=DepartmentOut, status_code=201)
def create_department(
    payload: DepartmentIn,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    admin_row = db.query(Admin).filter(Admin.user_id == admin.id).one()
    if not admin_row.can_manage_departments:
        raise HTTPException(status_code=403, detail="Not allowed to manage departments")
    if db.query(Department).filter(Department.name == payload.name).first():
        raise HTTPException(status_code=409, detail="Department already exists")
    dept = Department(**payload.model_dump())
    db.add(dept)
    db.commit()
    db.refresh(dept)
    return DepartmentOut.model_validate(dept)


def _manage_check(admin: User, db: Session) -> Admin:
    admin_row = db.query(Admin).filter(Admin.user_id == admin.id).one()
    if not admin_row.can_manage_departments:
        raise HTTPException(status_code=403, detail="Not allowed to manage departments")
    return admin_row


@router.put("/departments/{department_id}", response_model=DepartmentOut)
def update_department(
    department_id: int,
    payload: DepartmentIn,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    _manage_check(admin, db)
    dept = db.get(Department, department_id)
    if dept is None:
        raise HTTPException(status_code=404, detail="Department not found")
    clash = (
        db.query(Department)
        .filter(Department.name == payload.name, Department.id != department_id)
        .first()
    )
    if clash:
        raise HTTPException(status_code=409, detail="Department already exists")
    for key, value in payload.model_dump().items():
        setattr(dept, key, value)
    db.commit()
    db.refresh(dept)
    return DepartmentOut.model_validate(dept)


@router.delete("/departments/{department_id}", response_model=dict)
def delete_department(
    department_id: int,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    _manage_check(admin, db)
    dept = db.get(Department, department_id)
    if dept is None:
        raise HTTPException(status_code=404, detail="Department not found")
    # Keep reports: null out the assignment, drop the row.
    db.query(WaterReport).filter(WaterReport.department_id == department_id).update(
        {"department_id": None}
    )
    db.delete(dept)
    db.commit()
    return {"message": "Department removed"}


# --------------------------------------------------------------------------
# Users overview (admin)
# --------------------------------------------------------------------------
@router.get("/users", response_model=list[dict])
def list_users(
    db: Session = Depends(get_db),
    _admin: User = Depends(get_current_admin),
    q: str | None = Query(default=None, max_length=120),
):
    query = db.query(User)
    if q:
        like = f"%{q.strip()}%"
        query = query.filter(
            or_(User.full_name.ilike(like), User.email.ilike(like), User.mobile.ilike(like))
        )
    users = query.order_by(User.created_at.desc()).limit(200).all()
    return [
        {
            "id": u.id,
            "full_name": u.full_name,
            "email": u.email,
            "mobile": u.mobile,
            "role": u.role.value,
            "is_active": u.is_active,
            "created_at": u.created_at.isoformat(),
            "report_count": db.query(WaterReport).filter(WaterReport.user_id == u.id).count(),
        }
        for u in users
    ]


@router.patch("/users/{user_id}/toggle", response_model=dict)
def toggle_user(
    user_id: int,
    admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    if user_id == admin.id:
        raise HTTPException(status_code=400, detail="You cannot deactivate yourself")
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=404, detail="User not found")
    user.is_active = not user.is_active
    db.commit()
    return {"user_id": user.id, "is_active": user.is_active}
