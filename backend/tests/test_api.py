"""End-to-end smoke test of every backend flow (run with pytest)."""
import io
import os
import sys

import pytest
from fastapi.testclient import TestClient

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app.main import app  # noqa: E402

client = TestClient(app)

ADMIN = {"email": "admin@demo.com", "password": "Admin@123"}
CITIZEN = {"email": "citizen@demo.com", "password": "Password@123"}

# 1x1 red PNG
PNG = (
    b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01"
    b"\x08\x02\x00\x00\x00\x90wS\xde\x00\x00\x00\x0cIDATx\x9cc\xf8\xcf"
    b"\xc0\x00\x00\x00\x03\x00\x01\x00\x00\x00\x00IEND\xaeB`\x82"
)


def login(creds):
    r = client.post("/api/auth/login", json=creds)
    assert r.status_code == 200, r.text
    body = r.json()
    return {"Authorization": f"Bearer {body['access_token']}"}


def test_health_and_root():
    assert client.get("/health").json()["status"] == "ok"
    root = client.get("/").json()
    assert "database" in root


def test_register_login_me():
    import uuid

    email = f"test.{uuid.uuid4().hex[:8]}@example.com"
    r = client.post(
        "/api/auth/register",
        json={
            "full_name": "Test Person",
            "email": email,
            "mobile": f"+919{uuid.uuid4().int % 10_000_000_0:09d}",
            "password": "TestPass@123",
        },
    )
    assert r.status_code == 201, r.text
    h = login({"email": email, "password": "TestPass@123"})
    me = client.get("/api/auth/me", headers=h).json()
    assert me["full_name"] == "Test Person"
    # duplicate registration rejected
    r2 = client.post(
        "/api/auth/register",
        json={
            "full_name": "Test Person",
            "email": email,
            "mobile": "+919876543210",
            "password": "TestPass@123",
        },
    )
    assert r2.status_code == 409


def test_forgot_reset_password():
    r = client.post("/api/auth/forgot-password", json={"email": "citizen@demo.com"})
    assert r.status_code == 200
    code = r.json()["demo_code"]
    assert code and len(code) == 6
    r2 = client.post(
        "/api/auth/reset-password",
        json={
            "email": "citizen@demo.com",
            "reset_code": code,
            "new_password": "NewPass@1234",
        },
    )
    assert r2.status_code == 200, r2.text
    h = login({"email": "citizen@demo.com", "password": "NewPass@1234"})
    assert h
    # wrong code must fail (well-formed but incorrect)
    r3 = client.post(
        "/api/auth/reset-password",
        json={
            "email": "citizen@demo.com",
            "reset_code": "999999",
            "new_password": "Password@123",
        },
    )
    assert r3.status_code == 400
    # change password back via change-password endpoint
    rc = client.post(
        "/api/auth/change-password",
        json={"current_password": "NewPass@1234", "new_password": "Password@123"},
        headers=h,
    )
    assert rc.status_code == 200, rc.text


def test_categories_and_reports_list():
    cats = client.get("/api/categories").json()
    assert len(cats) == 7, cats
    reports = client.get("/api/reports").json()
    assert len(reports) >= 10
    assert all("report_code" in r for r in reports)
    # filter by category
    only_leak = client.get("/api/reports", params={"category_id": cats[0]["id"]}).json()
    assert all(r["category_id"] == cats[0]["id"] for r in only_leak)
    # search
    found = client.get("/api/reports", params={"q": "Ameerpet"}).json()
    assert len(found) >= 1
    # detail
    detail = client.get(f"/api/reports/{reports[0]['id']}").json()
    assert detail["id"] == reports[0]["id"]
    # invalid status
    assert client.get("/api/reports", params={"status": "Bogus"}).status_code == 400


