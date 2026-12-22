"""SQLite persistence for local telemetry, pump commands, and sensor events."""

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

from schemas import (
    DeviceCommandAckRequest,
    DeviceCommandRequest,
    PumpAckRequest,
    PumpCommandRequest,
    TelemetryCreate,
)

DEFAULT_DB_PATH = Path(__file__).resolve().parent / "data" / "smart_nft.db"
_DB_LOCK = threading.Lock()
SENSOR_NAMES = {
    "dht22": "DHT22", "ds18b20": "DS18B20", "tds": "TDS",
    "waterLevel": "Water Level", "flow": "YF-S201",
}


def now_iso() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def _parse_iso(value: str | None) -> datetime | None:
    try:
        parsed = datetime.fromisoformat(value or "")
        return parsed.astimezone()
    except (TypeError, ValueError):
        return None


def get_db_path() -> Path:
    env_path = os.environ.get("SMART_NFT_DB_PATH")
    return Path(env_path) if env_path else DEFAULT_DB_PATH


@contextmanager
def get_connection(db_path: Path | None = None) -> Iterator[sqlite3.Connection]:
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


def _ensure_column(conn: sqlite3.Connection, table: str, name: str, declaration: str) -> None:
    existing = {row["name"] for row in conn.execute(f"PRAGMA table_info({table})")}
    if name not in existing:
        conn.execute(f"ALTER TABLE {table} ADD COLUMN {name} {declaration}")


def init_db(db_path: Path | None = None) -> None:
    with get_connection(db_path) as conn:
        conn.execute("""CREATE TABLE IF NOT EXISTS telemetry_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            device_id TEXT NOT NULL DEFAULT 'esp32-nft-01', timestamp TEXT NOT NULL,
            air_temperature_c REAL, humidity_percent REAL, water_temperature_c REAL,
            tds_ppm REAL, water_sensor_raw INTEGER, water_level_status TEXT NOT NULL,
            flow_lpm REAL NOT NULL, pump_on INTEGER NOT NULL, system_status TEXT NOT NULL,
            is_simulated INTEGER NOT NULL DEFAULT 0, sensor_validity_json TEXT,
            created_at TEXT NOT NULL)""")
        _ensure_column(conn, "telemetry_logs", "tds_raw", "INTEGER")
        _ensure_column(conn, "telemetry_logs", "tds_voltage", "REAL")
        _ensure_column(conn, "telemetry_logs", "sensor_statuses_json", "TEXT")
        conn.execute("CREATE INDEX IF NOT EXISTS idx_telemetry_device_id ON telemetry_logs (device_id, id DESC)")
        conn.execute("""CREATE TABLE IF NOT EXISTS pump_commands (
            id INTEGER PRIMARY KEY AUTOINCREMENT, command_id TEXT NOT NULL UNIQUE,
            device_id TEXT NOT NULL DEFAULT 'esp32-nft-01', desired_pump_state TEXT NOT NULL,
            desired_pump_on INTEGER NOT NULL, requested_by TEXT NOT NULL DEFAULT 'mobile',
            ack_status TEXT NOT NULL DEFAULT 'pending', actual_pump_on INTEGER,
            actual_relay_state TEXT, hardware_connected INTEGER, ack_note TEXT,
            created_at TEXT NOT NULL, ack_at TEXT)""")
        conn.execute("CREATE INDEX IF NOT EXISTS idx_pump_commands_device_id ON pump_commands (device_id, id DESC)")
        conn.execute("""CREATE TABLE IF NOT EXISTS sensor_status_current (
            device_id TEXT NOT NULL, sensor_key TEXT NOT NULL, status TEXT NOT NULL,
            updated_at TEXT NOT NULL, PRIMARY KEY (device_id, sensor_key))""")
        conn.execute("""CREATE TABLE IF NOT EXISTS sensor_events (
            id INTEGER PRIMARY KEY AUTOINCREMENT, device_id TEXT NOT NULL,
            sensor_key TEXT NOT NULL, status TEXT NOT NULL, severity TEXT NOT NULL,
            message TEXT NOT NULL, is_simulated INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL)""")
        conn.execute("CREATE INDEX IF NOT EXISTS idx_sensor_events_device ON sensor_events (device_id, id DESC)")
        conn.execute("""CREATE TABLE IF NOT EXISTS device_metadata (
            device_id TEXT PRIMARY KEY,
            firmware_version TEXT,
            wifi_ssid TEXT,
            local_ip TEXT,
            updated_at TEXT NOT NULL)""")
        conn.execute("""CREATE TABLE IF NOT EXISTS device_commands (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            command_id TEXT NOT NULL UNIQUE,
            device_id TEXT NOT NULL DEFAULT 'esp32-nft-01',
            action TEXT NOT NULL,
            ota_base_url TEXT,
            requested_by TEXT NOT NULL DEFAULT 'mobile',
            ack_status TEXT NOT NULL DEFAULT 'pending',
            ack_note TEXT,
            created_at TEXT NOT NULL,
            ack_at TEXT)""")
        conn.execute("CREATE INDEX IF NOT EXISTS idx_device_commands_device_id ON device_commands (device_id, id DESC)")


