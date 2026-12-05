"""Shared serialization helpers used by several routers."""
from .models import ReportConfirmation, WaterReport
from .schemas import ConfirmationOut, ReportImageOut, ReportOut
from .services.storage import public_url


def image_out(img) -> ReportImageOut:
    return ReportImageOut(id=img.id, url=public_url(img.storage_key))


def confirmation_out(c: ReportConfirmation) -> ConfirmationOut:
    return ConfirmationOut(
        id=c.id,
        user_id=c.user_id,
        user_name=c.user.full_name if c.user else "",
        comment=c.comment,
        created_at=c.created_at,
    )


def report_out(r: WaterReport, include_images: bool = True) -> ReportOut:
    """Convert a WaterReport ORM row into the API shape."""
    images = [image_out(i) for i in r.images] if include_images else []
    return ReportOut(
        id=r.id,
        report_code=r.report_code,
        user_id=r.user_id,
        author_name=r.author.full_name if r.author else "",
        category_id=r.category_id,
        category_name=r.category.name if r.category else "",
        category_code=r.category.code if r.category else "",
        category_color=r.category.color if r.category else "#1E88E5",
        category_icon=r.category.icon if r.category else None,
        title=r.title,
        description=r.description,
        latitude=r.latitude,
        longitude=r.longitude,
        location_address=r.location_address,
        status=r.status,
        is_verified=r.is_verified,
        is_duplicate=r.is_duplicate,
        department_id=r.department_id,
        department_name=r.department.name if r.department else None,
        resolution_notes=r.resolution_notes,
        resolved_at=r.resolved_at,
        confirmations_count=len(r.confirmations),
        images=images,
        created_at=r.created_at,
        updated_at=r.updated_at,
    )
