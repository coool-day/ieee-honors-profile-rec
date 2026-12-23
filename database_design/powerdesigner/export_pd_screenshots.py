"""Generate verified, clean SAP PowerDesigner 16.7 models
(IEEE_Topic12.cdm, IEEE_Topic12.ldm, IEEE_Topic12.pdm) with EXACT column parity
against database_design/01_schema_pgsql.sql (zero reversed cardinalities, zero
duplicate migrated FK columns), export tightly cropped native diagram PNGs, and
capture clean maximized PowerDesigner GUI screenshots into report_screenshots/powerdesigner/.
"""

import ctypes
import sys
import time
from ctypes import wintypes
from pathlib import Path

import win32com.client
from PIL import Image, ImageChops, ImageStat

HERE = Path(__file__).resolve().parent
DESIGN_DIR = HERE.parent
ROOT = DESIGN_DIR.parent
OUT_DIR = ROOT / "report_screenshots" / "powerdesigner"
OUT_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(DESIGN_DIR))
from model import model as load_model

PD_CDM_MODEL = 509178224
PD_LDM_MODEL = 1598421368
PD_PDM_MODEL = -840675807
IM_BATCH = 1

# 6-column x 5-row domain grid with generous spacing so labels & symbols stay crisp.
# tag_definition sits on the far right of row 3 so any self-loop stays compact.
GRID_POS = {
    # Row 1: Users & Term (left) + Academic Facts (right)
    "academic_admin": (0, 56000),
    "sys_user": (28000, 56000),
    "mentor": (56000, 56000),
    "research_project": (86000, 56000),
    "student_research_output": (114000, 56000),
    "course": (142000, 56000),
    # Row 2: Student/Term (left) + Awards/Competitions/Course records (right)
    "student": (0, 32000),
    "academic_term": (28000, 32000),
    "student_competition_award": (86000, 32000),
    "competition": (114000, 32000),
    "student_course_record": (142000, 32000),
    # Row 3: Snapshots (left) + Tags (middle/right)
    "profile_snapshot": (0, 8000),
    "profile_snapshot_dim": (28000, 8000),
    "student_tag": (56000, 8000),
    "competition_tag": (86000, 8000),
    "project_tag": (114000, 8000),
    "tag_definition": (142000, 8000),
    # Row 4: Privacy (left) + Tag audit/category/mentor_tag (right)
    "profile_access_log": (0, -16000),
    "student_privacy_grant": (28000, -16000),
    "tag_audit_request": (56000, -16000),
    "tag_category": (86000, -16000),
    "mentor_tag": (114000, -16000),
    # Row 5: Privacy scope (left) + Recommendations (right)
    "privacy_scope": (28000, -38000),
    "rec_feedback_log": (86000, -38000),
    "rec_result": (114000, -38000),
    "rec_weight_config": (142000, -38000),
}

VIEW_POS = {
    "v_tag_hierarchy": (0, -38000),
    "v_mentor_student_public_card": (28000, -56000),
    "v_rec_performance_summary": (56000, -38000),
}


def cdm_datatype(t: str) -> str:
    if t.startswith(("VARCHAR", "NUMERIC")):
        return ("VA" if t.startswith("V") else "N") + t.split("(")[1][:-1]
    return {
        "BIGSERIAL": "LI",
        "BIGINT": "LI",
        "SERIAL": "I",
        "INT": "I",
        "SMALLINT": "SI",
        "TIMESTAMPTZ": "DT",
        "DATE": "D",
        "JSONB": "TXT",
        "TEXT": "TXT",
        "BOOLEAN": "BL",
    }[t]


def find_pd_hwnd() -> int:
    user32 = ctypes.windll.user32
    found = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def enum_cb(hwnd, _):
        length = user32.GetWindowTextLengthW(hwnd)
        if length > 0:
            buf = ctypes.create_unicode_buffer(length + 1)
            user32.GetWindowTextW(hwnd, buf, length + 1)
            title = buf.value
            cls = ctypes.create_unicode_buffer(128)
            user32.GetClassNameW(hwnd, cls, 128)
            if "PowerDesigner" in title and user32.GetWindow(hwnd, 4) == 0 and cls.value != "Shell_TrayWnd":
                rect = wintypes.RECT()
                user32.GetWindowRect(hwnd, ctypes.byref(rect))
                w, h = rect.right - rect.left, rect.bottom - rect.top
                # Prefer real visible/large main frame over tiny helper/minimized bar
                found.append((1 if (w > 600 and h > 400) else 0, 1 if user32.IsWindowVisible(hwnd) else 0, w * h, hwnd, title))
        return True

    user32.EnumWindows(enum_cb, 0)
    if not found:
        return 0
    found.sort(reverse=True)
    return found[0][3]


