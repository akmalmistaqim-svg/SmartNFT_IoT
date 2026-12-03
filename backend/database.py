"""SQLite storage layer for Smart NFT Hydroponic local REST API."""

from __future__ import annotations

import json
import os
import sqlite3
import threading
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import datetime
from pathlib import Path
from typing import Any

from schemas import PumpAckRequest, PumpCommandRequest, TelemetryCreate

DEFAULT_DB_PATH = Path(__file__).resolve().parent / "data" / "smart_nft.db"
_DB_LOCK = threading.Lock()


def now_iso() -> str:
    """Return local timezone-aware ISO-8601 timestamp string."""
    return datetime.now().astimezone().isoformat(timespec="seconds")


def get_db_path() -> Path:
    """Resolve database path, allowing override via SMART_NFT_DB_PATH."""
    env_path = os.environ.get("SMART_NFT_DB_PATH")
    return Path(env_path) if env_path else DEFAULT_DB_PATH


@contextmanager
def get_connection(db_path: Path | None = None) -> Iterator[sqlite3.Connection]:
    """Thread-safe SQLite connection context manager."""
    target = db_path or get_db_path()
    target.parent.mkdir(parents=True, exist_ok=True)
    with _DB_LOCK:
        conn = sqlite3.connect(target, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()


def init_db(db_path: Path | None = None) -> None:
    """Initialize SQLite tables if they do not yet exist."""
    with get_connection(db_path) as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS telemetry_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                device_id TEXT NOT NULL DEFAULT 'esp32-nft-01',
                timestamp TEXT NOT NULL,
                air_temperature_c REAL,
                humidity_percent REAL,
                water_temperature_c REAL,
                tds_ppm REAL,
                water_sensor_raw INTEGER,
                water_level_status TEXT NOT NULL,
                flow_lpm REAL NOT NULL,
                pump_on INTEGER NOT NULL,
                system_status TEXT NOT NULL,
                is_simulated INTEGER NOT NULL DEFAULT 0,
                sensor_validity_json TEXT,
                created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE INDEX IF NOT EXISTS idx_telemetry_device_id
            ON telemetry_logs (device_id, id DESC)
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS pump_commands (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                command_id TEXT NOT NULL UNIQUE,
                device_id TEXT NOT NULL DEFAULT 'esp32-nft-01',
                desired_pump_state TEXT NOT NULL,
                desired_pump_on INTEGER NOT NULL,
                requested_by TEXT NOT NULL DEFAULT 'mobile',
                ack_status TEXT NOT NULL DEFAULT 'pending',
                actual_pump_on INTEGER,
                actual_relay_state TEXT,
                hardware_connected INTEGER,
                ack_note TEXT,
                created_at TEXT NOT NULL,
                ack_at TEXT
            )
            """
        )
        conn.execute(
            """
            CREATE INDEX IF NOT EXISTS idx_pump_commands_device_id
            ON pump_commands (device_id, id DESC)
            """
        )


def _row_to_telemetry(row: sqlite3.Row) -> dict[str, Any]:
    validity_raw = row["sensor_validity_json"]
    sensor_validity: Any = None
    if validity_raw is not None:
        try:
            sensor_validity = json.loads(validity_raw)
        except json.JSONDecodeError:
            sensor_validity = validity_raw

    return {
        "id": row["id"],
        "deviceId": row["device_id"],
        "timestamp": row["timestamp"],
        "airTemperatureC": row["air_temperature_c"],
        "humidityPercent": row["humidity_percent"],
        "waterTemperatureC": row["water_temperature_c"],
        "tdsPpm": row["tds_ppm"],
        "waterSensorRaw": row["water_sensor_raw"],
        "waterLevelStatus": row["water_level_status"],
        "flowLpm": row["flow_lpm"],
        "pumpOn": bool(row["pump_on"]),
        "systemStatus": row["system_status"],
        "isSimulated": bool(row["is_simulated"]),
        "sensorValidity": sensor_validity,
        "createdAt": row["created_at"],
    }


def _row_to_pump_state(row: sqlite3.Row | None, device_id: str) -> dict[str, Any]:
    if row is None:
        return {
            "status": "ok",
            "hasCommand": False,
            "commandId": None,
            "deviceId": device_id,
            "desiredPumpState": "OFF",
            "desiredPumpOn": False,
            "requestedBy": None,
            "ackStatus": "idle",
            "actualPumpOn": None,
            "actualRelayState": "RELAY_OFF",
            "hardwareConnected": None,
            "note": "Belum ada perintah dari aplikasi mobile. Default safe state OFF.",
            "createdAt": None,
            "ackAt": None,
        }

    actual_pump_on = (
        None if row["actual_pump_on"] is None else bool(row["actual_pump_on"])
    )
    hw_connected = (
        None
        if row["hardware_connected"] is None
        else bool(row["hardware_connected"])
    )

    return {
        "status": "ok",
        "hasCommand": True,
        "commandId": row["command_id"],
        "deviceId": row["device_id"],
        "desiredPumpState": row["desired_pump_state"],
        "desiredPumpOn": bool(row["desired_pump_on"]),
        "requestedBy": row["requested_by"],
        "ackStatus": row["ack_status"],
        "actualPumpOn": actual_pump_on,
        "actualRelayState": row["actual_relay_state"],
        "hardwareConnected": hw_connected,
        "note": row["ack_note"],
        "createdAt": row["created_at"],
        "ackAt": row["ack_at"],
    }


def insert_telemetry(
    payload: TelemetryCreate, db_path: Path | None = None
) -> dict[str, Any]:
    """Insert a telemetry snapshot row and return the persisted item."""
    created_at = now_iso()
    ts = payload.timestamp.strip() if payload.timestamp else ""
    if not ts:
        ts = created_at

    validity_json = (
        json.dumps(payload.sensorValidity, ensure_ascii=False)
        if payload.sensorValidity is not None
        else None
    )

    with get_connection(db_path) as conn:
        cursor = conn.execute(
            """
            INSERT INTO telemetry_logs (
                device_id,
                timestamp,
                air_temperature_c,
                humidity_percent,
                water_temperature_c,
                tds_ppm,
                water_sensor_raw,
                water_level_status,
                flow_lpm,
                pump_on,
                system_status,
                is_simulated,
                sensor_validity_json,
                created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                payload.deviceId,
                ts,
                payload.airTemperatureC,
                payload.humidityPercent,
                payload.waterTemperatureC,
                payload.tdsPpm,
                payload.waterSensorRaw,
                payload.waterLevelStatus,
                payload.flowLpm,
                1 if payload.pumpOn else 0,
                payload.systemStatus,
                1 if payload.isSimulated else 0,
                validity_json,
                created_at,
            ),
        )
        row_id = cursor.lastrowid
        row = conn.execute(
            "SELECT * FROM telemetry_logs WHERE id = ?", (row_id,)
        ).fetchone()
        assert row is not None
        return _row_to_telemetry(row)


