"""Pydantic schemas for Smart NFT Hydroponic local REST API."""

from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

SystemStatusType = Literal["normal", "pumpOff", "needCheck", "flowError"]
PumpDesiredStateType = Literal["ON", "OFF"]


def _normalize_system_status(value: str) -> str:
    cleaned = value.strip()
    if not cleaned:
        raise ValueError("systemStatus tidak boleh kosong.")

    mapping = {
        "normal": "normal",
        "pumpoff": "pumpOff",
        "pump_off": "pumpOff",
        "needcheck": "needCheck",
        "need_check": "needCheck",
        "flowerror": "flowError",
        "flow_error": "flowError",
    }
    key = cleaned.lower().replace(" ", "_")
    return mapping.get(key, cleaned)


class TelemetryCreate(BaseModel):
    """Payload telemetri sensor dari ESP32 (POST /api/telemetry)."""

    model_config = ConfigDict(extra="ignore")

    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    timestamp: str | None = Field(
        default=None,
        description="Timestamp ISO-8601 opsional; diisi otomatis oleh server jika kosong.",
    )
    airTemperatureC: float | None = Field(default=None, ge=-40.0, le=125.0)
    humidityPercent: float | None = Field(default=None, ge=0.0, le=100.0)
    waterTemperatureC: float | None = Field(default=None, ge=-55.0, le=125.0)
    tdsPpm: float | None = Field(default=None, ge=0.0, le=5000.0)
    waterSensorRaw: int | None = Field(default=None, ge=0, le=4095)
    waterLevelStatus: str = Field(default="Belum dikalibrasi", min_length=1, max_length=64)
    flowLpm: float = Field(default=0.0, ge=0.0, le=100.0)
    pumpOn: bool = Field(default=False)
    systemStatus: str = Field(default="normal")
    isSimulated: bool = Field(default=False)
    sensorValidity: dict[str, Any] | str | bool | None = Field(default=None)

    @field_validator("systemStatus")
    @classmethod
    def validate_system_status(cls, value: str) -> str:
        return _normalize_system_status(value)


class TelemetryItem(BaseModel):
    """Satu titik data telemetri yang tersimpan di backend."""

    id: int
    deviceId: str
    timestamp: str
    airTemperatureC: float | None = None
    humidityPercent: float | None = None
    waterTemperatureC: float | None = None
    tdsPpm: float | None = None
    waterSensorRaw: int | None = None
    waterLevelStatus: str
    flowLpm: float
    pumpOn: bool
    systemStatus: str
    isSimulated: bool
    sensorValidity: dict[str, Any] | str | bool | None = None
    createdAt: str


class TelemetryCreateResponse(BaseModel):
    """Respons setelah telemetri berhasil disimpan."""

    status: str = "ok"
    message: str = "Telemetry saved"
    id: int
    timestamp: str
    data: TelemetryItem


class PumpCommandRequest(BaseModel):
    """Perintah pompa ON/OFF dari aplikasi mobile (POST /api/pump/command)."""

    model_config = ConfigDict(extra="ignore")

    desiredPumpState: PumpDesiredStateType
    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    commandId: str | None = Field(default=None, min_length=1, max_length=64)
    requestedBy: str = Field(default="mobile", min_length=1, max_length=64)

    @field_validator("desiredPumpState", mode="before")
    @classmethod
    def normalize_pump_state(cls, value: Any) -> Any:
        if not isinstance(value, str):
            return value
        normalized = value.strip().upper()
        if normalized not in ("ON", "OFF"):
            raise ValueError("desiredPumpState harus bernilai 'ON' atau 'OFF'.")
        return normalized


class PumpCommandStateResponse(BaseModel):
    """Status perintah & acknowledgement pompa terbaru."""

    status: str = "ok"
    hasCommand: bool
    commandId: str | None = None
    deviceId: str
    desiredPumpState: PumpDesiredStateType
    desiredPumpOn: bool
    requestedBy: str | None = None
    ackStatus: str
    actualPumpOn: bool | None = None
    actualRelayState: str | None = None
    hardwareConnected: bool | None = None
    note: str | None = None
    createdAt: str | None = None
    ackAt: str | None = None


class PumpAckRequest(BaseModel):
    """Laporan eksekusi / status aktual pompa dari ESP32 (POST /api/pump/ack)."""

    model_config = ConfigDict(extra="ignore")

    commandId: str = Field(..., min_length=1, max_length=64)
    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    ackStatus: str = Field(..., min_length=1, max_length=64)
    actualPumpOn: bool | None = None
    actualRelayState: str | None = Field(default=None, max_length=64)
    hardwareConnected: bool = False
    note: str | None = Field(default=None, max_length=256)

    @field_validator("ackStatus")
    @classmethod
    def clean_ack_status(cls, value: str) -> str:
        cleaned = value.strip()
        if not cleaned:
            raise ValueError("ackStatus tidak boleh kosong.")
        return cleaned


class TelemetryLatestResponse(BaseModel):
    """Respons GET /api/telemetry/latest untuk dashboard & grafik Flutter."""

    status: str
    hasData: bool
    count: int
    latest: TelemetryItem | None = None
    history: list[TelemetryItem] = Field(default_factory=list)
    pumpState: PumpCommandStateResponse
