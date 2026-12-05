"""
Demo-mode seed data: categories, departments, demo users and a batch of
sample reports so the app is fully usable without SAP HANA credentials.
Runs automatically when the database is empty and DEMO_MODE=True.
"""
from datetime import datetime, timedelta

from .database import SessionLocal
from .models import (
    Admin,
    Department,
    ReportCategory,
    ReportConfirmation,
    ReportImage,
    ReportStatus,
    User,
    UserRole,
    WaterReport,
)
from .security import hash_password
from .services.geo import to_wkt

CATEGORIES = [
    ("PIPELINE_LEAKAGE", "Water pipeline leakage", "Burst or leaking water pipes", "plumbing", "#E53935", 1),
    ("WATER_SHORTAGE", "Water shortage", "No / low water supply in the area", "water_drop", "#FB8C00", 2),
    ("CONTAMINATED_WATER", "Dirty or contaminated water", "Muddy, smelly or unsafe water", "science", "#8E24AA", 3),
    ("OPEN_MANHOLE", "Open water manholes", "Uncovered or damaged manholes", "construction", "#FDD835", 4),
    ("FLOODING", "Flooding or water overflow", "Street flooding / overflowing drains", "flood", "#00ACC1", 5),
    ("DAMAGED_INFRASTRUCTURE", "Damaged water infrastructure", "Broken hydrants, valves, meters", "hardware", "#6D4C41", 6),
    ("BLOCKED_DRAINAGE", "Blocked drainage", "Clogged drains causing stagnation", "grain", "#43A047", 7),
]

DEPARTMENTS = [
    ("Water Supply Board", "Maintains potable water distribution network", "contact@waterboard.gov", "+91-40-1234567"),
    ("Sewerage & Drainage Dept.", "Storm water drains and sewerage", "drains@waterboard.gov", "+91-40-1234568"),
    ("Municipal Corporation", "General civic infrastructure and roads", "info@municipal.gov", "+91-40-1234569"),
]

# Demo accounts (also documented in README)
DEMO_USERS = [
    # (name, email, mobile, password, role, home_lat, home_lng)
    ("Demo Citizen", "citizen@demo.com", "+919000000001", "Password@123", UserRole.USER, 17.3850, 78.4867),
    ("Asha Rao", "asha@demo.com", "+919000000002", "Password@123", UserRole.USER, 17.4000, 78.4700),
    ("Ravi Kumar", "ravi@demo.com", "+919000000003", "Password@123", UserRole.USER, 17.3700, 78.5000),
    ("Admin Officer", "admin@demo.com", "+919000000009", "Admin@123", UserRole.ADMIN, 17.3850, 78.4867),
]

# Sample reports: (user_idx, category_idx, title, description, lat, lng, address, status, hours_ago)
SAMPLE_REPORTS = [
    (1, 0, "Pipeline leak near Ameerpet junction", "Clean water is gushing out of a broken pipeline near the bus stop, wasting thousands of litres daily.", 17.4375, 78.4483, "Ameerpet Junction, Hyderabad, Telangana", ReportStatus.IN_PROGRESS, 72),
    (1, 4, "Street flooding after light rain", "The underpass floods even with 10 minutes of rain, blocking traffic for hours.", 17.4400, 78.4500, "Sanath Nagar, Hyderabad, Telangana", ReportStatus.UNDER_REVIEW, 50),
    (2, 1, "No water supply for 3 days", "Whole street has had zero water pressure since Monday morning.", 17.3700, 78.5000, "LB Nagar, Hyderabad, Telangana", ReportStatus.SUBMITTED, 20),
    (2, 2, "Contaminated water - brown colour", "Tap water is brown and smells of sewage since yesterday. Children are falling sick.", 17.3720, 78.5030, "Chaitanyapuri, Hyderabad, Telangana", ReportStatus.UNDER_REVIEW, 30),
    (3, 3, "Open manhole in front of school", "Cover of a water manhole is missing near the primary school gate - very dangerous for kids.", 17.4100, 78.4600, "Moosapet, Hyderabad, Telangana", ReportStatus.SUBMITTED, 8),
    (3, 6, "Blocked drain stagnating water", "Drain is completely clogged with plastic, stagnant water is breeding mosquitoes.", 17.4150, 78.4650, "Balanagar, Hyderabad, Telangana", ReportStatus.SUBMITTED, 5),
    (1, 5, "Damaged fire hydrant leaking", "Hydrant valve is damaged and leaking continuously onto the road.", 17.4300, 78.4700, "Srinivasa Nagar, Hyderabad, Telangana", ReportStatus.RESOLVED, 120),
    (2, 0, "Small leak at park tap", "Public park tap never closes fully, pool of water around it.", 17.3650, 78.4900, "Saroor Nagar Park, Hyderabad, Telangana", ReportStatus.RESOLVED, 150),
    (3, 4, "Drainage overflow onto footpath", "Sewage water overflowing from manhole onto the walking path every evening.", 17.4200, 78.4800, "Kukatpally, Hyderabad, Telangana", ReportStatus.IN_PROGRESS, 60),
    (1, 1, "Low water pressure in apartments", "Upper floors get almost no water in the mornings for the past week.", 17.4450, 78.4400, "Pragathi Nagar, Hyderabad, Telangana", ReportStatus.SUBMITTED, 12),
    (2, 2, "Muddy water in drinking taps", "Since pipe repair work, all taps dispense muddy water.", 17.3800, 78.5100, "Dilsukhnagar, Hyderabad, Telangana", ReportStatus.REJECTED, 200),
    (3, 6, "Clogged storm drain near market", "Vegetable waste blocking the drain completely; waterlogging during rains.", 17.4500, 78.4300, "Madinaguda, Hyderabad, Telangana", ReportStatus.UNDER_REVIEW, 40),
    (1, 3, "Manhole cover broken", "Concrete rim of the water manhole has collapsed, hole is open.", 17.3900, 78.4750, "A. S. Rao Nagar, Hyderabad, Telangana", ReportStatus.IN_PROGRESS, 90),
    (2, 5, "Rusted valve chamber flooding", "Valve chamber under the footpath is leaking and the pavement is sinking.", 17.3600, 78.4800, "Uppal, Hyderabad, Telangana", ReportStatus.SUBMITTED, 3),
    (3, 0, "Burst pipe wasting water at night", "Loud leak reported at night; water flows into the storm drain.", 17.4350, 78.4550, "S.R. Nagar, Hyderabad, Telangana", ReportStatus.RESOLVED, 100),
]


