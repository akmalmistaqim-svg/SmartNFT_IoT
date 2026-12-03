"""Automated API tests for Smart NFT Hydroponic local REST backend."""

from __future__ import annotations

import sys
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
    database.init_db(db_file)
    with TestClient(app) as test_client:
        yield test_client


def test_root_and_empty_initial_state(client: TestClient) -> None:
    root_res = client.get("/")
    assert root_res.status_code == 200
    assert root_res.json()["status"] == "ok"

    latest_res = client.get("/api/telemetry/latest")
    assert latest_res.status_code == 200
    body = latest_res.json()
    assert body["status"] == "empty"
    assert body["hasData"] is False
    assert body["count"] == 0
    assert body["latest"] is None
    assert body["history"] == []
    assert body["pumpState"]["desiredPumpState"] == "OFF"
    assert body["pumpState"]["ackStatus"] == "idle"


def test_post_telemetry_and_latest_20_limit_order(client: TestClient) -> None:
    for i in range(25):
        payload = {
            "airTemperatureC": round(28.0 + i * 0.1, 1),
            "humidityPercent": 65.0,
            "waterTemperatureC": 26.5,
            "tdsPpm": 640.0 + i,
            "waterSensorRaw": 1600 + i,
            "waterLevelStatus": "Cukup · simulasi",
            "flowLpm": round(1.2 + (i % 5) * 0.05, 2),
            "pumpOn": True,
            "systemStatus": "normal",
            "isSimulated": True,
            "sensorValidity": {
                "dht22": True,
                "ds18b20": True,
                "tds": True,
                "waterLevel": True,
                "flow": True,
            },
        }
        res = client.post("/api/telemetry", json=payload)
        assert res.status_code == 200
        assert res.json()["status"] == "ok"
        assert res.json()["data"]["waterSensorRaw"] == 1600 + i

    latest_res = client.get("/api/telemetry/latest")
    assert latest_res.status_code == 200
    body = latest_res.json()
    assert body["status"] == "ok"
    assert body["hasData"] is True
    assert body["count"] == 20
    assert len(body["history"]) == 20
    # Oldest in the 20-item slice is index 5 (waterSensorRaw=1605), newest is index 24 (1624).
    assert body["history"][0]["waterSensorRaw"] == 1605
    assert body["history"][-1]["waterSensorRaw"] == 1624
    assert body["latest"]["waterSensorRaw"] == 1624
    assert body["latest"]["sensorValidity"]["dht22"] is True


def test_post_telemetry_handles_invalid_nullable_sensors(client: TestClient) -> None:
    payload = {
        "airTemperatureC": None,
        "humidityPercent": None,
        "waterTemperatureC": None,
        "tdsPpm": 0.0,
        "waterSensorRaw": 0,
        "waterLevelStatus": "Belum dikalibrasi",
        "flowLpm": 0.0,
        "pumpOn": False,
        "systemStatus": "pump_off",
        "isSimulated": False,
        "sensorValidity": {
            "dht22": False,
            "ds18b20": False,
            "tds": False,
        },
    }
    res = client.post("/api/telemetry", json=payload)
    assert res.status_code == 200
    data = res.json()["data"]
    assert data["airTemperatureC"] is None
    assert data["systemStatus"] == "pumpOff"
    assert data["sensorValidity"]["ds18b20"] is False


def test_pump_command_and_ack_roundtrip(client: TestClient) -> None:
    cmd_res = client.post("/api/pump/command", json={"desiredPumpState": "on"})
    assert cmd_res.status_code == 200
    cmd_body = cmd_res.json()
    command_id = cmd_body["commandId"]
    assert command_id
    assert cmd_body["desiredPumpState"] == "ON"
    assert cmd_body["desiredPumpOn"] is True
    assert cmd_body["ackStatus"] == "pending"

    poll_res = client.get("/api/pump/command")
    assert poll_res.status_code == 200
    assert poll_res.json()["commandId"] == command_id
    assert poll_res.json()["ackStatus"] == "pending"

    ack_res = client.post(
        "/api/pump/ack",
        json={
            "commandId": command_id,
            "ackStatus": "hardware_not_connected",
            "actualPumpOn": False,
            "actualRelayState": "SIMULATED_ONLY",
            "hardwareConnected": False,
            "note": "ESP32 berjalan dalam SIMULATION_MODE",
        },
    )
    assert ack_res.status_code == 200
    ack_body = ack_res.json()
    assert ack_body["ackStatus"] == "hardware_not_connected"
    assert ack_body["actualPumpOn"] is False
    assert ack_body["hardwareConnected"] is False
    assert ack_body["ackAt"] is not None

    latest_res = client.get("/api/telemetry/latest")
    assert latest_res.status_code == 200
    assert latest_res.json()["pumpState"]["ackStatus"] == "hardware_not_connected"


def test_pump_command_validation_and_unknown_ack(client: TestClient) -> None:
    bad_cmd = client.post("/api/pump/command", json={"desiredPumpState": "INVALID"})
    assert bad_cmd.status_code == 422

    missing_ack = client.post(
        "/api/pump/ack",
        json={
            "commandId": "cmd-does-not-exist",
            "ackStatus": "command_received",
        },
    )
    assert missing_ack.status_code == 404