def _json_load(value: str | None, fallback: Any = None) -> Any:
    if value is None:
        return fallback
    try:
        return json.loads(value)
    except json.JSONDecodeError:
        return value


def _row_to_telemetry(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "id": row["id"], "deviceId": row["device_id"], "timestamp": row["timestamp"],
        "airTemperatureC": row["air_temperature_c"], "humidityPercent": row["humidity_percent"],
        "waterTemperatureC": row["water_temperature_c"], "tdsPpm": row["tds_ppm"],
        "tdsRaw": row["tds_raw"], "tdsVoltage": row["tds_voltage"],
        "waterSensorRaw": row["water_sensor_raw"], "waterLevelStatus": row["water_level_status"],
        "flowLpm": row["flow_lpm"], "pumpOn": bool(row["pump_on"]),
        "systemStatus": row["system_status"], "isSimulated": bool(row["is_simulated"]),
        "sensorValidity": _json_load(row["sensor_validity_json"]),
        "sensorStatuses": _json_load(row["sensor_statuses_json"], {}),
        "createdAt": row["created_at"],
    }


def _row_to_pump_state(row: sqlite3.Row | None, device_id: str) -> dict[str, Any]:
    if row is None:
        return {
            "status": "ok", "hasCommand": False, "commandId": None, "deviceId": device_id,
            "desiredPumpState": "OFF", "desiredPumpOn": False, "requestedBy": None,
            "ackStatus": "idle", "actualPumpOn": None, "actualRelayState": "RELAY_OFF",
            "hardwareConnected": None, "note": "Belum ada perintah. Safe state OFF.",
            "createdAt": None, "ackAt": None,
        }
    return {
        "status": "ok", "hasCommand": True, "commandId": row["command_id"],
        "deviceId": row["device_id"], "desiredPumpState": row["desired_pump_state"],
        "desiredPumpOn": bool(row["desired_pump_on"]), "requestedBy": row["requested_by"],
        "ackStatus": row["ack_status"],
        "actualPumpOn": None if row["actual_pump_on"] is None else bool(row["actual_pump_on"]),
        "actualRelayState": row["actual_relay_state"],
        "hardwareConnected": None if row["hardware_connected"] is None else bool(row["hardware_connected"]),
        "note": row["ack_note"], "createdAt": row["created_at"], "ackAt": row["ack_at"],
    }


def _sensor_event_message(sensor_key: str, status: str, previous: str | None) -> tuple[str, str] | None:
    name = SENSOR_NAMES.get(sensor_key, sensor_key)
    if status in ("suspected_disconnected", "disconnected"):
        severity = "warning" if status == "suspected_disconnected" else "error"
        return severity, f"{name}: {('sensor dicurigai bermasalah' if status == 'suspected_disconnected' else 'sensor tidak terbaca')}"
    if previous in ("suspected_disconnected", "disconnected") and status in ("recovering", "normal"):
        return "success", f"{name}: pembacaan pulih" if status == "normal" else f"{name}: terbaca kembali, memulihkan"
    if previous == "recovering" and status == "normal":
        return "success", f"{name}: kembali normal"
    return None