def test_create_report_with_image_and_summary():
    import uuid

    h = login(CITIZEN)
    cats = client.get("/api/categories").json()
    suffix = uuid.uuid4().hex[:6]
    data = {
        "category_id": str(cats[1]["id"]),
        "title": f"Fresh test shortage report {suffix}",
        "description": "No water in our lane since morning, tanker never arrives.",
        "latitude": "17.3950",
        "longitude": "78.4920",
        "location_address": "Somajiguda, Hyderabad, Telangana",
    }
    r = client.post(
        "/api/reports",
        data=data,
        files={"image": ("photo.png", io.BytesIO(PNG), "image/png")},
        headers=h,
    )
    assert r.status_code == 201, r.text
    rep = r.json()
    assert rep["report_code"].startswith("WTR-")
    assert len(rep["images"]) == 1
    assert rep["images"][0]["url"].startswith("/api/images/")
    # image is served back
    img = client.get(rep["images"][0]["url"])
    assert img.status_code == 200 and img.content[:4] == b"\x89PNG"

    # summary reflects it
    s = client.get("/api/reports/stats/summary", headers=h).json()
    assert s["total_reports"] >= 16

    # duplicate submission blocked (same title + spot)
    r2 = client.post("/api/reports", data=data, headers=h)
    assert r2.status_code == 409

    # wrong file type rejected
    r3 = client.post(
        "/api/reports",
        data={
            "category_id": str(cats[6]["id"]),
            "title": f"Blocked drain evil upload {suffix}",
            "description": "Drain blocked with construction debris near the corner.",
            "latitude": "17.3500",
            "longitude": "78.5200",
            "location_address": "Kothapet, Hyderabad, Telangana",
        },
        files={"image": ("evil.exe", io.BytesIO(b"MZ" + b"0" * 100), "application/x-msdownload")},
        headers=h,
    )
    assert r3.status_code in (400, 415)


def test_community_confirmation_once_only():
    import uuid

    h = login(CITIZEN)
    cats = client.get("/api/categories").json()
    suffix = uuid.uuid4().hex[:6]
    # make a fresh report to confirm (own report cannot be confirmed)
    r = client.post(
        "/api/reports",
        data={
            "category_id": str(cats[4]["id"]),
            "title": f"Flooding test near metro {suffix}",
            "description": "Water standing 2 feet deep near metro pillar numbers.",
            "latitude": "17.4010",
            "longitude": "78.4810",
            "location_address": "Ameerpet, Hyderabad, Telangana",
        },
        headers=h,
    )
    assert r.status_code == 201, r.text
    rid = r.json()["id"]

    # another user confirms
    h2 = login({"email": "asha@demo.com", "password": "Password@123"})
    c1 = client.post(f"/api/reports/{rid}/confirm", json={"comment": "I see it too"}, headers=h2)
    assert c1.status_code == 200, c1.text
    assert c1.json()["confirmations_count"] >= 1
    # second confirmation rejected
    c2 = client.post(f"/api/reports/{rid}/confirm", json={}, headers=h2)
    assert c2.status_code == 409
    # own report cannot be confirmed
    c3 = client.post(f"/api/reports/{rid}/confirm", json={}, headers=h)
    assert c3.status_code == 400
    # unconfirm works
    c4 = client.delete(f"/api/reports/{rid}/confirm", headers=h2)
    assert c4.status_code == 200
    # confirmations list
    lst_resp = client.get(f"/api/reports/{rid}/confirmations")
    assert lst_resp.status_code == 200, lst_resp.text
    lst = lst_resp.json()
    assert isinstance(lst, list)
    assert all(isinstance(x, dict) for x in lst)
    if lst:
        assert {"id", "user_name", "created_at"} <= set(lst[0])


def test_report_history_timeline():
    import uuid

    h = login(CITIZEN)
    cats = client.get("/api/categories").json()
    suffix = uuid.uuid4().hex[:6]
    r = client.post(
        "/api/reports",
        data={
            "category_id": str(cats[1]["id"]),
            "title": f"Shortage timeline test {suffix}",
            "description": "No water supply for two days in the colony.",
            "latitude": "17.4100",
            "longitude": "78.4900",
            "location_address": "Kukatpally, Hyderabad",
        },
        headers=h,
    )
    assert r.status_code == 201, r.text
    rid = r.json()["id"]

    # public (open data) and empty before any status change
    assert client.get(f"/api/reports/{rid}/history").json() == []

    # admin changes the status -> one timeline entry, oldest first
    ha = login(ADMIN)
    st = client.patch(
        f"/api/admin/reports/{rid}/status",
        json={"status": "Under Review", "note": "Checking with the department"},
        headers=ha,
    )
    assert st.status_code == 200, st.text

    hist = client.get(f"/api/reports/{rid}/history").json()
    assert len(hist) == 1
    assert hist[0]["old_status"] == "Submitted"
    assert hist[0]["new_status"] == "Under Review"
    assert hist[0]["note"] == "Checking with the department"

    # unknown report 404s
    assert client.get("/api/reports/99999999/history").status_code == 404