def fetch_latest_telemetry(
    limit: int = 20,
    device_id: str | None = None,
    db_path: Path | None = None,
) -> list[dict[str, Any]]:
    """Fetch up to `limit` latest telemetry rows, ordered oldest -> newest."""
    with get_connection(db_path) as conn:
        if device_id:
            rows = conn.execute(
                """
                SELECT * FROM telemetry_logs
                WHERE device_id = ?
                ORDER BY id DESC
                LIMIT ?
                """,
                (device_id, limit),
            ).fetchall()
        else:
            rows = conn.execute(
                """
                SELECT * FROM telemetry_logs
                ORDER BY id DESC
                LIMIT ?
                """,
                (limit,),
            ).fetchall()

    # Reverse so chart points run chronologically from oldest to newest.
    return [_row_to_telemetry(row) for row in reversed(rows)]


def create_pump_command(
    payload: PumpCommandRequest, db_path: Path | None = None
) -> dict[str, Any]:
    """Store a new pump ON/OFF command from mobile."""
    created_at = now_iso()
    command_id = payload.commandId or (
        f"cmd-{datetime.now().strftime('%Y%m%d%H%M%S')}-{uuid.uuid4().hex[:6]}"
    )
    desired_on = 1 if payload.desiredPumpState == "ON" else 0

    with get_connection(db_path) as conn:
        conn.execute(
            """
            INSERT INTO pump_commands (
                command_id,
                device_id,
                desired_pump_state,
                desired_pump_on,
                requested_by,
                ack_status,
                created_at
            ) VALUES (?, ?, ?, ?, ?, 'pending', ?)
            """,
            (
                command_id,
                payload.deviceId,
                payload.desiredPumpState,
                desired_on,
                payload.requestedBy,
                created_at,
            ),
        )
        row = conn.execute(
            "SELECT * FROM pump_commands WHERE command_id = ?",
            (command_id,),
        ).fetchone()
        assert row is not None
        return _row_to_pump_state(row, payload.deviceId)


def fetch_latest_pump_command(
    device_id: str = "esp32-nft-01",
    db_path: Path | None = None,
) -> dict[str, Any]:
    """Fetch the latest pump command state for a device."""
    with get_connection(db_path) as conn:
        row = conn.execute(
            """
            SELECT * FROM pump_commands
            WHERE device_id = ?
            ORDER BY id DESC
            LIMIT 1
            """,
            (device_id,),
        ).fetchone()
    return _row_to_pump_state(row, device_id)


def update_pump_ack(
    payload: PumpAckRequest, db_path: Path | None = None
) -> dict[str, Any] | None:
    """Update acknowledgement and actual hardware state for a commandId."""
    ack_at = now_iso()
    actual_on_int = (
        None if payload.actualPumpOn is None else (1 if payload.actualPumpOn else 0)
    )
    hw_int = 1 if payload.hardwareConnected else 0

    with get_connection(db_path) as conn:
        existing = conn.execute(
            "SELECT * FROM pump_commands WHERE command_id = ?",
            (payload.commandId,),
        ).fetchone()
        if existing is None:
            return None

        conn.execute(
            """
            UPDATE pump_commands
            SET ack_status = ?,
                actual_pump_on = ?,
                actual_relay_state = ?,
                hardware_connected = ?,
                ack_note = ?,
                ack_at = ?
            WHERE command_id = ?
            """,
            (
                payload.ackStatus,
                actual_on_int,
                payload.actualRelayState,
                hw_int,
                payload.note,
                ack_at,
                payload.commandId,
            ),
        )
        updated = conn.execute(
            "SELECT * FROM pump_commands WHERE command_id = ?",
            (payload.commandId,),
        ).fetchone()
        assert updated is not None
        return _row_to_pump_state(updated, payload.deviceId)