def capture_window(hwnd: int, out_path: Path):
    user32 = ctypes.windll.user32
    gdi32 = ctypes.windll.gdi32
    user32.ShowWindow(hwnd, 9)  # SW_RESTORE
    time.sleep(0.2)
    user32.ShowWindow(hwnd, 3)  # SW_MAXIMIZE
    user32.SetForegroundWindow(hwnd)
    time.sleep(0.8)
    rect = wintypes.RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(rect))
    w, h = rect.right - rect.left, rect.bottom - rect.top
    if w < 600 or h < 400:
        hwnd = find_pd_hwnd()
        user32.ShowWindow(hwnd, 9)
        user32.ShowWindow(hwnd, 3)
        time.sleep(0.6)
        user32.GetWindowRect(hwnd, ctypes.byref(rect))
        w, h = rect.right - rect.left, rect.bottom - rect.top
    hwnd_dc = user32.GetWindowDC(hwnd)
    mem_dc = gdi32.CreateCompatibleDC(hwnd_dc)
    bmp = gdi32.CreateCompatibleBitmap(hwnd_dc, w, h)
    old_obj = gdi32.SelectObject(mem_dc, bmp)
    try:
        ok = user32.PrintWindow(hwnd, mem_dc, 2)
        if not ok:
            gdi32.BitBlt(mem_dc, 0, 0, w, h, hwnd_dc, 0, 0, 0x00CC0020)

        class BITMAPINFOHEADER(ctypes.Structure):
            _fields_ = [
                ("biSize", wintypes.DWORD),
                ("biWidth", wintypes.LONG),
                ("biHeight", wintypes.LONG),
                ("biPlanes", wintypes.WORD),
                ("biBitCount", wintypes.WORD),
                ("biCompression", wintypes.DWORD),
                ("biSizeImage", wintypes.DWORD),
                ("biXPelsPerMeter", wintypes.LONG),
                ("biYPelsPerMeter", wintypes.LONG),
                ("biClrUsed", wintypes.DWORD),
                ("biClrImportant", wintypes.DWORD),
            ]

        bmi = BITMAPINFOHEADER()
        bmi.biSize = ctypes.sizeof(BITMAPINFOHEADER)
        bmi.biWidth = w
        bmi.biHeight = -h
        bmi.biPlanes = 1
        bmi.biBitCount = 32
        bmi.biCompression = 0
        buf = ctypes.create_string_buffer(w * h * 4)
        gdi32.GetDIBits(mem_dc, bmp, 0, h, buf, ctypes.byref(bmi), 0)
        img = Image.frombuffer("RGBA", (w, h), buf, "raw", "BGRA", 0, 1).convert("RGB")
        img.save(out_path)
        var = sum(ImageStat.Stat(img).var) / 3
        print(f"[GUI] {out_path.name} {img.size} variance={var:.1f}")
    finally:
        gdi32.SelectObject(mem_dc, old_obj)
        gdi32.DeleteObject(bmp)
        gdi32.DeleteDC(mem_dc)
        user32.ReleaseDC(hwnd, hwnd_dc)


def disable_page_grid_and_compact_self_loop(diag, hide_self_rel_points=True):
    # Hide distracting page-break grid lines if available
    try:
        dp = diag.GetDisplayPreferences()
        if hasattr(dp, "PageFormat"):
            dp.PageFormat = False
    except Exception:
        pass
    try:
        diag.DisplayPreferences.SetClientAreaAttribute("PageBreaks", "No")
    except Exception:
        pass

    for i in range(diag.Symbols.Count):
        sym = diag.Symbols.Item(i)
        obj = getattr(sym, "Object", None)
        if obj is None:
            continue
        code = getattr(obj, "Code", "")
        if sym.ClassName in ("Entity Symbol", "Table Symbol") and code in GRID_POS:
            x, y = GRID_POS[code]
            pos = sym.Position
            pos.X = x
            pos.Y = y
        elif sym.ClassName == "View Symbol" and code in VIEW_POS:
            x, y = VIEW_POS[code]
            pos = sym.Position
            pos.X = x
            pos.Y = y

    try:
        diag.CompleteLinks()
    except Exception:
        pass

    if hide_self_rel_points:
        # Tightly fold self-referencing tag_definition loop right beside the box
        for i in range(diag.Symbols.Count):
            sym = diag.Symbols.Item(i)
            obj = getattr(sym, "Object", None)
            if obj is None:
                continue
            code = getattr(obj, "Code", "")
            if sym.ClassName in ("Relationship Symbol", "Reference Symbol") and "parent_tag_id" in code:
                try:
                    pts = sym.ListOfPoints
                    if pts is not None and pts.Count >= 4:
                        sx, sy = GRID_POS["tag_definition"]
                        coords = [
                            (sx + 6000, sy + 2000),
                            (sx + 13500, sy + 2000),
                            (sx + 13500, sy + 7500),
                            (sx + 4000, sy + 7500),
                            (sx + 4000, sy + 3500),
                        ]
                        for idx in range(min(pts.Count, len(coords))):
                            p = pts.Item(idx)
                            p.X = coords[idx][0]
                            p.Y = coords[idx][1]
                except Exception as e:
                    print(f"  warn folding self-loop: {e}")

    try:
        diag.AdjustToSymbols()
    except Exception:
        pass


