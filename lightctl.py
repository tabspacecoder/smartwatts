#!/Users/mugunth/Documents/Projects/lightctl/.venv/bin/python
"""lightctl - CLI for the Wipro 12W bulb via bulbctl (local LAN, no cloud).

  lightctl status | on | off | toggle
  lightctl brightness 40        0-100 %
  lightctl temp 50              white 0 = coolest, 50 = neutral, 100 = warmest
  lightctl warm | cool          temp presets (80 / 10)
  lightctl colour 30 90 70      hue 0-360, sat 0-100, val 0-100
  lightctl colour orange        named: red orange yellow green cyan blue purple pink white
  lightctl rescan               find the bulb's IP again after router/DHCP changes
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import bulbctl

NAMED = {
    "red": (0, 95, 70), "orange": (26, 95, 70), "yellow": (50, 90, 70),
    "green": (120, 90, 70), "cyan": (185, 90, 70), "blue": (220, 90, 70),
    "purple": (285, 85, 70), "pink": (330, 90, 70), "white": (0, 0, 100),
}


def run(argv):
    if not argv or argv[0] in ("help", "-h", "--help"):
        print(__doc__)
        return 0
    cmd, *args = argv
    if cmd == "status":
        import json
        print(json.dumps(bulbctl.status(), indent=2))
    elif cmd == "on":
        bulbctl.set_power(True)
    elif cmd == "off":
        bulbctl.set_power(False)
    elif cmd == "toggle":
        s = bulbctl.status()
        bulbctl.set_power(not s.get("power", False))
    elif cmd == "brightness":
        if not args:
            raise bulbctl.BulbError("brightness needs 0-100")
        bulbctl.set_brightness(int(args[0]), power_on=True)
    elif cmd == "temp":
        if not args:
            raise bulbctl.BulbError("temp needs 0-100 (0 cool, 100 warm)")
        bulbctl.set_temp_pct(int(args[0]), power_on=True)
    elif cmd == "warm":
        bulbctl.set_temp_pct(80, power_on=True)
    elif cmd == "cool":
        bulbctl.set_temp_pct(10, power_on=True)
    elif cmd in ("colour", "color"):
        if len(args) == 3 and all(a.isdigit() for a in args):
            bulbctl.set_hsv(int(args[0]), int(args[1]), int(args[2]), power_on=True)
        elif args and args[0].lower() in NAMED:
            bulbctl.set_hsv(*NAMED[args[0].lower()], power_on=True)
        else:
            print("usage: colour <h 0-360> <s 0-100> <v 0-100> | colour <name>")
            return 1
    elif cmd == "rescan":
        import json
        import tinytuya
        r = tinytuya.deviceScan(verbose=False, maxretry=20, poll=True)
        cfg = json.loads(bulbctl.CFG_PATH.read_text())
        for ip, info in r.items():
            if (info.get("gwId") or "") == cfg.get("id"):
                cfg["ip"] = ip
                bulbctl.CFG_PATH.write_text(json.dumps(cfg, indent=2))
                print(f"ip -> {ip}")
                break
        else:
            print("device not found on LAN - is the bulb on?")
            return 1
    else:
        print(f"unknown: {cmd} - try 'lightctl help'")
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(run(sys.argv[1:]))
    except bulbctl.BulbError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
    except Exception as e:  # degrade gracefully; never traceback in scripts
        print(f"error: {type(e).__name__}: {e}", file=sys.stderr)
        sys.exit(1)
