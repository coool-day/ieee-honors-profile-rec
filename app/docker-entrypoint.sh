#!/bin/sh
set -eu

python - <<'PY'
import time

import psycopg
from seed_pg import seed

for attempt in range(30):
    try:
        conn = psycopg.connect(connect_timeout=3)
        break
    except psycopg.OperationalError:
        if attempt == 29:
            raise
        time.sleep(2)

with conn:
    if not conn.execute("SELECT EXISTS (SELECT FROM student)").fetchone()[0]:
        seed(conn)
        print("Loaded coursework sample data.")
    else:
        print("Student data already present. Skipping seed.")
PY

exec uvicorn backend.main:app --host 0.0.0.0 --port 8000 --workers 1
