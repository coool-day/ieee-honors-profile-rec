"""Read this lab's PostgreSQL DDL, preserving the original object definitions."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
DOMAINS = [
    "用户与学期",
    "四维学术事实",
    "标签与审核",
    "画像快照",
    "推荐与反馈",
    "隐私与审计",
]
COLORS = ["#2258bf", "#008678", "#7846b8", "#087ca8", "#be6109", "#ba4168"]


def read(number):
    return next(ROOT.glob(f"{number}_*.sql")).read_text(encoding="utf-8-sig")


def fields(body):
    # Split only at top level (numeric precision, IN lists and composite keys).
    start = depth = 0
    quoted = False
    for i, char in enumerate(body):
        if char == "'":
            quoted = not quoted
        elif not quoted:
            depth += (char == "(") - (char == ")")
            if not depth and char == ",":
                yield body[start:i].strip()
                start = i + 1
    yield body[start:].strip()


def model():
    schema, objects = read("01"), read("02")
    guide = next(ROOT.glob("00_*.md")).read_text(encoding="utf-8-sig")
    entities = {
        code: title
        for title, code in re.findall(
            r"^\| E\d+ \| (.*?) \| \x60(\w+)\x60", guide, re.MULTILINE
        )
    }
    associations = {
        code: title
        for title, code in re.findall(
            r"^\| ([^|]+?) \| \x60(\w+)\x60 \| \x60\w+ \([01],n\)", guide, re.MULTILINE
        )
    }
    comments = dict(
        re.findall(r"COMMENT ON (?:COLUMN|TABLE)\s+([\w.]+) IS '([^']+)';", schema)
    )
    tables, edges, arcs = [], [], []
    for match in re.finditer(r"CREATE TABLE (\w+) \((.*?)\n\);", schema, re.DOTALL):
        name, body = match.groups()
        domain = int(re.findall(r"-- 模块 (\d+)", schema[: match.start()])[-1]) - 1
        columns, checks, keys = [], [], []
        for item in fields(body):
            if "CHECK" in item:
                checks.append(item[item.index("CHECK") :])
                if "exclusive_arc" in item:
                    arcs.append(
                        {
                            "table": name,
                            "sql": item,
                            "columns": sorted(set(re.findall(r"target_\w+_id", item))),
                        }
                    )
            if item.startswith(("PRIMARY", "CONSTRAINT")):
                key = re.search(r"(PRIMARY KEY|UNIQUE) \((.*?)\)", item)
                if key:
                    keys.append((key[1] == "PRIMARY KEY", key[2].split(", ")))
                continue
            col, dtype = item.split()[:2]
            fk = re.search(r"REFERENCES (\w+)\((\w+)\)", item)
            columns.append(
                {
                    "name": col,
                    "type": dtype,
                    "pk": "PRIMARY KEY" in item,
                    "uq": "UNIQUE" in item,
                    "required": "NOT NULL" in item,
                    "fk": fk[1] if fk else None,
                    "ref": fk[2] if fk else None,
                    "sql": item,
                    "comment": comments.get(name + "." + col, ""),
                }
            )
        for col in columns:
            for pk, names in keys:
                if col["name"] in names:
                    col["pk" if pk else "uq"] = True
            col["required"] |= col["pk"]
            if col["fk"]:
                edges.append(
                    {
                        "source": name,
                        "target": col["fk"],
                        "column": col["name"],
                        "ref": col["ref"],
                        "one": "1,1" if col["required"] else "0,1",
                        "many": "0,1"
                        if "UNIQUE" in col["sql"]
                        else "1,n"
                        if name == "profile_snapshot_dim"
                        and col["name"] == "snapshot_id"
                        else "0,n",
                    }
                )
        tables.append(
            {
                "name": name,
                "title": (entities | associations)[name],
                "association": name in associations,
                "domain": domain,
                "columns": columns,
                "checks": checks,
                "comment": comments[name],
                "sql": match[0],
            }
        )

    def extract(pattern, sql=objects):
        return [
            {"name": m[1], "sql": m[0]}
            for m in re.finditer(pattern, sql, re.DOTALL | re.MULTILINE)
        ]

    mv = extract(r"^CREATE MATERIALIZED VIEW (\w+).*?;")
    views = extract(r"^CREATE OR REPLACE VIEW (\w+).*?;")
    known = {c["name"]: c for table in tables for c in table["columns"]}
    for view in mv + views:
        select = view["sql"].split("\nSELECT\n")[-1].split("\nFROM ")[0]
        view["columns"] = []
        for part in fields(select):
            key = re.search(r"(\w+)$", part)[1]
            origin = known.get(key, {})
            dtype = origin.get("type", "NUMERIC")
            if key.startswith("visible_") or key == "full_path":
                dtype = "JSONB" if key == "visible_top_tags" else "TEXT"
            elif key.endswith(("_cnt", "_recommendations")) or key == "root_tag_id":
                dtype = "BIGINT"
            elif key.endswith("_count") or key == "depth":
                dtype = "INT"
            elif key == "refreshed_at":
                dtype = "TIMESTAMPTZ"
            view["columns"].append(
                {
                    "name": key,
                    "sql": part,
                    "type": {"BIGSERIAL": "BIGINT", "SERIAL": "INT"}.get(dtype, dtype),
                    "comment": origin.get("comment", ""),
                }
            )
    mv[0].update(title="学生画像宽表", domain=3)
    indexes = extract(r"^CREATE INDEX IF NOT EXISTS (\w+).*?;")
    extra = extract(
        r"^CREATE (?:UNIQUE )?INDEX (?!IF )(\w+).*?;", schema + "\n" + objects
    )
    groups = []
    for m in re.finditer(
        r"^-- 4\.\d (.*?)\n(.*?)(?=^-- 4\.|^-- ===)", objects, re.DOTALL | re.MULTILINE
    ):
        groups.append(
            {
                "name": m[1],
                "sql": m[2].strip(),
                "triggers": extract(r"^CREATE TRIGGER (\w+).*?;", m[2]),
            }
        )
    routines = extract(
        r"^CREATE OR REPLACE (?:PROCEDURE|FUNCTION) (?!fn_trg_)(\w+).*?^\$\$;"
    )
    return {
        "domains": DOMAINS,
        "colors": COLORS,
        "tables": tables,
        "foreign_keys": edges,
        "exclusive_arcs": arcs,
        "cdm": {"entities": list(entities), "associations": list(associations)},
        "ldm": [t["name"] for t in tables],
        "pdm": [t["name"] for t in tables],
        "materialized_views": mv,
        "views": views,
        "indexes": indexes,
        "auxiliary_indexes": extra,
        "trigger_groups": groups,
        "routines": routines,
    }


if __name__ == "__main__":
    m = model()
    print({k: len(v) for k, v in m.items()}, m["cdm"])
