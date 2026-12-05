"""
SQLAlchemy ORM models.

Tables (spec section 13):
  1. Users                 6. Notifications
  2. Water_Reports         7. Admins
  3. Report_Images         8. Report_History
  4. Report_Categories     9. Departments
  5. Report_Confirmations

Spatial data: latitude / longitude are stored on Water_Reports together
with an ST_Point-friendly WKT string so SAP HANA Cloud can run native
ST_ spatial functions (ST_Distance, ST_Contains...) when deployed there.
"""
import enum
from datetime import datetime

from sqlalchemy import (
    Boolean,
    DateTime,
    Enum,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from .database import Base


# --------------------------------------------------------------------------
# Enums
# --------------------------------------------------------------------------
class ReportStatus(str, enum.Enum):
    SUBMITTED = "Submitted"
    UNDER_REVIEW = "Under Review"
    IN_PROGRESS = "In Progress"
    CITIZEN_CONFIRMED = "Citizen Confirmed"  # reporter uploaded proof the work is done
    RESOLVED = "Resolved"
    REJECTED = "Rejected"


class UserRole(str, enum.Enum):
    USER = "user"
    ADMIN = "admin"


# --------------------------------------------------------------------------
# 9. Departments
# --------------------------------------------------------------------------
class Department(Base):
    __tablename__ = "Departments"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    name: Mapped[str] = mapped_column(String(120), unique=True, nullable=False)
    description: Mapped[str | None] = mapped_column(Text)
    email: Mapped[str | None] = mapped_column(String(160))
    phone: Mapped[str | None] = mapped_column(String(40))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    reports: Mapped[list["WaterReport"]] = relationship(back_populates="department")


# --------------------------------------------------------------------------
# 1. Users
# --------------------------------------------------------------------------
class User(Base):
    __tablename__ = "Users"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    full_name: Mapped[str] = mapped_column(String(120), nullable=False)
    email: Mapped[str] = mapped_column(String(160), unique=True, nullable=False, index=True)
    mobile: Mapped[str] = mapped_column(String(30), unique=True, nullable=False, index=True)
    password_hash: Mapped[str] = mapped_column(String(255), nullable=False)
    role: Mapped[UserRole] = mapped_column(Enum(UserRole), default=UserRole.USER, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    avatar_url: Mapped[str | None] = mapped_column(String(500))
    home_lat: Mapped[float | None] = mapped_column(Float)   # used for "nearby" alerts
    home_lng: Mapped[float | None] = mapped_column(Float)
    fcm_token: Mapped[str | None] = mapped_column(String(500))  # push notification token
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=datetime.utcnow, onupdate=datetime.utcnow
    )

    reports: Mapped[list["WaterReport"]] = relationship(back_populates="author")
    confirmations: Mapped[list["ReportConfirmation"]] = relationship(back_populates="user")
    notifications: Mapped[list["Notification"]] = relationship(back_populates="user")

    def __repr__(self) -> str:  # pragma: no cover
        return f"<User {self.email} ({self.role.value})>"


# --------------------------------------------------------------------------
# 7. Admins (admin profile linked 1-1 with a User that has role=admin)
# --------------------------------------------------------------------------
class Admin(Base):
    __tablename__ = "Admins"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("Users.id", ondelete="CASCADE"), unique=True, nullable=False
    )
    title: Mapped[str | None] = mapped_column(String(120))          # e.g. "Water Board Operator"
    department_id: Mapped[int | None] = mapped_column(
        ForeignKey("Departments.id", ondelete="SET NULL")
    )
    can_delete_reports: Mapped[bool] = mapped_column(Boolean, default=True)
    can_manage_departments: Mapped[bool] = mapped_column(Boolean, default=False)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    user: Mapped[User] = relationship()
    department: Mapped[Department | None] = relationship()


# --------------------------------------------------------------------------
# 4. Report_Categories
# --------------------------------------------------------------------------
class ReportCategory(Base):
    __tablename__ = "Report_Categories"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    code: Mapped[str] = mapped_column(String(40), unique=True, nullable=False)  # PIPELINE_LEAKAGE
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    description: Mapped[str | None] = mapped_column(Text)
    icon: Mapped[str | None] = mapped_column(String(60))   # material icon name
    color: Mapped[str] = mapped_column(String(9), default="#1E88E5")  # marker colour
    sort_order: Mapped[int] = mapped_column(Integer, default=0)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)
    # Department responsible for this category - the target of the admin
    # "confirm & send" action (e.g. Blocked drainage -> Sewerage Dept.)
    department_id: Mapped[int | None] = mapped_column(
        ForeignKey("Departments.id", ondelete="SET NULL")
    )

    reports: Mapped[list["WaterReport"]] = relationship(back_populates="category")
    department: Mapped[Department | None] = relationship()