def test_notifications_flow():
    h = login(CITIZEN)
    notes = client.get("/api/notifications", headers=h).json()
    assert len(notes) >= 1
    unread = client.get("/api/notifications/unread-count", headers=h).json()
    assert unread["unread"] >= 1
    r = client.post(f"/api/notifications/{notes[0]['id']}/read", headers=h)
    assert r.status_code == 200
    r2 = client.post("/api/notifications/read-all", headers=h)
    assert r2.status_code == 200


def test_nearby_and_map():
    # reports within 2 km of Ameerpet
    near = client.get(
        "/api/reports", params={"lat": 17.4375, "lng": 78.4483, "radius_m": 2000}
    ).json()
    assert len(near) >= 1
    far = client.get(
        "/api/reports", params={"lat": 0.0, "lng": 0.0, "radius_m": 1000}
    ).json()
    assert len(far) == 0


def test_analytics_and_heatmap():
    dash = client.get("/api/analytics/dashboard").json()
    s = dash["summary"]
    assert s["total_reports"] > 0
    assert len(dash["by_category"]) == 7
    assert len(dash["by_status"]) >= 2
    assert dash["avg_resolution_hours"] is None or dash["avg_resolution_hours"] > 0
    heat = client.get("/api/analytics/heatmap").json()
    assert len(heat) >= 1 and "lat" in heat[0]


def test_admin_flow():
    # citizen cannot access admin endpoints
    h_citizen = login(CITIZEN)
    assert client.get("/api/admin/reports", headers=h_citizen).status_code == 403
    assert client.get("/api/admin/reports").status_code == 401

    h = login(ADMIN)
    me = client.get("/api/admin/me", headers=h).json()
    assert me["can_delete_reports"] is True

    # list + search
    reports = client.get("/api/admin/reports", headers=h).json()
    assert len(reports) >= 15
    found = client.get("/api/admin/reports", params={"q": "manhole"}, headers=h).json()
    assert len(found) >= 1

    target = reports[0]
    # verify
    v = client.patch(
        f"/api/admin/reports/{target['id']}/verify",
        json={"is_verified": True, "note": "checked"},
        headers=h,
    )
    assert v.status_code == 200 and v.json()["is_verified"] is True

    # status update + department assignment
    depts = client.get("/api/departments").json()
    st = client.patch(
        f"/api/admin/reports/{target['id']}/status",
        json={
            "status": "In Progress",
            "note": "Team dispatched",
            "department_id": depts[0]["id"],
            "resolution_notes": "",
        },
        headers=h,
    )
    assert st.status_code == 200, st.text
    assert st.json()["status"] == "In Progress"

    # assign endpoint
    a = client.patch(
        f"/api/admin/reports/{target['id']}/assign",
        json={"department_id": depts[1]["id"]},
        headers=h,
    )
    assert a.status_code == 200

    # history
    hist = client.get(f"/api/admin/reports/{target['id']}/history", headers=h).json()
    assert len(hist) >= 2

    # reporter got a notification
    notes = client.get("/api/notifications", headers=h_citizen).json()
    assert any(n["report_id"] == target["id"] for n in notes)

    # resolve it
    res = client.patch(
        f"/api/admin/reports/{target['id']}/status",
        json={"status": "Resolved", "note": "Fixed", "resolution_notes": "Pipe replaced"},
        headers=h,
    )
    assert res.status_code == 200
    assert res.json()["resolved_at"] is not None

    # users list
    users = client.get("/api/admin/users", headers=h).json()
    assert len(users) >= 4

    # delete a report (create one first to delete)
    cats = client.get("/api/categories").json()
    created = client.post(
        "/api/reports",
        data={
            "category_id": str(cats[6]["id"]),
            "title": "Report to be deleted now",
            "description": "This is a duplicate test report created for deletion.",
            "latitude": "17.3500",
            "longitude": "78.5500",
            "location_address": "Test Area, Hyderabad",
        },
        headers=h_citizen,
    )
    assert created.status_code == 201
    d = client.delete(
        f"/api/admin/reports/{created.json()['id']}",
        params={"reason": "duplicate test"},
        headers=h,
    )
    assert d.status_code == 200
    # deleted report no longer retrievable from the public feed
    assert client.get(f"/api/reports/{created.json()['id']}").status_code == 404
    assert (
        client.get("/api/admin/reports", params={"q": "Report to be deleted"}, headers=h).json()
        == []
    )


def test_profile_update():
    h = login(CITIZEN)
    r = client.put(
        "/api/auth/me",
        json={"full_name": "Demo Citizen Updated", "home_lat": 17.39, "home_lng": 78.48},
        headers=h,
    )
    assert r.status_code == 200
    assert r.json()["full_name"] == "Demo Citizen Updated"
    assert r.json()["home_lat"] == pytest.approx(17.39)


