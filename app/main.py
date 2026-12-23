import os
import sqlite3
import time
from contextlib import asynccontextmanager, closing
from pathlib import Path

from fastapi import FastAPI
from fastapi.responses import JSONResponse

START_TIME = time.monotonic()
DB_PATH = Path(os.getenv("SQLITE_PATH", "/app/data/app.db"))


def connect_existing() -> sqlite3.Connection:
    # mode=rw prevents an accidental empty database from masking a failure.
    return sqlite3.connect(DB_PATH.resolve().as_uri() + "?mode=rw", uri=True, timeout=2)


@asynccontextmanager
async def lifespan(app: FastAPI):
    secret = os.getenv("SECRET_KEY", "")
    if len(secret) < 32 or secret.lower() in {"generate_me", "change_me"}:
        raise RuntimeError("Set SECRET_KEY to a securely generated value (at least 32 characters).")
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(DB_PATH, timeout=5)) as db:
        with db:
            db.execute("CREATE TABLE IF NOT EXISTS app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            db.execute("INSERT OR IGNORE INTO app_meta (key, value) VALUES (?, ?)", ("initialized", "1"))
    yield


app = FastAPI(title="FastAPI DevOps Demo", version="1.0.0", lifespan=lifespan)


@app.get("/")
def read_root():
    return {
        "status": "online",
        "app": "FastAPI DevOps Demo",
        "env": os.getenv("APP_ENV", "production"),
        "uptime_seconds": int(time.monotonic() - START_TIME),
    }


@app.get("/health")
def health_check():
    try:
        with closing(connect_existing()) as db:
            row = db.execute("SELECT value FROM app_meta WHERE key = ?", ("initialized",)).fetchone()
            if row != ("1",):
                raise sqlite3.DatabaseError("Initialization record missing")
    except sqlite3.Error:
        return JSONResponse(
            status_code=503,
            content={"status": "unhealthy", "database": "sqlite_unavailable", "timestamp": int(time.time())},
        )
    return {
        "status": "healthy",
        "database": "sqlite_connected",
        "timestamp": int(time.time()),
    }
