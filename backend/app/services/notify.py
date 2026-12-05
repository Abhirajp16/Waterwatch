"""
Notification service.

Creates in-app notification rows and (optionally) forwards a push
message through Firebase Cloud Messaging when FCM_SERVER_KEY is set.
Without FCM the app simply polls GET /api/notifications - the demo
mode therefore works with zero external credentials.
"""
from __future__ import annotations

import logging
from typing import Optional

import httpx
from sqlalchemy.orm import Session

from ..config import settings
from ..models import Notification, User

logger = logging.getLogger("water.notifications")


def notify(
    db: Session,
    *,
    user_id: int,
    title: str,
    body: str,
    ntype: str = "SYSTEM",
    report_id: Optional[int] = None,
    push: bool = True,
) -> Notification:
    """Persist an in-app notification (and try a push delivery)."""
    n = Notification(
        user_id=user_id,
        title=title,
        body=body,
        ntype=ntype,
        report_id=report_id,
    )
    db.add(n)
    db.flush()

    if push and settings.FCM_SERVER_KEY:
        user = db.get(User, user_id)
        if user and user.fcm_token:
            _send_fcm(user.fcm_token, title, body, report_id)
    return n


def _send_fcm(token: str, title: str, body: str, report_id: Optional[int]) -> None:
    """Best-effort FCM legacy-HTTP push; failures never break the API."""
    try:
        resp = httpx.post(
            "https://fcm.googleapis.com/fcm/send",
            headers={
                "Authorization": f"key={settings.FCM_SERVER_KEY}",
                "Content-Type": "application/json",
            },
            json={
                "notification": {"title": title, "body": body},
                "data": {"report_id": str(report_id or "")},
                "to": token,
            },
            timeout=5.0,
        )
        if resp.status_code >= 400:
            logger.warning("FCM push failed: %s %s", resp.status_code, resp.text[:200])
    except Exception as exc:  # network errors must not affect API responses
        logger.warning("FCM push error: %s", exc)


def notify_nearby_users(
    db: Session,
    *,
    lat: float,
    lng: float,
    title: str,
    body: str,
    ntype: str,
    report_id: int,
    radius_m: float = 3000.0,
    exclude_user_id: int,
) -> int:
    """Alert users whose saved home location is within radius_m."""
    from .geo import haversine_m

    count = 0
    users = (
        db.query(User)
        .filter(User.home_lat.isnot(None), User.home_lng.isnot(None), User.is_active.isnot(False))
        .all()
    )
    for u in users:
        if u.id == exclude_user_id:
            continue
        if haversine_m(lat, lng, u.home_lat, u.home_lng) <= radius_m:
            notify(
                db,
                user_id=u.id,
                title=title,
                body=body,
                ntype=ntype,
                report_id=report_id,
            )
            count += 1
    return count
