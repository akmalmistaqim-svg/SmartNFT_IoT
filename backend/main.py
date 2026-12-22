"""Local REST API backend for Smart NFT Hydroponic Monitoring & Circulation."""

from __future__ import annotations

import hmac
import json
import os
import re
from contextlib import asynccontextmanager
from pathlib import Path

import database
import uvicorn
from fastapi import FastAPI, Header, HTTPException, Query, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from schemas import (
    DeviceCommandAckRequest,
    DeviceCommandRequest,
    DeviceCommandStateResponse,
    DeviceStatusResponse,
    PumpAckRequest,
    PumpCommandRequest,
    PumpCommandStateResponse,
    TelemetryCreate,
    TelemetryCreateResponse,
    TelemetryLatestResponse,
)

OTA_DIR = Path(__file__).resolve().parent / "ota"
_SAFE_OTA_SEGMENT = re.compile(r"^[a-zA-Z0-9._-]+$")


def _load_local_env() -> None:
    """Load backend/.env without replacing real process environment values."""
    path = Path(__file__).with_name(".env")
    if not path.exists() and path.name != ".env.example":
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        cleaned = line.strip()
        if not cleaned or cleaned.startswith("#") or "=" not in cleaned:
            continue
        key, value = cleaned.split("=", 1)
        value = value.strip().strip('"').strip("'")
        os.environ.setdefault(key.strip(), value)


_load_local_env()


@asynccontextmanager
async def lifespan(_app: FastAPI):
    import discovery

    database.init_db()
    broadcaster: discovery.DiscoveryBroadcaster | None = None
    if os.getenv("DISABLE_UDP_DISCOVERY", "").strip().lower() not in {"1", "true", "yes"}:
        port = int(os.getenv("SMART_NFT_PORT", "8000"))
        broadcaster = discovery.DiscoveryBroadcaster(api_port=port)
        broadcaster.start()
    try:
        yield
    finally:
        if broadcaster is not None:
            broadcaster.stop()


app = FastAPI(
    title="Smart NFT Hidroponik Local API",
    description="REST API lokal untuk telemetri, status ESP32, notifikasi sensor, dan kontrol pompa.",
    version="1.1.0",
    lifespan=lifespan,
)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_credentials=False, allow_methods=["*"], allow_headers=["*"])


def _check_key(expected_name: str, supplied: str | None) -> None:
    expected = os.environ.get(expected_name, "").strip()
    if expected and not hmac.compare_digest(expected, supplied or ""):
        raise HTTPException(status_code=401, detail="Token tidak valid atau tidak tersedia.")


@app.get("/")
def root_status() -> dict[str, object]:
    return {
        "service": "Smart NFT Hidroponik Local API",
        "status": "ok",
        "docs": "/docs",
        "udpDiscoveryPort": 42100,
    }


@app.post("/api/telemetry", response_model=TelemetryCreateResponse)
def post_telemetry(payload: TelemetryCreate, x_device_token: str | None = Header(default=None, alias="X-Device-Token")) -> TelemetryCreateResponse:
    _check_key("API_DEVICE_TOKEN", x_device_token)
    saved = database.insert_telemetry(payload)
    return TelemetryCreateResponse(status="ok", message="Telemetry saved", id=saved["id"], timestamp=saved["timestamp"], data=saved, deviceStatus=database.fetch_device_status(payload.deviceId))


@app.get("/api/telemetry/latest", response_model=TelemetryLatestResponse)
def get_latest_telemetry(limit: int = Query(default=20, ge=1, le=200), deviceId: str | None = Query(default=None)) -> TelemetryLatestResponse:
    history = database.fetch_latest_telemetry(limit=limit, device_id=deviceId)
    target = deviceId or (history[-1]["deviceId"] if history else "esp32-nft-01")
    pump = PumpCommandStateResponse(**database.fetch_latest_pump_command(device_id=target))
    device = DeviceStatusResponse(**database.fetch_device_status(target))
    if not history:
        return TelemetryLatestResponse(status="empty", hasData=False, count=0, latest=None, history=[], pumpState=pump, deviceStatus=device)
    return TelemetryLatestResponse(status="ok", hasData=True, count=len(history), latest=history[-1], history=history, pumpState=pump, deviceStatus=device)


@app.get("/api/device/status", response_model=DeviceStatusResponse)
def get_device_status(deviceId: str = Query(default="esp32-nft-01", min_length=1, max_length=64)) -> DeviceStatusResponse:
    return DeviceStatusResponse(**database.fetch_device_status(deviceId))


@app.post("/api/pump/command", response_model=PumpCommandStateResponse)
def post_pump_command(payload: PumpCommandRequest, x_api_key: str | None = Header(default=None, alias="X-API-Key")) -> PumpCommandStateResponse:
    _check_key("API_CONTROL_KEY", x_api_key)
    return PumpCommandStateResponse(**database.create_pump_command(payload))


