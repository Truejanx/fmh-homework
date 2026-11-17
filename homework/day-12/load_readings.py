"""Day 12 - Task 2: the Dataverse Python SDK (PowerPlatform-Dataverse-Client).

1. Create 500 Sensor Readings in ONE call (the SDK turns a list into the CreateMultiple action).
2. Query the last 24 hours of readings for one asset.
3. Diagnostic logging is ON - every HTTP request/response goes to ./dataverse_logs,
   and the Authorization header is written as [REDACTED].

Auth: AzurePowerShellCredential reuses your Connect-AzAccount sign-in (delegated - Dataverse sees YOU).
No secret or token appears anywhere in this file or its output.

Run:  python load_readings.py
"""
import random
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

from azure.identity import AzurePowerShellCredential
from PowerPlatform.Dataverse.client import DataverseClient
from PowerPlatform.Dataverse.core.config import DataverseConfig
from PowerPlatform.Dataverse.core.log_config import LogConfig

ORG = "https://fmhdevcliff26.crm.dynamics.com"
TABLE = "fmh_sensorreading"          # elastic table
ROWS = 500
ASSET = "SENSOR-07"                  # the asset we query afterwards
TAG = "D12-PY"                       # every row starts with this so it can be cleaned up
LOG_DIR = Path(__file__).parent / "dataverse_logs"

config = DataverseConfig(
    log_config=LogConfig(
        log_folder=str(LOG_DIR),
        log_file_prefix="load_readings",
        max_body_bytes=0,            # headers + URLs only; bodies can hold business data
    )
)

now = datetime.now(timezone.utc)
rows = [
    {
        "fmh_name": f"{TAG}-{i:04d}",
        "fmh_assetid": f"SENSOR-{i % 20:02d}",
        "fmh_value": round(18 + random.random() * 10, 2),
        "fmh_readingtime": (now - timedelta(minutes=i * 3)).strftime("%Y-%m-%dT%H:%M:%SZ"),  # spread over 25 h
    }
    for i in range(ROWS)
]

with DataverseClient(ORG, AzurePowerShellCredential(), config) as client:
    # 1. CreateMultiple - a list in, one HTTP call out
    t0 = time.perf_counter()
    ids = client.records.create(TABLE, rows)
    secs = time.perf_counter() - t0
    print(f"CreateMultiple: {len(ids)} rows created in ONE call, {secs:.2f} s ({len(ids) / secs:.0f} rows/s)")
    print(f"  first id: {ids[0]}   last id: {ids[-1]}")

    # 2. Last 24 hours for one asset
    since = (now - timedelta(hours=24)).strftime("%Y-%m-%dT%H:%M:%SZ")
    flt = f"fmh_assetid eq '{ASSET}' and fmh_readingtime ge {since} and startswith(fmh_name,'{TAG}-')"
    result = client.records.list(
        TABLE,
        filter=flt,
        select=["fmh_name", "fmh_assetid", "fmh_value", "fmh_readingtime"],
        orderby=["fmh_readingtime desc"],
    )
    readings = list(result)
    print(f"\nQuery: {ASSET}, last 24 h (since {since})")
    print(f"  filter: {flt}")
    print(f"  {len(readings)} readings found (rows older than 24 h are excluded)\n")
    print(f"  {'name':<14} {'asset':<10} {'value':>6}  reading time (UTC)")
    for r in readings:
        print(f"  {r['fmh_name']:<14} {r['fmh_assetid']:<10} {float(r['fmh_value']):>6.2f}  {r['fmh_readingtime']}")
    if readings:
        vals = [float(r["fmh_value"]) for r in readings]
        print(f"\n  min {min(vals):.2f}  max {max(vals):.2f}  avg {sum(vals) / len(vals):.2f}")

# 3. Prove the token never reached the log file
print("\nDiagnostic log check:")
for log in sorted(LOG_DIR.glob("load_readings*.log")):
    text = log.read_text(encoding="utf-8", errors="replace")
    auth_lines = [ln.strip() for ln in text.splitlines() if "authorization" in ln.lower()]
    print(f"  {log.name}: {len(text.splitlines())} lines")
    for ln in auth_lines[:3]:
        print(f"    {ln[:160]}")
    print(f"  contains 'Bearer eyJ' (a real token)? {'YES - LEAK!' if 'Bearer eyJ' in text else 'no'}")
    print(f"  contains '[REDACTED]'?                 {'yes' if '[REDACTED]' in text else 'no'}")
