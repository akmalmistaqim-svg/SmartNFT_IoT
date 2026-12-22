"""Pydantic contracts for the local Smart NFT API."""

from typing import Any, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator

SystemStatusType = Literal["normal", "pumpOff", "needCheck", "flowError"]
PumpDesiredStateType = Literal["ON", "OFF"]
DeviceActionType = Literal["open_setup_ap", "check_ota"]
SensorHealthType = Literal[
    "normal", "suspected_disconnected", "disconnected", "recovering", "disabled"
]


def _normalize_system_status(value: str) -> str:
    cleaned = value.strip()
    if not cleaned:
        raise ValueError("systemStatus tidak boleh kosong.")
    mapping = {
        "normal": "normal", "pumpoff": "pumpOff", "pump_off": "pumpOff",
        "needcheck": "needCheck", "need_check": "needCheck",
        "flowerror": "flowError", "flow_error": "flowError",
    }
    return mapping.get(cleaned.lower().replace(" ", "_"), cleaned)


class TelemetryCreate(BaseModel):
    model_config = ConfigDict(extra="ignore")
    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    timestamp: str | None = None
    airTemperatureC: float | None = Field(default=None, ge=-40.0, le=125.0)
    humidityPercent: float | None = Field(default=None, ge=0.0, le=100.0)
    waterTemperatureC: float | None = Field(default=None, ge=-55.0, le=125.0)
    # PPM remains nullable for old clients; new clients send raw ADC and volts.
    tdsPpm: float | None = Field(default=None, ge=0.0, le=5000.0)
    tdsRaw: int | None = Field(default=None, ge=0, le=4095)
    tdsVoltage: float | None = Field(default=None, ge=0.0, le=3.6)
    waterSensorRaw: int | None = Field(default=None, ge=0, le=4095)
    waterLevelStatus: str = Field(default="Belum dikalibrasi", min_length=1, max_length=64)
    flowLpm: float = Field(default=0.0, ge=0.0, le=100.0)
    pumpOn: bool = False
    systemStatus: str = "normal"
    isSimulated: bool = False
    sensorValidity: dict[str, Any] | str | bool | None = None
    sensorStatuses: dict[str, SensorHealthType] = Field(default_factory=dict)
    firmwareVersion: str | None = Field(default=None, max_length=32)
    wifiSsid: str | None = Field(default=None, max_length=64)
    localIp: str | None = Field(default=None, max_length=45)

    @field_validator("systemStatus")
    @classmethod
    def validate_system_status(cls, value: str) -> str:
        return _normalize_system_status(value)


class TelemetryItem(BaseModel):
    id: int
    deviceId: str
    timestamp: str
    airTemperatureC: float | None = None
    humidityPercent: float | None = None
    waterTemperatureC: float | None = None
    tdsPpm: float | None = None
    tdsRaw: int | None = None
    tdsVoltage: float | None = None
    waterSensorRaw: int | None = None
    waterLevelStatus: str
    flowLpm: float
    pumpOn: bool
    systemStatus: str
    isSimulated: bool
    sensorValidity: dict[str, Any] | str | bool | None = None
    sensorStatuses: dict[str, SensorHealthType] = Field(default_factory=dict)
    firmwareVersion: str | None = Field(default=None, max_length=32)
    wifiSsid: str | None = Field(default=None, max_length=64)
    localIp: str | None = Field(default=None, max_length=45)
    createdAt: str


class TelemetryCreateResponse(BaseModel):
    status: str = "ok"
    message: str = "Telemetry saved"
    id: int
    timestamp: str
    data: TelemetryItem
    deviceStatus: "DeviceStatusResponse"


class PumpCommandRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")
    desiredPumpState: PumpDesiredStateType
    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    commandId: str | None = Field(default=None, min_length=1, max_length=64)
    requestedBy: str = Field(default="mobile", min_length=1, max_length=64)

    @field_validator("desiredPumpState", mode="before")
    @classmethod
    def normalize_pump_state(cls, value: Any) -> Any:
        if isinstance(value, str):
            value = value.strip().upper()
            if value not in ("ON", "OFF"):
                raise ValueError("desiredPumpState harus bernilai 'ON' atau 'OFF'.")
        return value


class PumpCommandStateResponse(BaseModel):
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
        value = value.strip()
        if not value:
            raise ValueError("ackStatus tidak boleh kosong.")
        return value


class SensorEventResponse(BaseModel):
    eventId: int
    deviceId: str
    sensorKey: str
    status: str
    severity: str
    message: str
    createdAt: str
    isSimulated: bool


class DeviceStatusResponse(BaseModel):
    deviceId: str
    isOnline: bool
    lastSeen: str | None = None
    ageSeconds: float | None = None
    offlineAfterSeconds: int
    firmwareVersion: str | None = None
    wifiSsid: str | None = None
    localIp: str | None = None
    sensorStatuses: dict[str, SensorHealthType] = Field(default_factory=dict)
    notifications: list[SensorEventResponse] = Field(default_factory=list)


class DeviceCommandRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")
    action: DeviceActionType
    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    commandId: str | None = Field(default=None, min_length=1, max_length=64)
    otaBaseUrl: str | None = Field(default=None, max_length=256)
    requestedBy: str = Field(default="mobile", min_length=1, max_length=64)

    @field_validator("otaBaseUrl")
    @classmethod
    def clean_ota_base_url(cls, value: str | None) -> str | None:
        if value is None:
            return None
        cleaned = value.strip().rstrip("/")
        if not cleaned:
            return None
        if not cleaned.startswith(("http://", "https://")):
            raise ValueError("otaBaseUrl harus diawali http:// atau https://")
        return cleaned


class DeviceCommandStateResponse(BaseModel):
    status: str = "ok"
    hasCommand: bool
    commandId: str | None = None
    deviceId: str
    action: str | None = None
    otaBaseUrl: str | None = None
    requestedBy: str | None = None
    ackStatus: str
    note: str | None = None
    createdAt: str | None = None
    ackAt: str | None = None


class DeviceCommandAckRequest(BaseModel):
    model_config = ConfigDict(extra="ignore")
    commandId: str = Field(..., min_length=1, max_length=64)
    deviceId: str = Field(default="esp32-nft-01", min_length=1, max_length=64)
    ackStatus: str = Field(..., min_length=1, max_length=64)
    note: str | None = Field(default=None, max_length=256)

    @field_validator("ackStatus")
    @classmethod
    def clean_device_ack_status(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("ackStatus tidak boleh kosong.")
        return value


class TelemetryLatestResponse(BaseModel):
    status: str
    hasData: bool
    count: int
    latest: TelemetryItem | None = None
    history: list[TelemetryItem] = Field(default_factory=list)
    pumpState: PumpCommandStateResponse
    deviceStatus: DeviceStatusResponse
