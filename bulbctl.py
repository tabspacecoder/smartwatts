"""Shared control library for the Wipro 12W RGB bulb (Tuya LAN protocol 3.5).

Reads bulb.json: {id, key, ip, version}. All commands are local (TCP 6668),
no cloud involved. Raises BulbError with human messages; UIs catch these.
"""
from __future__ import annotations

import json
import time
from pathlib import Path

import tinytuya

HERE = Path(__file__).resolve().parent
CFG_PATH = HERE / "bulb.json"

# DP map (verified against the live bulb, Nov 2026):
#  20 power (bool) · 21 mode ("white"/"colour"/...) · 22 brightness 10-1000
#  23 white temperature 0-1000 (0 = coolest, 1000 = warmest) · 24 colour hsv16
DP_POWER, DP_MODE, DP_BRIGHT, DP_TEMP, DP_COLOUR = 20, 21, 22, 23, 24
BRIGHT_MIN, BRIGHT_MAX = 10, 1000

ERROR_NO_KEY = "bulb.json has no local key - run wizard (see tuya-keys-ref.md)"


class BulbError(Exception):
    pass


def _cfg() -> dict:
    if not CFG_PATH.exists():
        raise BulbError(f"config missing: {CFG_PATH}")
    cfg = json.loads(CFG_PATH.read_text())
    if not cfg.get("key"):
        raise BulbError(ERROR_NO_KEY)
    return cfg


def connect() -> tinytuya.BulbDevice:
    cfg = _cfg()
    d = tinytuya.BulbDevice(cfg["id"], address=cfg["ip"], local_key=cfg["key"],
                            version=cfg.get("version", "3.5"), persist=True)
    d.set_socketTimeout(4)
    return d


def _set_dps(d, dps: dict) -> None:
    d.set_multiple_values(dps)


def status(clean: bool = True) -> dict:
    d = connect()
    dps = d.status().get("dps", {})
    if not clean:
        return dps
    on = dps.get("20")
    bright_raw = dps.get("22")
    temp_raw = dps.get("23")
    return {
        "power": bool(on) if isinstance(on, bool) else None,
        "mode": dps.get("21", "?"),
        "brightness_pct": round((bright_raw - BRIGHT_MIN) * 100 / (BRIGHT_MAX - BRIGHT_MIN))
                          if isinstance(bright_raw, (int, float)) else None,
        "temp_pct": round(100 - (temp_raw * 100 / 1000)) if isinstance(temp_raw, (int, float)) else None,
            # temp_pct: 0 = coolest, 100 = warmest
    }


def set_power(on: bool) -> None:
    d = connect()
    d.set_status(on, DP_POWER)
    time.sleep(0.3)


def set_brightness(pct: int, power_on: bool | None = None) -> None:
    pct = max(0, min(100, int(pct)))
    d = connect()
    raw = int(round(BRIGHT_MIN + (BRIGHT_MAX - BRIGHT_MIN) * pct / 100.0))
    d.set_status(raw, DP_BRIGHT)
    if power_on is True:
        d.set_status(True, DP_POWER)
    time.sleep(0.3)


def set_temp_pct(pct: int, power_on: bool | None = None) -> None:
    """pct: 0 = coolest white, 50 = neutral, 100 = warmest."""
    pct = max(0, min(100, int(pct)))
    d = connect()
    raw = int(round(1000 - pct * 1000 / 100.0))
    _set_dps(d, {str(DP_MODE): "white", str(DP_TEMP): raw})
    if power_on is True:
        d.set_status(True, DP_POWER)
    time.sleep(0.3)


def set_hsv(h: int, s: int, v: int, power_on: bool | None = None) -> None:
    """h 0-360, s 0-100, v 0-100. Writes DP24 hsv16 and switches to colour mode."""
    d = connect()
    h16 = int(round(h * 360 / 360 * 360))  # bulb expects hue in 0-360
    dps24 = f"{h16 % 360:04x}{int(s * 10):04x}{int(v * 10):04x}"
    _set_dps(d, {str(DP_COLOUR): dps24, str(DP_MODE): "colour"})
    if power_on is True:
        d.set_status(True, DP_POWER)
    time.sleep(0.3)