# --------------------------------------------------------------------------
# 2. Water_Reports
# --------------------------------------------------------------------------
class WaterReport(Base):
    __tablename__ = "Water_Reports"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    report_code: Mapped[str] = mapped_column(String(32), unique=True, nullable=False, index=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("Users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    category_id: Mapped[int] = mapped_column(
        ForeignKey("Report_Categories.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    title: Mapped[str] = mapped_column(String(200), nullable=False)
    description: Mapped[str] = mapped_column(Text, nullable=False)

    # --- Geospatial ----------------------------------------------------
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    location_address: Mapped[str | None] = mapped_column(String(400))
    # WKT representation for SAP HANA Cloud ST_ spatial functions
    location_wkt: Mapped[str | None] = mapped_column(String(120))

    status: Mapped[ReportStatus] = mapped_column(
        Enum(ReportStatus), default=ReportStatus.SUBMITTED, nullable=False, index=True
    )
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False)  # admin verified
    is_duplicate: Mapped[bool] = mapped_column(Boolean, default=False)
    department_id: Mapped[int | None] = mapped_column(
        ForeignKey("Departments.id", ondelete="SET NULL")
    )

    resolution_notes: Mapped[str | None] = mapped_column(Text)
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime)
    created_at: Mapped[datetime] = mapped_column(
        DateTime, default=datetime.utcnow, index=True
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime, default=datetime.utcnow, onupdate=datetime.utcnow
    )

    author: Mapped[User] = relationship(back_populates="reports")
    category: Mapped[ReportCategory] = relationship(back_populates="reports")
    department: Mapped[Department | None] = relationship(back_populates="reports")
    images: Mapped[list["ReportImage"]] = relationship(
        back_populates="report", cascade="all, delete-orphan"
    )
    confirmations: Mapped[list["ReportConfirmation"]] = relationship(
        back_populates="report", cascade="all, delete-orphan"
    )
    history: Mapped[list["ReportHistory"]] = relationship(
        back_populates="report", cascade="all, delete-orphan"
    )

    __table_args__ = (
        Index("ix_reports_lat_lng", "latitude", "longitude"),
        Index("ix_reports_status_created", "status", "created_at"),
        # Prevent the same user double-posting the identical issue at the same spot
        UniqueConstraint(
            "user_id", "category_id", "title", name="uq_report_dedupe"
        ),
    )


# --------------------------------------------------------------------------
# 3. Report_Images
# --------------------------------------------------------------------------
class ReportImage(Base):
    __tablename__ = "Report_Images"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    report_id: Mapped[int] = mapped_column(
        ForeignKey("Water_Reports.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # Stored file name inside settings.UPLOAD_DIR (never user-supplied path)
    storage_key: Mapped[str] = mapped_column(String(255), nullable=False)
    original_name: Mapped[str | None] = mapped_column(String(255))
    content_type: Mapped[str | None] = mapped_column(String(100))
    size_bytes: Mapped[int | None] = mapped_column(Integer)
    uploaded_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    report: Mapped[WaterReport] = relationship(back_populates="images")


# --------------------------------------------------------------------------
# 5. Report_Confirmations  (community verification - one per user per report)
# --------------------------------------------------------------------------
class ReportConfirmation(Base):
    __tablename__ = "Report_Confirmations"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    report_id: Mapped[int] = mapped_column(
        ForeignKey("Water_Reports.id", ondelete="CASCADE"), nullable=False, index=True
    )
    user_id: Mapped[int] = mapped_column(
        ForeignKey("Users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    comment: Mapped[str | None] = mapped_column(String(500))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    report: Mapped[WaterReport] = relationship(back_populates="confirmations")
    user: Mapped[User] = relationship(back_populates="confirmations")

    __table_args__ = (
        UniqueConstraint("report_id", "user_id", name="uq_confirmation_once"),
    )


# --------------------------------------------------------------------------
# 6. Notifications
# --------------------------------------------------------------------------
class Notification(Base):
    __tablename__ = "Notifications"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("Users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    title: Mapped[str] = mapped_column(String(200), nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    # SUBMITTED | REVIEWED | STATUS_CHANGED | RESOLVED | NEARBY | SYSTEM
    ntype: Mapped[str] = mapped_column(String(40), default="SYSTEM", index=True)
    report_id: Mapped[int | None] = mapped_column(
        ForeignKey("Water_Reports.id", ondelete="CASCADE")
    )
    is_read: Mapped[bool] = mapped_column(Boolean, default=False, index=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow, index=True)

    user: Mapped[User] = relationship(back_populates="notifications")


# --------------------------------------------------------------------------
# 8. Report_History  (audit trail of status changes / assignments)
# --------------------------------------------------------------------------
class ReportHistory(Base):
    __tablename__ = "Report_History"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    report_id: Mapped[int] = mapped_column(
        ForeignKey("Water_Reports.id", ondelete="CASCADE"), nullable=False, index=True
    )
    actor_user_id: Mapped[int | None] = mapped_column(
        ForeignKey("Users.id", ondelete="SET NULL")
    )
    old_status: Mapped[str | None] = mapped_column(String(40))
    new_status: Mapped[str | None] = mapped_column(String(40))
    note: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=datetime.utcnow)

    report: Mapped[WaterReport] = relationship(back_populates="history")