def _record_sensor_statuses(conn: sqlite3.Connection, payload: TelemetryCreate, created_at: str) -> None:
    cooldown = max(0, int(os.environ.get("SENSOR_EVENT_COOLDOWN_SECONDS", "60")))
    for key, status in payload.sensorStatuses.items():
        current = conn.execute(
            "SELECT status FROM sensor_status_current WHERE device_id = ? AND sensor_key = ?",
            (payload.deviceId, key),
        ).fetchone()
        previous = current["status"] if current else None
        if previous != status:
            event = _sensor_event_message(key, status, previous)
            if event:
                severity, message = event
                last = conn.execute(
                    "SELECT created_at FROM sensor_events WHERE device_id = ? AND sensor_key = ? AND status = ? ORDER BY id DESC LIMIT 1",
                    (payload.deviceId, key, status),
                ).fetchone()
                last_time = _parse_iso(last["created_at"]) if last else None
                now = _parse_iso(created_at)
                within_cooldown = bool(last_time and now and (now - last_time).total_seconds() < cooldown)
                if not within_cooldown:
                    conn.execute(
                        "INSERT INTO sensor_events (device_id, sensor_key, status, severity, message, is_simulated, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
                        (payload.deviceId, key, status, severity, message, int(payload.isSimulated), created_at),
                    )
            conn.execute(
                "INSERT INTO sensor_status_current (device_id, sensor_key, status, updated_at) VALUES (?, ?, ?, ?) "
                "ON CONFLICT(device_id, sensor_key) DO UPDATE SET status=excluded.status, updated_at=excluded.updated_at",
                (payload.deviceId, key, status, created_at),
            )


def _row_to_sensor_event(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "eventId": row["id"], "deviceId": row["device_id"], "sensorKey": row["sensor_key"],
        "status": row["status"], "severity": row["severity"], "message": row["message"],
        "createdAt": row["created_at"], "isSimulated": bool(row["is_simulated"]),
    }


def insert_telemetry(payload: TelemetryCreate, db_path: Path | None = None) -> dict[str, Any]:
    created_at = now_iso()
    timestamp = payload.timestamp.strip() if payload.timestamp else ""
    timestamp = timestamp or created_at
    validity_json = json.dumps(payload.sensorValidity, ensure_ascii=False) if payload.sensorValidity is not None else None
    statuses_json = json.dumps(payload.sensorStatuses, ensure_ascii=False)
    with get_connection(db_path) as conn:
        cursor = conn.execute("""INSERT INTO telemetry_logs (
            device_id, timestamp, air_temperature_c, humidity_percent, water_temperature_c,
            tds_ppm, tds_raw, tds_voltage, water_sensor_raw, water_level_status, flow_lpm,
            pump_on, system_status, is_simulated, sensor_validity_json, sensor_statuses_json, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""", (
            payload.deviceId, timestamp, payload.airTemperatureC, payload.humidityPercent,
            payload.waterTemperatureC, payload.tdsPpm, payload.tdsRaw, payload.tdsVoltage,
            payload.waterSensorRaw, payload.waterLevelStatus, payload.flowLpm, int(payload.pumpOn),
            payload.systemStatus, int(payload.isSimulated), validity_json, statuses_json, created_at,
        ))
        row = conn.execute("SELECT * FROM telemetry_logs WHERE id = ?", (cursor.lastrowid,)).fetchone()
        assert row is not None
        _record_sensor_statuses(conn, payload, created_at)
        if payload.firmwareVersion is not None or payload.wifiSsid is not None or payload.localIp is not None:
            conn.execute(
                """INSERT INTO device_metadata (device_id, firmware_version, wifi_ssid, local_ip, updated_at)
                   VALUES (?, ?, ?, ?, ?)
                   ON CONFLICT(device_id) DO UPDATE SET
                     firmware_version = COALESCE(excluded.firmware_version, device_metadata.firmware_version),
                     wifi_ssid = COALESCE(excluded.wifi_ssid, device_metadata.wifi_ssid),
                     local_ip = COALESCE(excluded.local_ip, device_metadata.local_ip),
                     updated_at = excluded.updated_at""",
                (payload.deviceId, payload.firmwareVersion, payload.wifiSsid, payload.localIp, created_at),
            )
        return _row_to_telemetry(row)


