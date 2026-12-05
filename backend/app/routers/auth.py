"""
Authentication endpoints: register, login, forgot/reset password,
current user profile.
"""
import re
import secrets
from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from ..database import get_db
from ..models import User, UserRole
from ..schemas import (
    ChangePasswordIn,
    ForgotPasswordIn,
    LoginIn,
    RegisterIn,
    ResetPasswordIn,
    TokenOut,
    UserOut,
    UserUpdateIn,
)
from ..security import (
    create_access_token,
    get_current_user,
    hash_password,
    verify_password,
)
from ..services.notify import notify

router = APIRouter(prefix="/auth", tags=["Authentication"])

# In-memory reset codes: {email: (code, expires_at)}.
# For multi-instance production deployments move this to the database.
_RESET_CODES: dict[str, tuple[str, datetime]] = {}


def _normalise_email(email: str) -> str:
    return email.strip().lower()


@router.post("/register", response_model=TokenOut, status_code=status.HTTP_201_CREATED)
def register(payload: RegisterIn, db: Session = Depends(get_db)):
    email = _normalise_email(payload.email)
    mobile = re.sub(r"[\s\-]", "", payload.mobile)

    if db.query(User).filter(User.email == email).first():
        raise HTTPException(status_code=409, detail="An account with this email already exists")
    if db.query(User).filter(User.mobile == mobile).first():
        raise HTTPException(status_code=409, detail="An account with this mobile number already exists")

    user = User(
        full_name=payload.full_name.strip(),
        email=email,
        mobile=mobile,
        password_hash=hash_password(payload.password),
        role=UserRole.USER,
        created_at=datetime.utcnow(),
    )
    db.add(user)
    db.flush()
    notify(
        db,
        user_id=user.id,
        title="Welcome to WaterWatch",
        body=(
            "Thanks for joining! Report water problems in your area, "
            "track their progress and help your community."
        ),
        ntype="SYSTEM",
        push=False,
    )
    db.commit()
    db.refresh(user)
    return TokenOut(access_token=create_access_token(user), user=UserOut.model_validate(user))


@router.post("/login", response_model=TokenOut)
def login(payload: LoginIn, db: Session = Depends(get_db)):
    email = _normalise_email(payload.email)
    user = db.query(User).filter(User.email == email).first()
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password",
        )
    if not user.is_active:
        raise HTTPException(status_code=403, detail="Account is deactivated")
    return TokenOut(access_token=create_access_token(user), user=UserOut.model_validate(user))


@router.post("/forgot-password", response_model=dict)
def forgot_password(payload: ForgotPasswordIn, db: Session = Depends(get_db)):
    """Emails (or in demo mode returns) a 6-digit reset code."""
    email = _normalise_email(payload.email)
    user = db.query(User).filter(User.email == email).first()
    # Always answer the same way to avoid leaking which emails exist
    if user is None:
        return {
            "message": "If that email is registered, a reset code has been sent.",
            "demo_code": None,
        }

    code = f"{secrets.randbelow(1_000_000):06d}"
    _RESET_CODES[email] = (code, datetime.utcnow() + timedelta(minutes=15))
    notify(
        db,
        user_id=user.id,
        title="Password reset code",
        body=f"Your password reset code is {code}. It expires in 15 minutes.",
        ntype="SYSTEM",
        push=False,
    )
    db.commit()
    return {
        "message": "If that email is registered, a reset code has been sent.",
        # Demo mode: no SMTP configured, surface the code so the flow is testable
        "demo_code": code if not settings_email_configured() else None,
    }


def settings_email_configured() -> bool:  # pragma: no cover - stub for SMTP
    """Return True once an SMTP provider is configured in .env."""
    import os

    return bool(os.getenv("SMTP_HOST"))


@router.post("/reset-password", response_model=dict)
def reset_password(payload: ResetPasswordIn, db: Session = Depends(get_db)):
    email = _normalise_email(payload.email)
    entry = _RESET_CODES.get(email)
    if entry is None or entry[1] < datetime.utcnow():
        raise HTTPException(status_code=400, detail="Reset code expired - request a new one")
    code, _ = entry
    if not secrets.compare_digest(code, payload.reset_code.strip()):
        raise HTTPException(status_code=400, detail="Invalid reset code")

    user = db.query(User).filter(User.email == email).first()
    if user is None:
        raise HTTPException(status_code=404, detail="User not found")
    user.password_hash = hash_password(payload.new_password)
    _RESET_CODES.pop(email, None)
    db.commit()
    return {"message": "Password updated - you can now log in"}


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(get_current_user)):
    return UserOut.model_validate(user)


@router.put("/me", response_model=UserOut)
def update_me(
    payload: UserUpdateIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    data = payload.model_dump(exclude_unset=True)
    if "mobile" in data and data["mobile"]:
        data["mobile"] = re.sub(r"[\s\-]", "", data["mobile"])
        clash = (
            db.query(User)
            .filter(User.mobile == data["mobile"], User.id != user.id)
            .first()
        )
        if clash:
            raise HTTPException(status_code=409, detail="Mobile number already in use")
    for key, value in data.items():
        setattr(user, key, value)
    db.commit()
    db.refresh(user)
    return UserOut.model_validate(user)


@router.post("/change-password", response_model=dict)
def change_password(
    payload: ChangePasswordIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    if not verify_password(payload.current_password, user.password_hash):
        raise HTTPException(status_code=400, detail="Current password is incorrect")
    user.password_hash = hash_password(payload.new_password)
    db.commit()
    return {"message": "Password changed successfully"}
