"""
Analytics endpoints: totals, category breakdown, monthly trends,
top locations, heatmap grid, resolution statistics.
"""
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, Query
from sqlalchemy import func
from sqlalchemy.orm import Session

from ..database import get_db
from ..models import (
    ReportCategory,
    ReportStatus,
    User,
    WaterReport,
)
from ..schemas import (
    AnalyticsOut,
    CategoryStat,
    LocationStat,
    MonthlyTrend,
    StatusStat,
    SummaryOut,
)
from ..security import get_optional_user
from ..services.geo import area_label, bounding_box, haversine_m

router = APIRouter(prefix="/analytics", tags=["Analytics"])


def _avg_resolution_hours(db: Session) -> float | None:
    rows = (
        db.query(WaterReport.created_at, WaterReport.resolved_at)
        .filter(WaterReport.resolved_at.isnot(None))
        .all()
    )
    if not rows:
        return None
    deltas = [(r[1] - r[0]).total_seconds() / 3600 for r in rows if r[1] and r[0]]
    if not deltas:
        return None
    return round(sum(deltas) / len(deltas), 1)


@router.get("/dashboard", response_model=AnalyticsOut)
def dashboard(
    db: Session = Depends(get_db),
    months: int = Query(default=12, ge=1, le=36),
    lat: float | None = Query(default=None, ge=-90, le=90),
    lng: float | None = Query(default=None, ge=-180, le=180),
    radius_m: float = Query(default=5000, gt=0, le=100_000),
    _user: User | None = Depends(get_optional_user),
):
    """Single payload powering the admin analytics dashboard."""
    total = db.query(WaterReport).count()
    by_status_rows = (
        db.query(WaterReport.status, func.count(WaterReport.id))
        .group_by(WaterReport.status)
        .all()
    )
    status_counts = {s.value: c for s, c in by_status_rows}
    resolved = status_counts.get(ReportStatus.RESOLVED.value, 0)
    rejected = status_counts.get(ReportStatus.REJECTED.value, 0)
    pending = total - resolved - rejected

    # --- by category (with colour from reference table) ---
    cat_rows = (
        db.query(
            ReportCategory.id,
            ReportCategory.name,
            ReportCategory.color,
            func.count(WaterReport.id),
        )
        .outerjoin(WaterReport, WaterReport.category_id == ReportCategory.id)
        .group_by(ReportCategory.id, ReportCategory.name, ReportCategory.color)
        .order_by(func.count(WaterReport.id).desc())
        .all()
    )
    by_category = [
        CategoryStat(category_id=cid, name=name, color=color, count=count)
        for cid, name, color, count in cat_rows
    ]

    # --- monthly trend (dialect-aware month truncation) ---
    since = datetime.utcnow() - timedelta(days=31 * months)
    if db.bind.dialect.name == "sqlite":
        month_expr = func.strftime("%Y-%m", WaterReport.created_at)
    else:  # SAP HANA Cloud
        month_expr = func.to_char(WaterReport.created_at, "YYYY-MM")
    month_rows = (
        db.query(month_expr, func.count(WaterReport.id))
        .filter(WaterReport.created_at >= since)
        .group_by(month_expr)
        .order_by(month_expr)
        .all()
    )
    monthly = [MonthlyTrend(month=m or "unknown", count=c) for m, c in month_rows]

    # --- top locations (aggregated by derived area label) ---
    loc_rows = (
        db.query(
            WaterReport.location_address,
            func.count(WaterReport.id),
            func.avg(WaterReport.latitude),
            func.avg(WaterReport.longitude),
        )
        .group_by(WaterReport.location_address)
        .order_by(func.count(WaterReport.id).desc())
        .limit(10)
        .all()
    )
    top_locations = [
        LocationStat(
            area=area_label(addr),
            count=c,
            latitude=round(float(la or 0), 6),
            longitude=round(float(lo or 0), 6),
        )
        for addr, c, la, lo in loc_rows
    ]

    # --- optional geo filter: recompute summary within radius ---
    summary_total, summary_pending, summary_resolved = total, pending, resolved
    summary_rejected = rejected
    nearby = 0
    if lat is not None and lng is not None:
        min_lat, max_lat, min_lng, max_lng = bounding_box(lat, lng, radius_m)
        in_box = (
            db.query(WaterReport)
            .filter(
                WaterReport.latitude >= min_lat,
                WaterReport.latitude <= max_lat,
                WaterReport.longitude >= min_lng,
                WaterReport.longitude <= max_lng,
            )
            .all()
        )
        rows = [r for r in in_box if haversine_m(lat, lng, r.latitude, r.longitude) <= radius_m]
        nearby = len(rows)
        summary_total = len(rows)
        summary_resolved = sum(1 for r in rows if r.status == ReportStatus.RESOLVED)
        summary_rejected = sum(1 for r in rows if r.status == ReportStatus.REJECTED)
        summary_pending = summary_total - summary_resolved - summary_rejected

    from ..models import ReportConfirmation

    avg_hours = _avg_resolution_hours(db)
    summary = SummaryOut(
        total_reports=summary_total,
        pending_reports=summary_pending,
        resolved_reports=summary_resolved,
        rejected_reports=summary_rejected,
        nearby_reports=nearby,
        total_users=db.query(User).count(),
        total_confirmations=db.query(ReportConfirmation).count(),
        avg_resolution_hours=avg_hours,
    )

    return AnalyticsOut(
        summary=summary,
        by_category=by_category,
        by_status=[
            StatusStat(status=s, count=c)
            for s, c in sorted(status_counts.items(), key=lambda kv: -kv[1])
        ],
        monthly_trend=monthly,
        top_locations=top_locations,
        avg_resolution_hours=avg_hours,
    )


@router.get("/heatmap", response_model=list[dict])
def heatmap(
    cell_deg: float = Query(default=0.01, gt=0.001, le=1.0),
    db: Session = Depends(get_db),
):
    """Problem distribution grid for the heatmap layer (client renders colours)."""
    rows = db.query(WaterReport.latitude, WaterReport.longitude, WaterReport.status).all()
    cells: dict[tuple[int, int], dict] = {}
    for lat, lng, st in rows:
        key = (int(lat / cell_deg), int(lng / cell_deg))
        cell = cells.setdefault(
            key,
            {
                "lat": 0.0,
                "lng": 0.0,
                "count": 0,
                "resolved": 0,
                "pending": 0,
            },
        )
        cell["lat"] += lat
        cell["lng"] += lng
        cell["count"] += 1
        if st == ReportStatus.RESOLVED:
            cell["resolved"] += 1
        elif st != ReportStatus.REJECTED:
            cell["pending"] += 1
    out = []
    for cell in cells.values():
        n = cell["count"]
        out.append(
            {
                "lat": cell["lat"] / n,
                "lng": cell["lng"] / n,
                "count": n,
                "resolved": cell["resolved"],
                "pending": cell["pending"],
            }
        )
    out.sort(key=lambda c: -c["count"])
    return out