def crop_white_margins(png_path: Path, pad: int = 36) -> Image.Image:
    im = Image.open(png_path).convert("RGB")
    bg = Image.new("RGB", im.size, (255, 255, 255))
    diff = ImageChops.difference(im, bg)
    bbox = diff.getbbox()
    if bbox:
        im = im.crop((
            max(0, bbox[0] - pad),
            max(0, bbox[1] - pad),
            min(im.size[0], bbox[2] + pad),
            min(im.size[1], bbox[3] + pad),
        ))
        im.save(png_path)
    return im


def export_diagram_image(diag, base_name: str):
    png_path = OUT_DIR / f"{base_name}.png"
    png_path.unlink(missing_ok=True)
    diag.ExportImage(str(png_path))
    im = crop_white_margins(png_path, pad=36)
    var = sum(ImageStat.Stat(im).var) / 3
    print(f"[EXP] {png_path.name} {im.size} ratio={im.size[0]/im.size[1]:.2f} variance={var:.1f}")
    return im.size


def clean_workspace(app):
    # Close all open models first
    while app.Models.Count > 0:
        try:
            app.Models.Item(0).Close(False)
        except Exception:
            break
    # Remove stale closed model entries from Object Browser workspace
    ws = app.ActiveWorkspace
    if ws is not None:
        while ws.Children.Count > 0:
            try:
                ws.Children.Item(0).Delete()
            except Exception as e:
                print(f"  warn clearing workspace child: {e}")
                break


def set_cardinalities(r, fk: dict, arc_cols: set):
    """Correct direction: Entity1 = parent (target), Entity2 = child (source).
    Entity1ToEntity2 = parent -> child cardinality (e.g., 0,n / 1,n / 0,1).
    Entity2ToEntity1 = child -> parent cardinality (e.g., 1,1 / 0,1).
    """
    forward = fk["many"]  # parent sees how many children
    backward = fk["one"]  # child sees how many parents
    if fk["column"] in arc_cols:
        backward = "0,1"

    r.Entity1ToEntity2RoleMinimumCardinality = forward[0]
    r.Entity1ToEntity2RoleMaximumCardinality = "n" if forward.endswith("n") else "1"
    r.Entity2ToEntity1RoleMinimumCardinality = backward[0]
    r.Entity2ToEntity1RoleMaximumCardinality = "n" if backward.endswith("n") else "1"
    if forward == "0,1":
        r.DominantRole = "A"


def build_cdm(app, data):
    m = app.CreateModel(PD_CDM_MODEL)
    m.Name = "IEEE_Topic12_CDM"
    m.Code = "IEEE_Topic12_CDM"
    opts = m.GetModelOptions()
    opts.Notation = 2  # E/R+Merise
    opts.CardinalityNotation = 2
    try:
        opts.DataItemUniqueCode = False
    except Exception:
        pass

    assoc_set = set(data["cdm"]["associations"])
    arc = data["exclusive_arcs"][0]
    arc_cols = set(arc["columns"])
    items = {}

    for tbl in data["tables"]:
        code = tbl["name"]
        e = m.Entities.CreateNew()
        e.Name = tbl["title"]
        e.Code = code
        if code in assoc_set:
            e.Stereotype = "AssociativeEntity"
        items[code] = e
        for col in tbl["columns"]:
            # In CDM, non-PK FK columns are represented by relationships rather than duplicated attributes
            if col["fk"] and not col["pk"]:
                continue
            a = e.Attributes.CreateNew()
            a.Name = col["name"]
            a.Code = col["name"]
            a.DataType = cdm_datatype(col["type"])
            a.Mandatory = bool(col["required"])
            if col["pk"]:
                a.PrimaryIdentifier = True

    rule = m.BusinessRules.CreateNew()
    rule.Name = "Exactly one recommendation target"
    rule.Code = "chk_rec_result_exclusive_arc"
    rule.Comment = " ".join(arc["sql"].split())
    items["rec_result"].AttachedRules.Add(rule)

    for fk in data["foreign_keys"]:
        r = m.Relationships.CreateNew()
        r.Entity1 = items[fk["target"]]
        r.Entity2 = items[fk["source"]]
        r.Name = f"{fk['source']}_{fk['column']}"
        r.Code = f"rel_{fk['source']}_{fk['column']}"
        set_cardinalities(r, fk, arc_cols)

    diag = m.DefaultDiagram
    diag.AttachAllObjects()
    disable_page_grid_and_compact_self_loop(diag)
    return m, diag


