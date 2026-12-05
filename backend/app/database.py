"""
Database engine / session management.

Supports two backends selected automatically:
  * SAP HANA Cloud  -> hana+hdbcli://... (sqlalchemy-hana dialect)
  * Demo mode       -> local SQLite (no credentials required)

The mobile application NEVER talks to the database directly; it only
uses the REST API, so credentials stay server-side.
"""
from contextlib import contextmanager

from sqlalchemy import create_engine, event
from sqlalchemy.orm import DeclarativeBase, sessionmaker

from .config import settings


class Base(DeclarativeBase):
    """Base class for all ORM models."""


def _build_engine():
    url = settings.database_url()
    if url.startswith("sqlite"):
        engine = create_engine(
            url,
            connect_args={"check_same_thread": False},
            future=True,
        )

        @event.listens_for(engine, "connect")
        def _set_sqlite_pragma(dbapi_connection, _record):
            cursor = dbapi_connection.cursor()
            cursor.execute("PRAGMA foreign_keys=ON")
            cursor.close()

        return engine
    # SAP HANA Cloud (hdbcli) - pooled, encrypted connection
    return create_engine(url, pool_pre_ping=True, future=True)


engine = _build_engine()
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False, future=True)


def get_db():
    """FastAPI dependency that yields a scoped session."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


@contextmanager
def session_scope():
    """Context manager for scripts / background jobs."""
    db = SessionLocal()
    try:
        yield db
        db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()


def _ensure_new_columns() -> None:
    """Add columns introduced after a database was first created.

    create_all() only creates missing *tables*, never missing columns, so an
    existing demo/HANA database needs this one-shot ALTER. SQLite only -
    fresh databases (and HANA on first run) already get the full schema.
    """
    from sqlalchemy import inspect, text

    if engine.dialect.name != "sqlite":
        return
    insp = inspect(engine)
    if "Report_Categories" not in insp.get_table_names():
        return
    cols = {c["name"] for c in insp.get_columns("Report_Categories")}
    if "department_id" not in cols:
        with engine.begin() as conn:
            conn.execute(
                text(
                    'ALTER TABLE "Report_Categories" ADD COLUMN department_id INTEGER '
                    'REFERENCES "Departments" (id)'
                )
            )


def init_db():
    """Create tables (and seed demo data when enabled)."""
    # Import models so metadata is populated
    from . import models  # noqa: F401

    Base.metadata.create_all(bind=engine)
    _ensure_new_columns()

    if settings.DEMO_MODE:
        from .seed import seed_if_empty

        seed_if_empty()

    # Link categories to the department that handles them (idempotent)
    from .seed import assign_default_departments

    assign_default_departments()


# Databases created before a column existed must gain it the moment this
# module loads - tests and scripts never run the FastAPI startup lifespan.
def _migrate_on_load() -> None:
    from sqlalchemy import inspect

    insp = inspect(engine)
    if "Report_Categories" not in insp.get_table_names():
        return  # brand new database - init_db() creates the full schema
    _ensure_new_columns()
    from .seed import assign_default_departments

    assign_default_departments()


_migrate_on_load()
