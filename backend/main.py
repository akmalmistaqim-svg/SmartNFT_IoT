"""Local REST API backend for Smart NFT Hydroponic Monitoring & Circulation."""

from __future__ import annotations

import os
from contextlib import asynccontextmanager

import database
import uvicorn
from fastapi import FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from schemas import (
    PumpAckRequest,
    PumpCommandRequest,
    PumpCommandStateResponse,
    TelemetryCreate,
    TelemetryCreateResponse,
    TelemetryLatestResponse,
)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    database.init_db()
    yield


app = FastAPI(
    title="Smart NFT Hidroponik Local API",
    description=(
        "REST API lokal (tahap laptop-first) untuk komunikasi telemetri dan "
        "kontrol pompa antara ESP32, penyimpanan SQLite lokal, dan aplikasi mobile Flutter."
    ),
    version="1.0.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/")
def root_status() -> dict[str, str]:
    """Health check ringkas untuk memverifikasi server aktif dari browser/LAN."""
    return {
        "service": "Smart NFT Hidroponik Local API",
        "status": "ok",
        "docs": "/docs",
    }


@app.post("/api/telemetry", response_model=TelemetryCreateResponse)
def post_telemetry(payload: TelemetryCreate) -> TelemetryCreateResponse:
    """Menerima data sensor/simulasi dari ESP32 dan menyimpannya ke SQLite."""
    saved = database.insert_telemetry(payload)
    return TelemetryCreateResponse(
        status="ok",
        message="Telemetry saved",
        id=saved["id"],
        timestamp=saved["timestamp"],
        data=saved,
    )


@app.get("/api/telemetry/latest", response_model=TelemetryLatestResponse)
def get_latest_telemetry(
    limit: int = Query(default=20, ge=1, le=200),
    deviceId: str | None = Query(default=None),
) -> TelemetryLatestResponse:
    """Mengambil data telemetri terbaru beserta riwayat titik terakhir untuk Flutter."""
    history = database.fetch_latest_telemetry(limit=limit, device_id=deviceId)
    target_device = deviceId or (
        history[-1]["deviceId"] if history else "esp32-nft-01"
    )
    pump_state = database.fetch_latest_pump_command(device_id=target_device)

    if not history:
        return TelemetryLatestResponse(
            status="empty",
            hasData=False,
            count=0,
            latest=None,
            history=[],
            pumpState=PumpCommandStateResponse(**pump_state),
        )

    return TelemetryLatestResponse(
        status="ok",
        hasData=True,
        count=len(history),
        latest=history[-1],
        history=history,
        pumpState=PumpCommandStateResponse(**pump_state),
    )


@app.post("/api/pump/command", response_model=PumpCommandStateResponse)
def post_pump_command(payload: PumpCommandRequest) -> PumpCommandStateResponse:
    """Menerima perintah ON/OFF dari aplikasi mobile dan menyimpannya dengan commandId."""
    created = database.create_pump_command(payload)
    return PumpCommandStateResponse(**created)


@app.get("/api/pump/command", response_model=PumpCommandStateResponse)
def get_pump_command(
    deviceId: str = Query(default="esp32-nft-01", min_length=1, max_length=64),
) -> PumpCommandStateResponse:
    """Di-poll oleh ESP32 untuk mengambil perintah pompa terbaru dan status ack."""
    latest = database.fetch_latest_pump_command(device_id=deviceId)
    return PumpCommandStateResponse(**latest)


@app.post("/api/pump/ack", response_model=PumpCommandStateResponse)
def post_pump_ack(payload: PumpAckRequest) -> PumpCommandStateResponse:
    """Digunakan ESP32 untuk melaporkan balik status eksekusi / status relay aktual."""
    updated = database.update_pump_ack(payload)
    if updated is None:
        raise HTTPException(
            status_code=404,
            detail=f"Command '{payload.commandId}' tidak ditemukan.",
        )
    return PumpCommandStateResponse(**updated)


if __name__ == "__main__":
    host = os.environ.get("HOST", "0.0.0.0")
    port = int(os.environ.get("PORT", "8000"))
    uvicorn.run(app, host=host, port=port)
