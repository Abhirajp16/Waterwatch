"""Pydantic request/response schemas (input validation for every endpoint)."""
from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator

from .models import ReportStatus, UserRole


# --------------------------------------------------------------------------
# Auth
# --------------------------------------------------------------------------
class RegisterIn(BaseModel):
    full_name: str = Field(min_length=2, max_length=120)
    email: EmailStr
    mobile: str = Field(min_length=7, max_length=30, pattern=r"^\+?[0-9\-\s]{7,30}$")
    password: str = Field(min_length=8, max_length=128)

    @field_validator("full_name")
    @classmethod
    def _name_not_blank(cls, v: str) -> str:
        v = v.strip()
        if len(v.split()) < 1:
            raise ValueError("Full name is required")
        return v


class LoginIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=1, max_length=128)


class ForgotPasswordIn(BaseModel):
    email: EmailStr


class ResetPasswordIn(BaseModel):
    email: EmailStr
    reset_code: str = Field(min_length=4, max_length=12)
    new_password: str = Field(min_length=8, max_length=128)


class ChangePasswordIn(BaseModel):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: "UserOut"


class UserOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    full_name: str
    email: EmailStr
    mobile: str
    role: UserRole
    avatar_url: Optional[str] = None
    home_lat: Optional[float] = None
    home_lng: Optional[float] = None
    created_at: datetime


class UserUpdateIn(BaseModel):
    full_name: Optional[str] = Field(default=None, min_length=2, max_length=120)
    mobile: Optional[str] = Field(
        default=None, pattern=r"^\+?[0-9\-\s]{7,30}$", max_length=30
    )
    avatar_url: Optional[str] = Field(default=None, max_length=500)
    home_lat: Optional[float] = Field(default=None, ge=-90, le=90)
    home_lng: Optional[float] = Field(default=None, ge=-180, le=180)
    fcm_token: Optional[str] = Field(default=None, max_length=500)


# --------------------------------------------------------------------------
# Categories / Departments
# --------------------------------------------------------------------------
class CategoryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    code: str
    name: str
    description: Optional[str] = None
    icon: Optional[str] = None
    color: str
    sort_order: int
    department_id: Optional[int] = None      # responsible department (forward target)
    department_name: Optional[str] = None


class DepartmentOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    name: str
    description: Optional[str] = None
    email: Optional[str] = None
    phone: Optional[str] = None


class DepartmentIn(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    description: Optional[str] = None
    email: Optional[EmailStr] = None
    phone: Optional[str] = Field(default=None, max_length=40)


# --------------------------------------------------------------------------
# Reports
# --------------------------------------------------------------------------
class ReportImageOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    url: str = ""  # filled by serializer helper


class ConfirmationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    user_id: int
    user_name: str = ""
    comment: Optional[str] = None
    created_at: datetime


class ReportOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    report_code: str
    user_id: int
    author_name: str = ""
    category_id: int
    category_name: str = ""
    category_code: str = ""
    category_color: str = "#1E88E5"
    category_icon: Optional[str] = None
    title: str
    description: str
    latitude: float
    longitude: float
    location_address: Optional[str] = None
    status: ReportStatus
    is_verified: bool
    is_duplicate: bool
    department_id: Optional[int] = None
    department_name: Optional[str] = None
    resolution_notes: Optional[str] = None
    resolved_at: Optional[datetime] = None
    confirmations_count: int = 0
    images: list[ReportImageOut] = []
    created_at: datetime
    updated_at: datetime


class ReportCreateIn(BaseModel):
    """JSON part of the multipart report submission (image sent separately)."""

    category_id: int
    title: str = Field(min_length=5, max_length=200)
    description: str = Field(min_length=10, max_length=4000)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    location_address: Optional[str] = Field(default=None, max_length=400)


class ReportStatusIn(BaseModel):
    status: ReportStatus
    note: Optional[str] = Field(default=None, max_length=2000)
    department_id: Optional[int] = None
    resolution_notes: Optional[str] = Field(default=None, max_length=2000)


class ReportAssignIn(BaseModel):
    department_id: int


class ReportVerifyIn(BaseModel):
    is_verified: bool = True
    note: Optional[str] = Field(default=None, max_length=1000)


class ConfirmIn(BaseModel):
    comment: Optional[str] = Field(default=None, max_length=500)


# --------------------------------------------------------------------------
# Notifications
# --------------------------------------------------------------------------
class NotificationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    title: str
    body: str
    ntype: str
    report_id: Optional[int] = None
    is_read: bool
    created_at: datetime


# --------------------------------------------------------------------------
# Analytics
# --------------------------------------------------------------------------
class SummaryOut(BaseModel):
    total_reports: int = 0
    pending_reports: int = 0      # Submitted + Under Review + In Progress
    resolved_reports: int = 0
    rejected_reports: int = 0
    nearby_reports: int = 0       # within radius of user home/current pos
    total_users: int = 0
    total_confirmations: int = 0
    avg_resolution_hours: Optional[float] = None


class CategoryStat(BaseModel):
    category_id: int
    name: str
    color: str
    count: int


class StatusStat(BaseModel):
    status: str
    count: int


class MonthlyTrend(BaseModel):
    month: str  # YYYY-MM
    count: int


class LocationStat(BaseModel):
    area: str
    count: int
    latitude: float
    longitude: float


class AnalyticsOut(BaseModel):
    summary: SummaryOut
    by_category: list[CategoryStat] = []
    by_status: list[StatusStat] = []
    monthly_trend: list[MonthlyTrend] = []
    top_locations: list[LocationStat] = []
    avg_resolution_hours: Optional[float] = None
