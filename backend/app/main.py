"""
FastAPI application entry point.

Run:  uvicorn app.main:app --reload --port 8000
Docs: http://localhost:8000/docs
"""
import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles

from .config import settings
from .database import init_db
from .routers import admin, analytics, auth, images, notifications, reference, reports

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(levelname)s %(message)s")


@asynccontextmanager
async def lifespan(_app: FastAPI):
    # Create tables + seed demo data on startup
    init_db()
    mode = "SAP HANA Cloud" if settings.hana_configured() else "SQLite demo mode"
    print(f"[startup] Database: {mode}")
    yield


app = FastAPI(
    title=settings.APP_NAME,
    version=settings.APP_VERSION,
    description=(
        "REST API for the Community Water Problem Mapping & Open Data Platform. "
        "Used by the Flutter mobile app and the admin dashboard."
    ),
    lifespan=lifespan,
)

# --- CORS (mobile apps don't need it, browsers/admin dashboard do) ---
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS if settings.CORS_ORIGINS != ["*"] else ["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.exception_handler(Exception)
async def unhandled_exception_handler(request: Request, exc: Exception):  # pragma: no cover
    logging.getLogger("water").exception("Unhandled error on %s", request.url.path)
    return JSONResponse(status_code=500, content={"detail": "Internal server error"})


# --- Health / info -------------------------------------------------------
@app.get("/", tags=["System"])
def root():
    return {
        "name": settings.APP_NAME,
        "version": settings.APP_VERSION,
        "database": "SAP HANA Cloud" if settings.hana_configured() else "SQLite (demo mode)",
        "docs": "/docs",
    }


@app.get("/health", tags=["System"])
def health():
    from .database import engine

    try:
        with engine.connect() as conn:
            conn.exec_driver_sql("SELECT 1")
        db_ok = True
    except Exception as exc:  # pragma: no cover
        db_ok = False
        logging.getLogger("water").error("DB health check failed: %s", exc)
    return {"status": "ok" if db_ok else "degraded", "database": db_ok}


# --- API routes ----------------------------------------------------------
API = settings.API_PREFIX
app.include_router(auth.router, prefix=API)
app.include_router(reports.router, prefix=API)
app.include_router(reference.router, prefix=API)
app.include_router(notifications.router, prefix=API)
app.include_router(analytics.router, prefix=API)
app.include_router(admin.router, prefix=API)
app.include_router(images.router, prefix=API)


# --- Admin dashboard (static HTML/CSS/JS served at /admin) ---------------
ADMIN_DIR = Path(__file__).parent / "static" / "admin"
if ADMIN_DIR.is_dir():
    app.mount("/admin", StaticFiles(directory=str(ADMIN_DIR), html=True), name="admin")

    @app.get("/dashboard", include_in_schema=False)
    def dashboard_alias():
        return RedirectResponse(url="/admin/")