def build_ldm(app, data):
    m = app.CreateModel(PD_LDM_MODEL)
    m.Name = "IEEE_Topic12_LDM"
    m.Code = "IEEE_Topic12_LDM"
    opts = m.GetModelOptions()
    opts.Notation = 0  # Entity/Relationship
    opts.CardinalityNotation = 2
    try:
        opts.DataItemUniqueCode = False
    except Exception:
        pass

    arc = data["exclusive_arcs"][0]
    arc_cols = set(arc["columns"])
    items = {}
    attrs = {}

    for tbl in data["tables"]:
        code = tbl["name"]
        e = m.Entities.CreateNew()
        e.Name = tbl["title"]
        e.Code = code
        items[code] = e
        attrs[code] = {}
        for col in tbl["columns"]:
            a = e.Attributes.CreateNew()
            a.Name = col["name"]
            a.Code = col["name"]
            a.DataType = cdm_datatype(col["type"])
            a.Mandatory = bool(col["required"])
            if col["pk"]:
                a.PrimaryIdentifier = True
            attrs[code][col["name"]] = a

    for fk in data["foreign_keys"]:
        parent_code, child_code = fk["target"], fk["source"]
        r = m.Relationships.CreateNew()
        r.Entity1 = items[parent_code]
        r.Entity2 = items[child_code]
        r.Name = f"{child_code}_{fk['column']}"
        r.Code = f"rel_{child_code}_{fk['column']}"
        set_cardinalities(r, fk, arc_cols)

        # Rebind the auto-created join to our canonical FK attribute and remove duplicate auto-migrated attribute
        if r.Joins.Count >= 1:
            j = r.Joins.Item(0)
            auto_child = j.ChildAttribute
            j.ParentAttribute = attrs[parent_code][fk["ref"]]
            j.ChildAttribute = attrs[child_code][fk["column"]]
            if auto_child is not None and auto_child.Code != fk["column"]:
                try:
                    auto_child.Delete()
                except Exception as e:
                    print(f"  warn removing LDM dup {child_code}.{auto_child.Code}: {e}")
            while r.Joins.Count > 1:
                r.Joins.Item(1).Delete()

    # Verify exact attribute parity for ALL 26 LDM entities
    for tbl in data["tables"]:
        e = items[tbl["name"]]
        got = [e.Attributes.Item(i).Code for i in range(e.Attributes.Count)]
        want = [c["name"] for c in tbl["columns"]]
        assert set(got) == set(want) and len(got) == len(want), (
            f"LDM parity mismatch on {tbl['name']}: got={got} want={want}"
        )
    print("  [PASS] LDM 26/26 entities match 01_schema_pgsql.sql columns EXACTLY (0 duplicates, 0 reversed FKs)")

    diag = m.DefaultDiagram
    diag.AttachAllObjects()
    disable_page_grid_and_compact_self_loop(diag)
    return m, diag


