"""Export only the in-memory demo, with a fixed SQLite clock for reproducibility."""

import json
import os
import sys
from contextlib import closing
from pathlib import Path
from unittest.mock import patch

APP = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(APP.parent))

from app.backend.db import Runtime, demo
from database_design.model import model


def export():
    schema = model()
    with closing(demo.connect()) as conn:
        # NOW() is translated to CURRENT_TIMESTAMP by the demo SQL adapter.
        conn.create_function("current_timestamp", 0, lambda: "2026-12-18 00:00:00")
        with (
            patch.dict(os.environ, IEEE_FORCE_DEMO="1"),
            patch.object(demo, "connect", return_value=conn),
        ):
            runtime = Runtime()
        db = runtime.demo
        return {
            "schema": schema,
            "tables": {t: db.all(f"SELECT * FROM {t}") for t in schema["pdm"]},
            "v_tag_hierarchy": db.all(
                "SELECT * FROM v_tag_hierarchy ORDER BY full_path"
            ),
            "mv_student_profile_wide": db.all("SELECT * FROM mv_student_profile_wide"),
        }


if __name__ == "__main__":
    out = APP / "frontend" / "public" / "static-seed.json"
    out.parent.mkdir(exist_ok=True)
    payload = export()
    data = json.dumps(
        payload, ensure_ascii=False, separators=(",", ":"), allow_nan=False
    )
    out.write_bytes(data.encode("utf-8"))
    saved = json.loads(out.read_bytes())
    assert saved == payload and len(saved["tables"]) == 26
    print(f"{out.name} {out.stat().st_size} bytes | 26 tables | JSON round-trip PASS")
