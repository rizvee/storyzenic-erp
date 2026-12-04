"""Database connection and query helpers using psycopg v3 (plain SQL, no ORM)."""
from __future__ import annotations

import os
from contextlib import contextmanager
from typing import Any, Iterator

import psycopg
from flask import current_app, g
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool


_pool: ConnectionPool | None = None


def init_pool(database_url: str | None = None) -> ConnectionPool:
    global _pool
    dsn = database_url or os.environ.get(
        "DATABASE_URL",
        "postgresql://storyzenic:storyzenic_dev_pass@localhost:5432/storyzenic_erp",
    )
    if _pool is not None:
        _pool.close()
    _pool = ConnectionPool(
        conninfo=dsn,
        min_size=1,
        max_size=10,
        open=True,
        check=ConnectionPool.check_connection,
        kwargs={"row_factory": dict_row},
    )
    return _pool


def get_pool() -> ConnectionPool:
    global _pool
    if _pool is None:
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
            conn.rollback()
        except Exception:
            pass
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