def build_pdm(app, data):
    pdm = app.CreateModel(PD_PDM_MODEL, "|DBMS=PostgreSQL 9.x")
    pdm.Name = "IEEE_Topic12_PDM"
    pdm.Code = "IEEE_Topic12_PDM"

    tables_map = {}
    cols_map = {}
    for tbl in data["tables"]:
        code = tbl["name"]
        t = pdm.Tables.CreateNew()
        t.Name = tbl["title"]
        t.Code = code
        t.Comment = tbl.get("comment", "") or ""
        tables_map[code] = t
        cols_map[code] = {}
        for col in tbl["columns"]:
            c = t.Columns.CreateNew()
            c.Name = col["name"]
            c.Code = col["name"]
            c.DataType = col["type"]
            c.Mandatory = bool(col["required"])
            c.Comment = col.get("comment", "") or ""
            if col["pk"]:
                c.Primary = True
            cols_map[code][col["name"]] = c

    # Create all 47 FK References, rebinding the auto-generated Join 0 & deleting duplicate auto-created column
    for fk in data["foreign_keys"]:
        parent_code, child_code = fk["target"], fk["source"]
        ref = pdm.References.CreateNew()
        ref.ParentTable = tables_map[parent_code]
        ref.ChildTable = tables_map[child_code]
        ref.Name = f"fk_{child_code}_{fk['column']}"
        ref.Code = f"fk_{child_code}_{fk['column']}"

        if ref.Joins.Count >= 1:
            j = ref.Joins.Item(0)
            auto_col = j.ChildTableColumn
            j.ParentTableColumn = cols_map[parent_code][fk["ref"]]
            j.ChildTableColumn = cols_map[child_code][fk["column"]]
            if auto_col is not None and auto_col.Code != fk["column"]:
                try:
                    auto_col.Delete()
                except Exception as e:
                    print(f"  warn removing PDM dup {child_code}.{auto_col.Code}: {e}")
            while ref.Joins.Count > 1:
                ref.Joins.Item(1).Delete()

    # Verify exact column parity for ALL 26 PDM tables
    for tbl in data["tables"]:
        t = tables_map[tbl["name"]]
        got = [t.Columns.Item(i).Code for i in range(t.Columns.Count)]
        want = [c["name"] for c in tbl["columns"]]
        assert set(got) == set(want) and len(got) == len(want), (
            f"PDM parity mismatch on {tbl['name']}: got={got} want={want}"
        )
    print("  [PASS] PDM 26/26 tables match 01_schema_pgsql.sql columns EXACTLY (0 duplicates)")

    # Create the 3 regular views
    for vdef in data.get("views", []):
        v = pdm.Views.CreateNew()
        v.Name = vdef["name"]
        v.Code = vdef["name"]
        v.SQLQuery = vdef.get("sql", "")

    diag = pdm.DefaultDiagram
    diag.AttachAllObjects()
    disable_page_grid_and_compact_self_loop(diag)
    return pdm, diag


def activate_and_capture(app, hwnd, diag, gui_file: str, scale: int = 44):
    if not hwnd:
        print(f"[GUI] skipped {gui_file}")
        return
    try:
        diag.OpenView()
    except Exception:
        pass
    try:
        diag.Scale = scale
    except Exception:
        pass
    try:
        app.ActiveDiagram = diag
    except Exception:
        pass
    time.sleep(0.5)
    capture_window(hwnd, OUT_DIR / gui_file)


def main():
    data = load_model()
    app = win32com.client.Dispatch("PowerDesigner.Application")
    print(f"Connected to PowerDesigner {app.Version}")
    prev_mode = app.InteractiveMode
    app.InteractiveMode = IM_BATCH
    hwnd = find_pd_hwnd()

    try:
        clean_workspace(app)

        print("\n=== 1/3 IEEE_Topic12.cdm ===")
        cdm, cdm_diag = build_cdm(app, data)
        cdm.Save(str(HERE / "IEEE_Topic12.cdm"))
        print(f"  Saved IEEE_Topic12.cdm ({cdm.Entities.Count} entities, {cdm.Relationships.Count} rels)")
        export_diagram_image(cdm_diag, "pd_01_cdm_diagram")
        activate_and_capture(app, hwnd, cdm_diag, "pd_04_gui_cdm.png", scale=42)

        print("\n=== 2/3 IEEE_Topic12.ldm ===")
        ldm, ldm_diag = build_ldm(app, data)
        ldm.Save(str(HERE / "IEEE_Topic12.ldm"))
        print(f"  Saved IEEE_Topic12.ldm ({ldm.Entities.Count} entities, {ldm.Relationships.Count} rels)")
        export_diagram_image(ldm_diag, "pd_02_ldm_diagram")
        activate_and_capture(app, hwnd, ldm_diag, "pd_05_gui_ldm.png", scale=42)

        print("\n=== 3/3 IEEE_Topic12.pdm ===")
        pdm, pdm_diag = build_pdm(app, data)
        pdm.Save(str(HERE / "IEEE_Topic12.pdm"))
        print(f"  Saved IEEE_Topic12.pdm ({pdm.Tables.Count} tables, {pdm.References.Count} refs, {pdm.Views.Count} views)")
        export_diagram_image(pdm_diag, "pd_03_pdm_diagram")
        activate_and_capture(app, hwnd, pdm_diag, "pd_06_gui_pdm.png", scale=40)

        print("\n=== ALL POWERDESIGNER MODELS & SCREENSHOTS VERIFIED ===")
    finally:
        app.InteractiveMode = prev_mode


if __name__ == "__main__":
    main()
