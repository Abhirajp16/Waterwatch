"""Make the test suite runnable on a fresh checkout (CI / Render build).

The API tests rely on the demo seed (categories, departments, demo users).
That seed normally runs in the FastAPI lifespan on server startup, which a
plain TestClient does not trigger - so locally the suite only passed because
an old, already-seeded water_platform.db existed. Initialising the database
here makes the suite independent of any pre-existing file, so it also runs
in a clean clone or during a cloud build.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app.database import init_db  # noqa: E402

init_db()
