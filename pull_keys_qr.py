#!/Users/mugunth/Documents/Projects/lightctl/.venv/bin/python
"""Pull device IDs, local keys, and DP specs via Smart Life QR login.

Uses Tuya's official `tuya-device-sharing-sdk` (the same QR flow Home Assistant
uses), so no iot.tuya.com developer project or active IoT Core trial is needed.

Usage:
  .venv/bin/python pull_keys_qr.py --user-code <SMART_LIFE_USER_CODE>
  .venv/bin/python pull_keys_qr.py            # prompts or reuses saved session
"""
from __future__ import annotations

import argparse
import dataclasses
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

import qrcode
from tuya_sharing import LoginControl, Manager, SharingTokenListener

HERE = Path(__file__).resolve().parent
DEVICES_PATH = HERE / "devices.json"
SESSION_PATH = HERE / ".tuya-sharing-session.json"
QR_PNG_PATH = Path("/tmp/tuya-qr.png")

# Home Assistant's public Tuya Device Sharing client ID & schema
CLIENT_ID = "HA_3y9q4ak7g4ephrvke"
SCHEMA = "haauthorize"


class FileTokenListener(SharingTokenListener):
    def __init__(self, path: Path, meta: dict[str, Any]) -> None:
        self.path = path
        self.meta = meta

    def update_token(self, token_info: dict[str, Any]) -> None:
        self.meta["token_info"] = token_info
        self.path.write_text(json.dumps(self.meta, indent=2) + "\n", encoding="utf-8")


def _json_safe(obj: Any) -> Any:
    if obj is None or isinstance(obj, (bool, int, float, str)):
        return obj
    if isinstance(obj, dict):
        return {str(k): _json_safe(v) for k, v in obj.items()}
    if isinstance(obj, (list, tuple)):
        return [_json_safe(v) for v in obj]
    if dataclasses.is_dataclass(obj):
        return _json_safe(dataclasses.asdict(obj))
    if hasattr(obj, "__dict__"):
        return _json_safe(vars(obj))
    return str(obj)


def _render_qr(qr_url: str, open_image: bool) -> None:
    qr = qrcode.QRCode(border=2)
    qr.add_data(qr_url)
    qr.make(fit=True)

    print("\nScan this QR code in the Smart Life app (Home/Me -> top-right scan icon):\n")
    qr.print_ascii(invert=True)

    img = qr.make_image(fill_color="black", back_color="white")
    img.save(QR_PNG_PATH)
    print(f"\nSaved QR image to {QR_PNG_PATH}")
    if open_image and sys.platform == "darwin":
        subprocess.run(["open", str(QR_PNG_PATH)], check=False)


def _qr_login(user_code: str, open_image: bool, timeout_sec: int) -> dict[str, Any]:
    lc = LoginControl()
    resp = lc.qr_code(CLIENT_ID, SCHEMA, user_code)
    if not resp.get("success"):
        raise SystemExit(
            f"QR request failed: {resp.get('code') or resp.get('errorCode')} {resp.get('msg') or resp.get('errorMsg') or resp}"
        )

    qr_token = resp["result"]["qrcode"]
    _render_qr(f"tuyaSmart--qrLogin?token={qr_token}", open_image=open_image)

    print(f"Waiting up to {timeout_sec}s for you to scan and confirm in Smart Life...")
    deadline = time.monotonic() + timeout_sec
    while time.monotonic() < deadline:
        ok, info = lc.login_result(qr_token, CLIENT_ID, user_code)
        if ok:
            session = {
                "user_code": user_code,
                "terminal_id": info["terminal_id"],
                "endpoint": info["endpoint"],
                "token_info": {
                    "t": info.get("t"),
                    "uid": info.get("uid"),
                    "expire_time": info.get("expire_time"),
                    "access_token": info.get("access_token"),
                    "refresh_token": info.get("refresh_token"),
                },
            }
            SESSION_PATH.write_text(json.dumps(session, indent=2) + "\n", encoding="utf-8")
            os.chmod(SESSION_PATH, 0o600)
            return session
        time.sleep(2)

    raise SystemExit("Timed out waiting for QR scan.")


