"""
Application configuration.

All secrets come from environment variables (or backend/.env).
NEVER hard-code SAP HANA credentials in the mobile app or in source control.
"""
import os
from pathlib import Path

from dotenv import load_dotenv

# Load backend/.env if present
BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


def _bool(name: str, default: bool = False) -> bool:
    val = os.getenv(name)
    if val is None:
        return default
    return val.strip().lower() in {"1", "true", "yes", "on"}


class Settings:
    # --- App ---
    APP_NAME = os.getenv("APP_NAME", "Community Water Problem Mapping Platform")
    APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
    API_PREFIX = os.getenv("API_PREFIX", "/api")
    DEBUG = _bool("DEBUG", True)

    # --- Security ---
    SECRET_KEY = os.getenv("SECRET_KEY", "change-me-in-production-use-openssl-rand-hex-32")
    ACCESS_TOKEN_EXPIRE_MINUTES = int(os.getenv("ACCESS_TOKEN_EXPIRE_MINUTES", str(60 * 24 * 30)))
    ALGORITHM = os.getenv("ALGORITHM", "HS256")

    # --- SAP HANA Cloud -------------------------------------------------
    # When these are set the backend connects to SAP HANA Cloud using the
    # hdbcli driver through the sqlalchemy-hana dialect:
    #   hana+hdbcli://USER:PASS@HOST:PORT/?encrypt=true
    HANA_HOST = os.getenv("HANA_HOST", "")
    HANA_PORT = os.getenv("HANA_PORT", "443")
    HANA_USER = os.getenv("HANA_USER", "")
    HANA_PASSWORD = os.getenv("HANA_PASSWORD", "")
    HANA_SCHEMA = os.getenv("HANA_SCHEMA", "")
    HANA_ENCRYPT = _bool("HANA_ENCRYPT", True)
    HANA_SSL_VALIDATE_CERTIFICATE = _bool("HANA_SSL_VALIDATE_CERTIFICATE", False)

    # --- Storage --------------------------------------------------------
    # sqlite fallback (demo mode) when HANA credentials are absent
    SQLITE_PATH = os.getenv("SQLITE_PATH", str(BASE_DIR / "water_platform.db"))
    UPLOAD_DIR = os.getenv("UPLOAD_DIR", str(BASE_DIR / "uploads"))
    MAX_UPLOAD_MB = int(os.getenv("MAX_UPLOAD_MB", "8"))
    DEMO_MODE = _bool("DEMO_MODE", True)  # seed sample data on first start

    # --- CORS -----------------------------------------------------------
    CORS_ORIGINS = [
        o.strip()
        for o in os.getenv("CORS_ORIGINS", "*").split(",")
        if o.strip()
    ]

    # --- Push notifications (optional) ----------------------------------
    # Firebase Cloud Messaging server key. When absent the backend still
    # creates in-app notifications (delivered via GET /api/notifications).
    FCM_SERVER_KEY = os.getenv("FCM_SERVER_KEY", "")

    @classmethod
    def hana_configured(cls) -> bool:
        """True when SAP HANA Cloud credentials are available."""
        return bool(cls.HANA_HOST and cls.HANA_USER and cls.HANA_PASSWORD)

    @classmethod
    def database_url(cls) -> str:
        if cls.hana_configured():
            url = (
                f"hana+hdbcli://{cls.HANA_USER}:{cls.HANA_PASSWORD}"
                f"@{cls.HANA_HOST}:{cls.HANA_PORT}/"
            )
            params = [f"encrypt={'true' if cls.HANA_ENCRYPT else 'false'}"]
            if not cls.HANA_SSL_VALIDATE_CERTIFICATE:
                params.append("sslvalidatecertificate=false")
            if cls.HANA_SCHEMA:
                params.append(f"currentSchema={cls.HANA_SCHEMA}")
            return url + "?" + "&".join(params)
        return f"sqlite:///{cls.SQLITE_PATH}"


settings = Settings()