# Category code -> department that handles it (admin "confirm & send" target)
CATEGORY_DEPARTMENT = {
    "PIPELINE_LEAKAGE": "Water Supply Board",
    "WATER_SHORTAGE": "Water Supply Board",
    "CONTAMINATED_WATER": "Water Supply Board",
    "OPEN_MANHOLE": "Municipal Corporation",
    "FLOODING": "Sewerage & Drainage Dept.",
    "DAMAGED_INFRASTRUCTURE": "Municipal Corporation",
    "BLOCKED_DRAINAGE": "Sewerage & Drainage Dept.",
}


def assign_default_departments(db=None) -> int:
    """Link every category to its responsible department (idempotent).

    Runs at startup so existing databases get the mapping too.
    Returns the number of categories updated.
    """
    own = db is None
    db = db or SessionLocal()
    try:
        depts = {d.name: d.id for d in db.query(Department).all()}
        updated = 0
        rows = (
            db.query(ReportCategory)
            .filter(ReportCategory.department_id.is_(None))
            .all()
        )
        for cat in rows:
            target = depts.get(CATEGORY_DEPARTMENT.get(cat.code, ""))
            if target is not None:
                cat.department_id = target
                updated += 1
        if updated:
            db.commit()
        return updated
    finally:
        if own:
            db.close()


def seed_if_empty() -> None:
    """Populate reference + demo data only when the DB has no users."""
    db = SessionLocal()
    try:
        if db.query(User).first() is not None:
            return  # already seeded

        # --- categories ---
        cat_ids = []
        for code, name, desc, icon, color, order in CATEGORIES:
            c = ReportCategory(
                code=code, name=name, description=desc, icon=icon, color=color,
                sort_order=order,
            )
            db.add(c)
            db.flush()
            cat_ids.append(c.id)

        # --- departments ---
        dept_ids = []
        for name, desc, email, phone in DEPARTMENTS:
            d = Department(name=name, description=desc, email=email, phone=phone)
            db.add(d)
            db.flush()
            dept_ids.append(d.id)

        # --- users ---
        user_ids = []
        admin_user_id = None
        for name, email, mobile, pwd, role, lat, lng in DEMO_USERS:
            u = User(
                full_name=name,
                email=email,
                mobile=mobile,
                password_hash=hash_password(pwd),
                role=role,
                home_lat=lat,
                home_lng=lng,
                created_at=datetime.utcnow() - timedelta(days=30),
            )
            db.add(u)
            db.flush()
            user_ids.append(u.id)
            if role == UserRole.ADMIN:
                admin_user_id = u.id
                db.add(
                    Admin(
                        user_id=u.id,
                        title="Assistant Engineer, Water Board",
                        department_id=dept_ids[0],
                        can_delete_reports=True,
                        can_manage_departments=True,
                    )
                )

        # --- sample reports ---
        now = datetime.utcnow()
        for u_idx, c_idx, title, desc, lat, lng, addr, status, hours_ago in SAMPLE_REPORTS:
            created = now - timedelta(hours=hours_ago)
            code = f"WTR-{created.strftime('%Y%m%d')}-{abs(hash(title)) % 1_000_000:06d}"
            r = WaterReport(
                report_code=code,
                user_id=user_ids[u_idx],
                category_id=cat_ids[c_idx],
                title=title,
                description=desc,
                latitude=lat,
                longitude=lng,
                location_address=addr,
                location_wkt=to_wkt(lat, lng),
                status=status,
                is_verified=status != ReportStatus.SUBMITTED,
                department_id=dept_ids[c_idx % len(dept_ids)],
                created_at=created,
                updated_at=created,
                resolved_at=(created + timedelta(hours=24)) if status == ReportStatus.RESOLVED else None,
                resolution_notes=("Repair completed by field team" if status == ReportStatus.RESOLVED else None),
            )
            db.add(r)
            db.flush()
            # A couple of community confirmations on the older reports
            if hours_ago > 24:
                for uid in user_ids:
                    if uid != r.user_id and abs(hash(str(r.id) + str(uid))) % 3 == 0:
                        db.add(ReportConfirmation(report_id=r.id, user_id=uid))

        db.commit()
        print(
            f"[seed] Demo data loaded: {len(CATEGORIES)} categories, "
            f"{len(DEPARTMENTS)} departments, {len(DEMO_USERS)} users, "
            f"{len(SAMPLE_REPORTS)} reports"
        )
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()