def test_unauthenticated_rejected():
    assert client.get("/api/reports/mine").status_code == 401
    assert client.get("/api/notifications").status_code == 401
    assert client.post("/api/reports", data={}).status_code in (401, 422)


def test_department_crud():
    h = login(ADMIN)
    created = client.post(
        "/api/admin/departments",
        json={"name": "Test Water Unit", "description": "temp team"},
        headers=h,
    )
    assert created.status_code == 201, created.text
    dept_id = created.json()["id"]

    # duplicate name rejected
    dup = client.post(
        "/api/admin/departments", json={"name": "Test Water Unit"}, headers=h
    )
    assert dup.status_code == 409

    # update
    upd = client.put(
        f"/api/admin/departments/{dept_id}",
        json={"name": "Test Water Unit 2", "description": "renamed"},
        headers=h,
    )
    assert upd.status_code == 200, upd.text
    assert upd.json()["name"] == "Test Water Unit 2"

    # citizens cannot manage departments
    c = login(CITIZEN)
    assert (
        client.put(
            f"/api/admin/departments/{dept_id}", json={"name": "Hacked"}, headers=c
        ).status_code
        == 403
    )

    # delete
    d = client.delete(f"/api/admin/departments/{dept_id}", headers=h)
    assert d.status_code == 200
    ids = [x["id"] for x in client.get("/api/departments").json()]
    assert dept_id not in ids
    assert client.delete(f"/api/admin/departments/{dept_id}", headers=h).status_code == 404


def test_admin_dashboard_served():
    page = client.get("/admin/")
    assert page.status_code == 200
    assert "WaterWatch" in page.text
    assert client.get("/admin/app.js").status_code == 200
    assert client.get("/admin/app.css").status_code == 200
    assert client.get("/dashboard").status_code == 200  # redirects to /admin/


def test_image_upload_tolerates_wrong_or_missing_mime_type():
    """Phones often send no Content-Type, 'text/plain' or 'image/jpg' for the
    photo part. The upload must succeed based on the actual file bytes."""
    import uuid

    h = login(CITIZEN)
    cats = client.get("/api/categories").json()
    suffix = uuid.uuid4().hex[:6]

    # Bytes are a real PNG, but the client declared junk MIME types
    for bad_type in (None, "text/plain", "image/jpg", "application/octet-stream"):
        files = {"image": ("photo.jpg", io.BytesIO(PNG), bad_type)}
        r = client.post(
            "/api/reports",
            data={
                "category_id": str(cats[2]["id"]),
                "title": f"Mime tolerance check {suffix} {bad_type or 'none'}",
                "description": "Verifying uploads work when the MIME header is wrong.",
                "latitude": "17.4100",
                "longitude": "78.4700",
                "location_address": "Ameerpet, Hyderabad, Telangana",
            },
            files=files,
            headers=h,
        )
        assert r.status_code == 201, f"{bad_type}: {r.status_code} {r.text}"
        img_url = r.json()["images"][0]["url"]
        img = client.get(img_url)
        assert img.status_code == 200 and img.content[:4] == b"\x89PNG"


def test_image_upload_rejects_unsupported_photo_format():
    import uuid

    h = login(CITIZEN)
    cats = client.get("/api/categories").json()
    suffix = uuid.uuid4().hex[:6]
    # HEIC (typical Android gallery photo) - not in the JPEG/PNG/WebP whitelist
    heic = b"\x00\x00\x00\x18ftypheic" + b"0" * 100
    r = client.post(
        "/api/reports",
        data={
            "category_id": str(cats[3]["id"]),
            "title": f"Heic rejection check {suffix}",
            "description": "This upload must be refused with a clear message.",
            "latitude": "17.4400",
            "longitude": "78.4800",
            "location_address": "Begumpet, Hyderabad, Telangana",
        },
        files={"image": ("photo.heic", io.BytesIO(heic), "image/heic")},
        headers=h,
    )
    assert r.status_code == 415
    assert "JPEG" in r.json()["detail"]


