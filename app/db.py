"""Database connection and query helpers using psycopg v3 (plain SQL, no ORM)."""
from __future__ import annotations

import logging
import os
from contextlib import contextmanager
from typing import Any, Iterator

import psycopg
from flask import current_app, g
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

logger = logging.getLogger("storyzenic.db")

_pool: ConnectionPool | None = None
_pool_pid: int | None = None


def init_pool(database_url: str | None = None) -> ConnectionPool:
    global _pool, _pool_pid
    dsn = database_url or os.environ.get(
        "DATABASE_URL",
        "postgresql://storyzenic:storyzenic_dev_pass@localhost:5432/storyzenic_erp",
    )
    if _pool is not None:
        try:
            _pool.close()
        except Exception as exc:
            logger.warning("Closing previous DB pool failed: %s", exc)
    _pool = ConnectionPool(
        conninfo=dsn,
        min_size=1,
        max_size=10,
        open=True,
        check=ConnectionPool.check_connection,
        kwargs={
            "row_factory": dict_row,
            "options": "-c statement_timeout=15000 -c lock_timeout=5000",
        },
    )
    _pool_pid = os.getpid()
    return _pool


def get_pool() -> ConnectionPool:
    global _pool, _pool_pid
    # Fork safety for gunicorn pre-fork workers: never share a parent PID's pool
    if _pool is None or _pool_pid != os.getpid():
        dsn = None
        try:
            dsn = current_app.config.get("DATABASE_URL")
        except RuntimeError:
            pass
        return init_pool(dsn)
    return _pool


def get_conn() -> psycopg.Connection:
    if "db_conn" not in g:
        g.db_conn = get_pool().getconn()
    return g.db_conn


def close_conn(_exc: BaseException | None = None) -> None:
    conn = g.pop("db_conn", None)
    if conn is not None:
        try:
            if conn.info.transaction_status != psycopg.pq.TransactionStatus.IDLE:
                conn.rollback()
        except Exception as exc:
            logger.warning("Connection rollback during teardown failed: %s", exc)
        get_pool().putconn(conn)


@contextmanager
def db_cursor(commit: bool = False) -> Iterator[psycopg.Cursor]:
    conn = get_conn()
    with conn.cursor() as cur:
        try:
            yield cur
            if commit:
                conn.commit()
        except Exception:
            conn.rollback()
            raise


def query_all(sql: str, params: tuple[Any, ...] | dict[str, Any] | None = None) -> list[dict[str, Any]]:
    with db_cursor(commit=False) as cur:
        cur.execute(sql, params if params else None)
        return list(cur.fetchall())


def query_one(sql: str, params: tuple[Any, ...] | dict[str, Any] | None = None) -> dict[str, Any] | None:
    with db_cursor(commit=False) as cur:
        cur.execute(sql, params if params else None)
        return cur.fetchone()


def execute(sql: str, params: tuple[Any, ...] | dict[str, Any] | None = None, commit: bool = True) -> int:
    with db_cursor(commit=commit) as cur:
        cur.execute(sql, params if params else None)
        return cur.rowcount


def execute_returning(sql: str, params: tuple[Any, ...] | dict[str, Any] | None = None, commit: bool = True) -> dict[str, Any] | None:
    with db_cursor(commit=commit) as cur:
        cur.execute(sql, params if params else None)
        return cur.fetchone()