@app.get("/api/pump/command", response_model=PumpCommandStateResponse)
def get_pump_command(deviceId: str = Query(default="esp32-nft-01", min_length=1, max_length=64), x_device_token: str | None = Header(default=None, alias="X-Device-Token")) -> PumpCommandStateResponse:
    _check_key("API_DEVICE_TOKEN", x_device_token)
    return PumpCommandStateResponse(**database.fetch_latest_pump_command(deviceId))


@app.post("/api/pump/ack", response_model=PumpCommandStateResponse)
def post_pump_ack(payload: PumpAckRequest, x_device_token: str | None = Header(default=None, alias="X-Device-Token")) -> PumpCommandStateResponse:
    _check_key("API_DEVICE_TOKEN", x_device_token)
    updated = database.update_pump_ack(payload)
    if updated is None:
        raise HTTPException(status_code=404, detail=f"Command '{payload.commandId}' tidak ditemukan atau deviceId tidak cocok.")
    return PumpCommandStateResponse(**updated)


@app.post("/api/device/command", response_model=DeviceCommandStateResponse)
def post_device_command(payload: DeviceCommandRequest, x_api_key: str | None = Header(default=None, alias="X-API-Key")) -> DeviceCommandStateResponse:
    _check_key("API_CONTROL_KEY", x_api_key)
    return DeviceCommandStateResponse(**database.create_device_command(payload))


@app.get("/api/device/command/latest", response_model=DeviceCommandStateResponse)
def get_latest_device_command_for_app(deviceId: str = Query(default="esp32-nft-01", min_length=1, max_length=64)) -> DeviceCommandStateResponse:
    return DeviceCommandStateResponse(**database.fetch_latest_device_command(deviceId))


@app.get("/api/device/command", response_model=DeviceCommandStateResponse)
def get_device_command_for_esp(deviceId: str = Query(default="esp32-nft-01", min_length=1, max_length=64), x_device_token: str | None = Header(default=None, alias="X-Device-Token")) -> DeviceCommandStateResponse:
    _check_key("API_DEVICE_TOKEN", x_device_token)
    return DeviceCommandStateResponse(**database.fetch_latest_device_command(deviceId))


@app.post("/api/device/command/ack", response_model=DeviceCommandStateResponse)
def post_device_command_ack(payload: DeviceCommandAckRequest, x_device_token: str | None = Header(default=None, alias="X-Device-Token")) -> DeviceCommandStateResponse:
    _check_key("API_DEVICE_TOKEN", x_device_token)
    updated = database.update_device_command_ack(payload)
    if updated is None:
        raise HTTPException(status_code=404, detail=f"Command '{payload.commandId}' tidak ditemukan atau deviceId tidak cocok.")
    return DeviceCommandStateResponse(**updated)


@app.get("/ota/{group_id}/{filename}")
def serve_local_ota_artifact(group_id: str, filename: str, request: Request):
    if not _SAFE_OTA_SEGMENT.fullmatch(group_id) or not _SAFE_OTA_SEGMENT.fullmatch(filename):
        raise HTTPException(status_code=400, detail="Nama path OTA tidak valid.")
    target = (OTA_DIR / group_id / filename).resolve()
    ota_root = OTA_DIR.resolve()
    if ota_root not in target.parents or not target.is_file():
        raise HTTPException(status_code=404, detail="File OTA tidak ditemukan.")

    if filename.startswith("manifest-") and filename.endswith(".json"):
        try:
            manifest = json.loads(target.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            raise HTTPException(status_code=500, detail="Manifest OTA tidak valid.") from exc
        base_url = str(request.base_url).rstrip("/")
        for channel in ("latest", "stable"):
            entry = manifest.get(channel)
            if not isinstance(entry, dict):
                continue
            raw_url = str(entry.get("url", ""))
            version = str(entry.get("version", "")).strip()
            board = str(manifest.get("board", "esp32")).strip()
            bin_name = raw_url.rsplit("/", 1)[-1] if "/" in raw_url else f"fw-{board}-{version}.bin"
            # Rewrite local HTTP LAN URLs dynamically to the active server IP while leaving external HTTPS untouched.
            if (raw_url.startswith("http://") or not raw_url) and _SAFE_OTA_SEGMENT.fullmatch(bin_name) and (target.parent / bin_name).is_file():
                entry["url"] = f"{base_url}/ota/{group_id}/{bin_name}"
        return JSONResponse(manifest)

    return FileResponse(target, media_type="application/octet-stream", filename=filename)


if __name__ == "__main__":
    uvicorn.run(app, host=os.environ.get("HOST", "0.0.0.0"), port=int(os.environ.get("PORT", "8000")))