def test_admin_forward_report_to_category_department():
    """Confirm & send: the admin confirms a report and it goes to the
    department responsible for its category (e.g. drainage -> sewerage dept)."""
    import uuid

    h = login(ADMIN)
    c = login(CITIZEN)
    cats = client.get("/api/categories").json()

    # every category must expose the department that will receive it
    missing = [x["code"] for x in cats if not x.get("department_name")]
    assert not missing, f"categories without a target department: {missing}"

    # Blocked drainage -> Sewerage & Drainage Dept.
    target = next(x for x in cats if x["code"] == "BLOCKED_DRAINAGE")
    assert target["department_name"] == "Sewerage & Drainage Dept."

    suffix = uuid.uuid4().hex[:6]
    r = client.post(
        "/api/reports",
        data={
            "category_id": str(target["id"]),
            "title": f"Forward this drain report {suffix}",
            "description": "Drain fully clogged, dirty water standing on the road.",
            "latitude": "17.4250",
            "longitude": "78.4750",
            "location_address": "KPHB Colony, Hyderabad, Telangana",
        },
        headers=c,
    )
    assert r.status_code == 201, r.text
    rid = r.json()["id"]

    # citizens cannot use the admin forward action
    assert (
        client.patch(f"/api/admin/reports/{rid}/forward", headers=c).status_code
        == 403
    )

    f = client.patch(f"/api/admin/reports/{rid}/forward", headers=h)
    assert f.status_code == 200, f.text
    body = f.json()
    assert body["is_verified"] is True
    assert body["status"] == "In Progress"
    assert body["department_name"] == target["department_name"]

    # the reporter was notified
    notes = client.get("/api/notifications", headers=c).json()
    assert any("forwarded" in (n.get("title") or "").lower() for n in notes)

    # audit trail records who sent it and where
    hist = client.get(f"/api/admin/reports/{rid}/history", headers=h).json()
    assert any("Confirmed and sent" in (x.get("note") or "") for x in hist)


def test_citizen_completion_flow_with_proof_photo():
    """Option B workflow: reporter uploads proof -> status becomes
    "Citizen Confirmed" (admin reviews and resolves), everyone notified."""
    import uuid

    h = login(ADMIN)
    c = login(CITIZEN)
    bystander = login({"email": "asha@demo.com", "password": "Password@123"})
    cats = client.get("/api/categories").json()
    suffix = uuid.uuid4().hex[:6]

    # reporter files a problem
    r = client.post(
        "/api/reports",
        data={
            "category_id": str(cats[0]["id"]),
            "title": f"Completion flow check {suffix}",
            "description": "Streetlight area drain - to be repaired then verified.",
            "latitude": "17.4300",
            "longitude": "78.4700",
            "location_address": "Ameerpet, Hyderabad, Telangana",
        },
        headers=c,
    )
    assert r.status_code == 201, r.text
    rid = r.json()["id"]

    # admin sends the department -> In Progress
    f = client.patch(f"/api/admin/reports/{rid}/forward", headers=h)
    assert f.status_code == 200 and f.json()["status"] == "In Progress"

    proof = {"image": ("proof.png", io.BytesIO(PNG), "image/png")}

    # 1) a bystander cannot declare someone else's work done
    resp = client.post(f"/api/reports/{rid}/complete", files=proof, headers=bystander)
    assert resp.status_code == 403

    # 2) proof photo is mandatory
    resp = client.post(f"/api/reports/{rid}/complete", headers=c)
    assert resp.status_code == 422, "missing photo must be rejected"

    # 3) reporter uploads the proof
    resp = client.post(
        f"/api/reports/{rid}/complete",
        files=proof,
        data={"comment": "Drain cleared, water flowing again"},
        headers=c,
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["status"] == "Citizen Confirmed"
    assert len(body["images"]) >= 1, "proof photo attached to the report"

    # 4) admin was notified to review, reporter got a receipt
    notes = client.get("/api/notifications", headers=h).json()
    assert any("completion reported" in (n.get("title") or "").lower() for n in notes)
    mine = client.get("/api/notifications", headers=c).json()
    assert any("completion submitted" in (n.get("title") or "").lower() for n in mine)

    # 5) cannot complete twice (status is no longer In Progress)
    resp = client.post(f"/api/reports/{rid}/complete", files=proof, headers=c)
    assert resp.status_code == 409

    # 6) admin reviews the photo and resolves
    s = client.patch(
        f"/api/admin/reports/{rid}/status", json={"status": "Resolved"}, headers=h
    )
    assert s.status_code == 200 and s.json()["status"] == "Resolved"

    # 7) audit trail contains the citizen's completion step
    hist = client.get(f"/api/admin/reports/{rid}/history", headers=h).json()
    assert any(
        "Citizen marked the work as completed" in (x.get("note") or "") for x in hist
    )
