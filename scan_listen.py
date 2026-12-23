import tinytuya, json
res = tinytuya.deviceScan(verbose=True, maxretry=40, poll=True, forcescan=False)
json.dump(res, open("scan.json","w"), indent=2, default=str)
print("DONE", json.dumps(res, default=str)[:600])
