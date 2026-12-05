"""Problem categories + departments reference data."""
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from ..database import get_db
from ..models import Department, ReportCategory
from ..schemas import CategoryOut, DepartmentIn, DepartmentOut

router = APIRouter(tags=["Reference data"])


@router.get("/categories", response_model=list[CategoryOut])
def list_categories(db: Session = Depends(get_db)):
    rows = (
        db.query(ReportCategory)
        .filter(ReportCategory.is_active.is_(True))
        .order_by(ReportCategory.sort_order, ReportCategory.id)
        .all()
    )
    # department_name is computed (not a model column) -> build explicitly
    return [
        CategoryOut(
            id=c.id,
            code=c.code,
            name=c.name,
            description=c.description,
            icon=c.icon,
            color=c.color,
            sort_order=c.sort_order,
            department_id=c.department_id,
            department_name=c.department.name if c.department else None,
        )
        for c in rows
    ]


@router.get("/departments", response_model=list[DepartmentOut])
def list_departments(db: Session = Depends(get_db)):
    rows = db.query(Department).order_by(Department.name).all()
    return [DepartmentOut.model_validate(d) for d in rows]


@router.post("/departments", response_model=DepartmentOut, status_code=201)
def create_department(payload: DepartmentIn, db: Session = Depends(get_db)):
    """Reference endpoint - in production restrict to admins (see /admin)."""
    if db.query(Department).filter(Department.name == payload.name).first():
        raise HTTPException(status_code=409, detail="Department already exists")
    dept = Department(**payload.model_dump())
    db.add(dept)
    db.commit()
    db.refresh(dept)
    return DepartmentOut.model_validate(dept)