def _lan_ips_by_id() -> dict[str, dict[str, Any]]:
    try:
        import tinytuya
    except ImportError:
        return {}
    found = tinytuya.deviceScan(verbose=False, maxretry=8, poll=True)
    out: dict[str, dict[str, Any]] = {}
    for ip, info in found.items():
        did = info.get("gwId") or info.get("id")
        if did:
            out[did] = {"ip": ip, "version": info.get("version")}
    return out


def pull_devices(session: dict[str, Any], scan_lan: bool) -> list[dict[str, Any]]:
    listener = FileTokenListener(SESSION_PATH, session)
    mgr = Manager(
        client_id=CLIENT_ID,
        user_code=session["user_code"],
        terminal_id=session["terminal_id"],
        end_point=session["endpoint"],
        token_response=session["token_info"],
        listener=listener,
    )
    mgr.update_device_cache()

    lan = _lan_ips_by_id() if scan_lan else {}
    records: list[dict[str, Any]] = []
    for dev in mgr.device_map.values():
        did = getattr(dev, "id", "")
        lan_info = lan.get(did, {})
        record = {
            "name": getattr(dev, "name", ""),
            "id": did,
            "key": getattr(dev, "local_key", ""),
            "category": getattr(dev, "category", ""),
            "product_name": getattr(dev, "product_name", ""),
            "product_id": getattr(dev, "product_id", ""),
            "ip": lan_info.get("ip") or getattr(dev, "ip", ""),
            "version": lan_info.get("version") or "3.5",
            "online": getattr(dev, "online", False),
            "support_local": getattr(dev, "support_local", False),
            "status": _json_safe(getattr(dev, "status", {})),
            "function": _json_safe(getattr(dev, "function", {})),
            "status_range": _json_safe(getattr(dev, "status_range", {})),
            "local_strategy": _json_safe(getattr(dev, "local_strategy", {})),
        }
        records.append(record)

    DEVICES_PATH.write_text(json.dumps(records, indent=2) + "\n", encoding="utf-8")
    os.chmod(DEVICES_PATH, 0o600)
    return records


def print_safe_summary(records: list[dict[str, Any]]) -> None:
    print(f"\nSaved {len(records)} device(s) to {DEVICES_PATH.name} (mode 600, gitignored).")
    for d in records:
        dps = ", ".join(
            f"dp{dp_id}={info.get('status_code')}"
            for dp_id, info in sorted(d.get("local_strategy", {}).items(), key=lambda x: str(x[0]))
        )
        print(
            f"- {d['name']!r} | cat={d['category']} | product={d['product_name']!r} "
            f"| id={d['id']} | ip={d['ip'] or '?'} | online={d['online']} | key={'yes' if d['key'] else 'no'}"
        )
        if dps:
            print(f"    local DPs: {dps}")
        if d.get("status"):
            print(f"    status: {json.dumps(d['status'])}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Pull Tuya devices and local keys via Smart Life QR login")
    parser.add_argument("--user-code", help="Smart Life User Code (Me -> Settings -> Account and Security)")
    parser.add_argument("--reauth", action="store_true", help="Ignore cached session and request a new QR code")
    parser.add_argument("--no-open", action="store_true", help="Do not auto-open the QR PNG on macOS")
    parser.add_argument("--scan", action="store_true", help="Also run a LAN UDP scan to match local IPs")
    parser.add_argument("--timeout", type=int, default=120, help="Seconds to wait for QR scan (default: 120)")
    args = parser.parse_args()

    session: dict[str, Any] | None = None
    if SESSION_PATH.exists() and not args.reauth:
        session = json.loads(SESSION_PATH.read_text(encoding="utf-8"))

    if session is None:
        user_code = args.user_code or os.environ.get("SMARTLIFE_USER_CODE") or input("Smart Life User Code: ").strip()
        if not user_code:
            raise SystemExit("User Code is required (Smart Life app -> Me -> Settings -> Account and Security).")
        session = _qr_login(user_code, open_image=not args.no_open, timeout_sec=args.timeout)

    records = pull_devices(session, scan_lan=args.scan)
    print_safe_summary(records)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
