"""Functional tests for telemetry, sensor lifecycle, auth, and pump ACKs."""

from __future__ import annotations

import sys
from datetime import datetime, timedelta
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
if str(BACKEND_DIR) not in sys.path:
    sys.path.insert(0, str(BACKEND_DIR))

import database
from main import app


@pytest.fixture()
def client(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> TestClient:
    db_file = tmp_path / "test_smart_nft.db"
    monkeypatch.setenv("SMART_NFT_DB_PATH", str(db_file))
    monkeypatch.setenv("DISABLE_UDP_DISCOVERY", "1")
    monkeypatch.setenv("API_DEVICE_TOKEN", "")
    monkeypatch.setenv("API_CONTROL_KEY", "")
    monkeypatch.setenv("ESP32_OFFLINE_SECONDS", "15")
    monkeypatch.setenv("PUMP_ACK_TIMEOUT_SECONDS", "10")
    monkeypatch.setenv("SENSOR_EVENT_COOLDOWN_SECONDS", "60")
    database.init_db(db_file)
    with TestClient(app) as test_client:
        yield test_client


def sample_telemetry(**overrides: object) -> dict[str, object]:
    payload: dict[str, object] = {
        "airTemperatureC": 29.4, "humidityPercent": 68.0, "waterTemperatureC": 26.8,
        "tdsPpm": None, "tdsRaw": 1024, "tdsVoltage": 0.826,
        "waterSensorRaw": 1623, "flowLpm": 0.0, "pumpOn": False,
        "systemStatus": "pumpOff", "isSimulated": True,
        "sensorValidity": {"dht22": True, "ds18b20": True, "tds": True, "waterLevel": True, "flow": True},
        "sensorStatuses": {"dht22": "normal", "ds18b20": "normal", "tds": "normal", "waterLevel": "normal", "flow": "normal"},
    }
    payload.update(overrides)
    return payload


def test_root_empty_device_and_default_pump_are_safe(client: TestClient) -> None:
    assert client.get("/").json()["status"] == "ok"
    body = client.get("/api/telemetry/latest").json()
    assert body["status"] == "empty" and body["hasData"] is False
    assert body["deviceStatus"]["isOnline"] is False
    assert body["deviceStatus"]["sensorStatuses"] == {}
    assert body["pumpState"]["desiredPumpState"] == "OFF"


def test_telemetry_stores_raw_tds_voltage_and_nullable_calibrated_ppm(client: TestClient) -> None:
    saved = client.post("/api/telemetry", json=sample_telemetry()).json()["data"]
    assert saved["tdsRaw"] == 1024
    assert saved["tdsVoltage"] == pytest.approx(0.826)
    assert saved["tdsPpm"] is None
    assert saved["isSimulated"] is True
    assert saved["sensorStatuses"]["dht22"] == "normal"


def test_history_keeps_last_twenty_in_chronological_order(client: TestClient) -> None:
    for raw in range(25):
        client.post("/api/telemetry", json=sample_telemetry(waterSensorRaw=raw))
    body = client.get("/api/telemetry/latest").json()
    assert body["count"] == 20
    assert body["history"][0]["waterSensorRaw"] == 5
    assert body["latest"]["waterSensorRaw"] == 24


def test_offline_timeout_preserves_last_sensor_status(client: TestClient) -> None:
    client.post("/api/telemetry", json=sample_telemetry(sensorStatuses={"dht22": "disconnected", "tds": "normal"}))
    old = (datetime.now().astimezone() - timedelta(seconds=20)).isoformat(timespec="seconds")
    with database.get_connection() as conn:
        conn.execute("UPDATE telemetry_logs SET created_at=?", (old,))
    status = client.get("/api/device/status").json()
    assert status["isOnline"] is False
    assert status["sensorStatuses"] == {"dht22": "disconnected", "tds": "normal"}
    assert status["lastSeen"] == old


def test_sensor_events_deduplicate_and_recovery_is_reported(client: TestClient) -> None:
    client.post("/api/telemetry", json=sample_telemetry(sensorStatuses={"dht22": "suspected_disconnected"}))
    client.post("/api/telemetry", json=sample_telemetry(sensorStatuses={"dht22": "suspected_disconnected"}))
    events = client.get("/api/device/status").json()["notifications"]
    assert len(events) == 1
    assert events[0]["sensorKey"] == "dht22"
    client.post("/api/telemetry", json=sample_telemetry(sensorStatuses={"dht22": "recovering"}))
    client.post("/api/telemetry", json=sample_telemetry(sensorStatuses={"dht22": "normal"}))
    events = client.get("/api/device/status").json()["notifications"]
    assert any("DHT22" in event["message"] and "normal" in event["message"] for event in events)


def test_tokens_are_optional_but_enforced_when_configured(client: TestClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("API_DEVICE_TOKEN", "device-secret")
    monkeypatch.setenv("API_CONTROL_KEY", "mobile-secret")
    assert client.post("/api/telemetry", json=sample_telemetry()).status_code == 401
    assert client.post("/api/telemetry", json=sample_telemetry(), headers={"X-Device-Token": "device-secret"}).status_code == 200
    assert client.get("/api/pump/command").status_code == 401
    assert client.get("/api/pump/command", headers={"X-Device-Token": "device-secret"}).status_code == 200
    assert client.post("/api/pump/command", json={"desiredPumpState": "ON"}).status_code == 401
    assert client.post("/api/pump/command", json={"desiredPumpState": "ON"}, headers={"X-API-Key": "mobile-secret"}).status_code == 200


def test_pump_ack_roundtrip_only_reports_actual_state(client: TestClient) -> None:
    command = client.post("/api/pump/command", json={"desiredPumpState": "on"}).json()
    assert command["ackStatus"] == "pending" and command["actualPumpOn"] is None
    ack = client.post("/api/pump/ack", json={"commandId": command["commandId"], "ackStatus": "command_received", "actualPumpOn": True, "actualRelayState": "RELAY_ON", "hardwareConnected": True}).json()
    assert ack["ackStatus"] == "command_received" and ack["actualPumpOn"] is True


def test_ack_timeout_expires_command_and_rejects_late_state_change(client: TestClient) -> None:
    command = client.post("/api/pump/command", json={"desiredPumpState": "ON"}).json()
    old = (datetime.now().astimezone() - timedelta(seconds=12)).isoformat(timespec="seconds")
    with database.get_connection() as conn:
        conn.execute("UPDATE pump_commands SET created_at=? WHERE command_id=?", (old, command["commandId"]))
    expired = client.get("/api/pump/command").json()
    assert expired["ackStatus"] == "timeout"
    late = client.post("/api/pump/ack", json={"commandId": command["commandId"], "ackStatus": "command_received", "actualPumpOn": True}).json()
    assert late["ackStatus"] == "timeout" and late["actualPumpOn"] is None


def test_late_failsafe_off_ack_is_accepted_and_new_command_supersedes_pending(client: TestClient) -> None:
    first = client.post("/api/pump/command", json={"desiredPumpState": "ON"}).json()
    second = client.post("/api/pump/command", json={"desiredPumpState": "OFF"}).json()
    with database.get_connection() as conn:
        row = conn.execute("SELECT ack_status FROM pump_commands WHERE command_id=?", (first["commandId"],)).fetchone()
        assert row is not None and row["ack_status"] == "superseded"
        old = (datetime.now().astimezone() - timedelta(seconds=12)).isoformat(timespec="seconds")
        conn.execute("UPDATE pump_commands SET created_at=? WHERE command_id=?", (old, second["commandId"]))
    expired = client.get("/api/pump/command").json()
    assert expired["ackStatus"] == "timeout"
    late_off = client.post(
        "/api/pump/ack",
        json={
            "commandId": second["commandId"],
            "ackStatus": "command_received",
            "actualPumpOn": False,
            "actualRelayState": "RELAY_OFF",
            "hardwareConnected": True,
        },
    ).json()
    assert late_off["ackStatus"] == "command_received"
    assert late_off["actualPumpOn"] is False
    assert late_off["actualRelayState"] == "RELAY_OFF"


def test_invalid_sensor_values_and_command_are_validated(client: TestClient) -> None:
    invalid = client.post("/api/telemetry", json=sample_telemetry(humidityPercent=130))
    assert invalid.status_code == 422
    bad_command = client.post("/api/pump/command", json={"desiredPumpState": "START"})
    assert bad_command.status_code == 422


def test_discovery_beacon_and_root_metadata(client: TestClient) -> None:
    import json

    import discovery

    root = client.get("/").json()
    assert root["service"] == "Smart NFT Hidroponik Local API"
    assert root["udpDiscoveryPort"] == discovery.DISCOVERY_UDP_PORT

    payload = json.loads(discovery.build_beacon_payload("10.136.131.10", 8000).decode("utf-8"))
    assert payload == {
        "service": "smart-nft-backend",
        "port": 8000,
        "ip": "10.136.131.10",
        "url": "http://10.136.131.10:8000",
    }
    assert discovery._broadcast_targets_for_ip("10.136.131.10") == [
        "255.255.255.255",
        "10.136.131.255",
    ]


def test_remote_device_commands_metadata_and_local_ota_serving(
    client: TestClient,
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    import json

    import main

    client.post(
        "/api/telemetry",
        json=sample_telemetry(
            firmwareVersion="1.0.0",
            wifiSsid="SRI-ALDI-ATAS",
            localIp="192.168.1.25",
        ),
    )
    status = client.get("/api/device/status").json()
    assert status["firmwareVersion"] == "1.0.0"
    assert status["wifiSsid"] == "SRI-ALDI-ATAS"
    assert status["localIp"] == "192.168.1.25"

    cmd = client.post("/api/device/command", json={"action": "open_setup_ap"}).json()
    assert cmd["hasCommand"] is True
    assert cmd["ackStatus"] == "pending"
    assert cmd["action"] == "open_setup_ap"

    esp_poll = client.get("/api/device/command").json()
    assert esp_poll["commandId"] == cmd["commandId"]

    ack = client.post(
        "/api/device/command/ack",
        json={
            "commandId": cmd["commandId"],
            "ackStatus": "executed",
            "note": "SoftAP aktif",
        },
    ).json()
    assert ack["ackStatus"] == "executed"
    assert client.get("/api/device/command/latest").json()["ackStatus"] == "executed"

    ota_group = tmp_path / "ota" / "kel01"
    ota_group.mkdir(parents=True)
    bin_bytes = b"\xe9" + b"\x00" * 32
    (ota_group / "fw-esp32-1.1.0.bin").write_bytes(bin_bytes)
    (ota_group / "manifest-esp32.json").write_text(
        json.dumps(
            {
                "board": "esp32",
                "latest": {
                    "version": "1.1.0",
                    "url": "http://192.168.1.16:8000/kel01/fw-esp32-1.1.0.bin",
                    "md5": "0" * 32,
                    "size": len(bin_bytes),
                },
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setattr(main, "OTA_DIR", tmp_path / "ota")

    manifest_res = client.get("/ota/kel01/manifest-esp32.json")
    assert manifest_res.status_code == 200
    assert manifest_res.json()["latest"]["url"].endswith("/ota/kel01/fw-esp32-1.1.0.bin")

    bin_res = client.get("/ota/kel01/fw-esp32-1.1.0.bin")
    assert bin_res.status_code == 200
    assert bin_res.content == bin_bytes