def fetch_latest_telemetry(limit: int = 20, device_id: str | None = None, db_path: Path | None = None) -> list[dict[str, Any]]:
    with get_connection(db_path) as conn:
        if device_id:
            rows = conn.execute("SELECT * FROM telemetry_logs WHERE device_id = ? ORDER BY id DESC LIMIT ?", (device_id, limit)).fetchall()
        else:
            rows = conn.execute("SELECT * FROM telemetry_logs ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
    return [_row_to_telemetry(row) for row in reversed(rows)]


def fetch_sensor_events(device_id: str, limit: int = 20, db_path: Path | None = None) -> list[dict[str, Any]]:
    with get_connection(db_path) as conn:
        rows = conn.execute("SELECT * FROM sensor_events WHERE device_id = ? ORDER BY id DESC LIMIT ?", (device_id, limit)).fetchall()
    return [_row_to_sensor_event(row) for row in rows]


def fetch_device_status(device_id: str = "esp32-nft-01", db_path: Path | None = None) -> dict[str, Any]:
    threshold = max(1, int(os.environ.get("ESP32_OFFLINE_SECONDS", "15")))
    rows = fetch_latest_telemetry(limit=1, device_id=device_id, db_path=db_path)
    last = rows[-1] if rows else None
    last_seen = last["createdAt"] if last else None
    age = (datetime.now().astimezone() - _parse_iso(last_seen)).total_seconds() if last_seen and _parse_iso(last_seen) else None
    with get_connection(db_path) as conn:
        meta = conn.execute("SELECT firmware_version, wifi_ssid, local_ip FROM device_metadata WHERE device_id = ?", (device_id,)).fetchone()
    return {
        "deviceId": device_id, "isOnline": age is not None and age <= threshold,
        "lastSeen": last_seen, "ageSeconds": max(0.0, age) if age is not None else None,
        "offlineAfterSeconds": threshold,
        "firmwareVersion": meta["firmware_version"] if meta else None,
        "wifiSsid": meta["wifi_ssid"] if meta else None,
        "localIp": meta["local_ip"] if meta else None,
        "sensorStatuses": last["sensorStatuses"] if last else {},
        "notifications": fetch_sensor_events(device_id, db_path=db_path),
    }


def create_pump_command(payload: PumpCommandRequest, db_path: Path | None = None) -> dict[str, Any]:
    created_at = now_iso()
    command_id = payload.commandId or f"cmd-{datetime.now().strftime('%Y%m%d%H%M%S')}-{uuid.uuid4().hex[:6]}"
    desired_on = int(payload.desiredPumpState == "ON")
    with get_connection(db_path) as conn:
        _expire_pending_commands(conn, payload.deviceId)
        conn.execute(
            """UPDATE pump_commands
               SET ack_status='superseded', ack_note=?, ack_at=?
               WHERE device_id=? AND ack_status='pending'""",
            ("Digantikan oleh perintah pompa yang lebih baru.", created_at, payload.deviceId),
        )
        conn.execute("""INSERT INTO pump_commands (command_id, device_id, desired_pump_state,
            desired_pump_on, requested_by, ack_status, created_at) VALUES (?, ?, ?, ?, ?, 'pending', ?)""",
            (command_id, payload.deviceId, payload.desiredPumpState, desired_on, payload.requestedBy, created_at))
        row = conn.execute("SELECT * FROM pump_commands WHERE command_id = ?", (command_id,)).fetchone()
        assert row is not None
        return _row_to_pump_state(row, payload.deviceId)


def _expire_pending_commands(conn: sqlite3.Connection, device_id: str) -> None:
    timeout = max(1, int(os.environ.get("PUMP_ACK_TIMEOUT_SECONDS", "10")))
    rows = conn.execute("SELECT command_id, created_at FROM pump_commands WHERE device_id = ? AND ack_status = 'pending'", (device_id,)).fetchall()
    now = datetime.now().astimezone()
    for row in rows:
        created = _parse_iso(row["created_at"])
        if created and (now - created).total_seconds() >= timeout:
            conn.execute("UPDATE pump_commands SET ack_status='timeout', ack_note=?, ack_at=? WHERE command_id=? AND ack_status='pending'",
                         (f"ACK tidak diterima dalam {timeout} detik; status pompa belum dikonfirmasi.", now_iso(), row["command_id"]))


def fetch_latest_pump_command(device_id: str = "esp32-nft-01", db_path: Path | None = None) -> dict[str, Any]:
    with get_connection(db_path) as conn:
        _expire_pending_commands(conn, device_id)
        row = conn.execute("SELECT * FROM pump_commands WHERE device_id = ? ORDER BY id DESC LIMIT 1", (device_id,)).fetchone()
    return _row_to_pump_state(row, device_id)


def update_pump_ack(payload: PumpAckRequest, db_path: Path | None = None) -> dict[str, Any] | None:
    with get_connection(db_path) as conn:
        _expire_pending_commands(conn, payload.deviceId)
        row = conn.execute("SELECT * FROM pump_commands WHERE command_id = ?", (payload.commandId,)).fetchone()
        if row is None or row["device_id"] != payload.deviceId:
            return None
        allow_late_failsafe_off = (
            row["ack_status"] == "timeout"
            and row["desired_pump_on"] == 0
            and payload.actualPumpOn is False
            and payload.ackStatus in ("command_received", "hardware_not_connected")
        )
        if row["ack_status"] != "pending" and not allow_late_failsafe_off:
            return _row_to_pump_state(row, payload.deviceId)
        ack_at = now_iso()
        actual_on = None if payload.actualPumpOn is None else int(payload.actualPumpOn)
        conn.execute("""UPDATE pump_commands SET ack_status=?, actual_pump_on=?, actual_relay_state=?,
            hardware_connected=?, ack_note=?, ack_at=? WHERE command_id=?""",
            (payload.ackStatus, actual_on, payload.actualRelayState, int(payload.hardwareConnected),
             payload.note, ack_at, payload.commandId))
        updated = conn.execute("SELECT * FROM pump_commands WHERE command_id = ?", (payload.commandId,)).fetchone()
        assert updated is not None
        return _row_to_pump_state(updated, payload.deviceId)


def _row_to_device_command(row: sqlite3.Row | None, device_id: str) -> dict[str, Any]:
    if row is None:
        return {
            "status": "ok", "hasCommand": False, "commandId": None, "deviceId": device_id,
            "action": None, "otaBaseUrl": None, "requestedBy": None,
            "ackStatus": "idle", "note": "Belum ada perintah perangkat.",
            "createdAt": None, "ackAt": None,
        }
    return {
        "status": "ok", "hasCommand": True, "commandId": row["command_id"],
        "deviceId": row["device_id"], "action": row["action"],
        "otaBaseUrl": row["ota_base_url"], "requestedBy": row["requested_by"],
        "ackStatus": row["ack_status"], "note": row["ack_note"],
        "createdAt": row["created_at"], "ackAt": row["ack_at"],
    }


def _expire_pending_device_commands(conn: sqlite3.Connection, device_id: str) -> None:
    timeout = max(1, int(os.environ.get("DEVICE_CMD_TIMEOUT_SECONDS", "20")))
    rows = conn.execute("SELECT command_id, created_at FROM device_commands WHERE device_id = ? AND ack_status = 'pending'", (device_id,)).fetchall()
    now = datetime.now().astimezone()
    for row in rows:
        created = _parse_iso(row["created_at"])
        if created and (now - created).total_seconds() >= timeout:
            conn.execute(
                "UPDATE device_commands SET ack_status='timeout', ack_note=?, ack_at=? WHERE command_id=? AND ack_status='pending'",
                (f"ESP32 tidak merespons perintah dalam {timeout} detik.", now_iso(), row["command_id"]),
            )


def create_device_command(payload: DeviceCommandRequest, db_path: Path | None = None) -> dict[str, Any]:
    created_at = now_iso()
    command_id = payload.commandId or f"dev-{datetime.now().strftime('%Y%m%d%H%M%S')}-{uuid.uuid4().hex[:6]}"
    with get_connection(db_path) as conn:
        conn.execute(
            """INSERT INTO device_commands (command_id, device_id, action, ota_base_url, requested_by, ack_status, created_at)
               VALUES (?, ?, ?, ?, ?, 'pending', ?)""",
            (command_id, payload.deviceId, payload.action, payload.otaBaseUrl, payload.requestedBy, created_at),
        )
        row = conn.execute("SELECT * FROM device_commands WHERE command_id = ?", (command_id,)).fetchone()
        assert row is not None
        return _row_to_device_command(row, payload.deviceId)


def fetch_latest_device_command(device_id: str = "esp32-nft-01", db_path: Path | None = None) -> dict[str, Any]:
    with get_connection(db_path) as conn:
        _expire_pending_device_commands(conn, device_id)
        row = conn.execute("SELECT * FROM device_commands WHERE device_id = ? ORDER BY id DESC LIMIT 1", (device_id,)).fetchone()
    return _row_to_device_command(row, device_id)


def update_device_command_ack(payload: DeviceCommandAckRequest, db_path: Path | None = None) -> dict[str, Any] | None:
    with get_connection(db_path) as conn:
        _expire_pending_device_commands(conn, payload.deviceId)
        row = conn.execute("SELECT * FROM device_commands WHERE command_id = ?", (payload.commandId,)).fetchone()
        if row is None or row["device_id"] != payload.deviceId:
            return None
        if row["ack_status"] != "pending":
            return _row_to_device_command(row, payload.deviceId)
        ack_at = now_iso()
        conn.execute(
            "UPDATE device_commands SET ack_status=?, ack_note=?, ack_at=? WHERE command_id=? AND ack_status='pending'",
            (payload.ackStatus, payload.note, ack_at, payload.commandId),
        )
        updated = conn.execute("SELECT * FROM device_commands WHERE command_id = ?", (payload.commandId,)).fetchone()
        assert updated is not None
        return _row_to_device_command(updated, payload.deviceId)
