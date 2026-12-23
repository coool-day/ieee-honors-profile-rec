"""Generate both ASCII scripts from the same dictionary used by the workbench."""

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from model import model


def u(value):
    return 'U("' + " ".join(f"{ord(c):04X}" for c in value) + '")'


def header(filename):
    return f'''Option Explicit
Dim fso, folder, model
Set fso = CreateObject("Scripting.FileSystemObject")
folder = ScriptDirectory("{filename}")

Function U(hexStr)
    Dim token, result
    result = ""
    For Each token In Split(hexStr, " ")
        result = result & ChrW(CLng("&H" & token))
    Next
    U = result
End Function

Function ScriptDirectory(fileName)
    Dim base, picker
    ' The embedded PD editor may not expose the Windows Script Host.
    On Error Resume Next
    base = fso.GetParentFolderName(Eval("WScript.ScriptFullName"))
    On Error GoTo 0
    If Len(base) = 0 Then
        base = fso.GetAbsolutePathName(".")
    End If
    If Not fso.FileExists(fso.BuildPath(base, fileName)) Then
        Set picker = CreateObject("Shell.Application").BrowseForFolder(0, "Select the powerdesigner script directory", 0)
        If picker Is Nothing Then
            Err.Raise 5, "Topic12", "No directory selected"
        End If
        base = picker.Self.Path
    End If
    If Not fso.FileExists(fso.BuildPath(base, fileName)) Then
        Err.Raise 53, "Topic12", fileName
    End If
    ScriptDirectory = base
End Function
'''


def datatype(t):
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


def create():
    data = model()
    cdm = "build_ieee_topic12_cdm.vbs"
    pdm = "reverse_sql_to_pdm.vbs"
    block = (
        header(cdm)
        + """
Dim opts, items, arc
Set model = CreateModel(PDCdm.cls_Model)
model.Name = "IEEE_Topic12_CDM"
model.Code = "IEEE_Topic12_CDM"
Set opts = model.GetModelOptions()
opts.Notation = 2  ' E/R+Merise
opts.CardinalityNotation = 2
opts.DataItemUniqueCode = False
Set items = CreateObject("Scripting.Dictionary")

Sub AddEntity(code, title, associative)
    Dim e
    Set e = model.Entities.CreateNew
    e.Name = title
    e.Code = code
    If associative Then
        e.Stereotype = "AssociativeEntity"
    End If
    items.Add code, e
End Sub

Sub AddField(owner, code, dtype, required, pk)
    Dim a
    Set a = items.Item(owner).Attributes.CreateNew
    a.Name = code
    a.Code = code
    a.DataType = dtype
    a.Mandatory = required
    If pk Then
        a.PrimaryIdentifier = True
    End If
End Sub

Sub Rel(parentCode, childCode, fk, forward, backward, exclusive)
    Dim r
    Set r = model.Relationships.CreateNew
    r.Entity1 = items.Item(parentCode)
    r.Entity2 = items.Item(childCode)
    r.Name = childCode & "_" & fk
    r.Code = "fk_" & childCode & "_" & fk
    r.Entity1ToEntity2RoleMinimumCardinality = Left(forward, 1)
    r.Entity1ToEntity2RoleMaximumCardinality = Right(forward, 1)
    r.Entity2ToEntity1RoleMinimumCardinality = Left(backward, 1)
    r.Entity2ToEntity1RoleMaximumCardinality = Right(backward, 1)
    If forward = "0,1" Then
        r.DominantRole = "A"
    End If
    If exclusive Then
        r.AttachedRules.Add arc
    End If
End Sub

"""
    )
    for t in data["tables"]:
        name = t["name"]
        block += f'AddEntity "{name}", {u(t["title"])}, {t["association"]}\n'
        for c in t["columns"]:
            # Non-identifying references migrate via the relationship.
            if c["fk"] and not c["pk"]:
                continue
            block += f'AddField "{name}", "{c["name"]}", "{datatype(c["type"])}", {c["required"]}, {c["pk"]}\n'
        block += "\n"
    rule = data["exclusive_arcs"][0]
    block += (
        '''Set arc = model.BusinessRules.CreateNew
arc.Name = "Exactly one recommendation target"
arc.Code = "chk_rec_result_exclusive_arc"
arc.Comment = "'''
        + " ".join(rule["sql"].split())
        + """"
items.Item("rec_result").AttachedRules.Add arc
"""
    )
    for e in data["foreign_keys"]:
        block += f'Rel "{e["target"]}", "{e["source"]}", "{e["column"]}", "{e["many"]}", "{e["one"]}", {e["column"] in rule["columns"]}\n'
    end = """
ActiveDiagram.AttachAllObjects
ActiveDiagram.AutoLayout
model.Save fso.BuildPath(folder, "IEEE_Topic12.EXT")
Output "Saved IEEE_Topic12.EXT in " & folder
"""
    reverse = (
        header(pdm)
        + r"""
Dim opt, source, dbms, previousMode, failure
source = fso.BuildPath(fso.GetParentFolderName(folder), "01_schema_pgsql.sql")
dbms = "D:\SAP\Resource Files\DBMS\pgsql9.xdb"
If Not fso.FileExists(source) Or Not fso.FileExists(dbms) Then
    Err.Raise 53, "Topic12", "Check SQL file and PostgreSQL 9.x definition"
End If
Set model = CreateModel(PdPDM.cls_Model, "|DBMS=PostgreSQL 9.x")
model.Name = "IEEE_Topic12_PDM"
model.Code = "IEEE_Topic12_PDM"
Set opt = model.GetPackageOptions()
opt.ReversedScript = True
opt.ReversedFile = source
previousMode = InteractiveMode
InteractiveMode = im_Batch
On Error Resume Next
model.ReverseDatabase
failure = Err.Description
On Error GoTo 0
InteractiveMode = previousMode
If Len(failure) > 0 Then
    Err.Raise 5, "ReverseDatabase", failure
End If
If model.Tables.Count <> 26 Then
    Err.Raise 5, "Topic12", "Expected 26 tables, got " & model.Tables.Count
End If
Dim tbl, seen, expected
Set seen = CreateObject("Scripting.Dictionary")
For Each tbl In model.Tables
    seen(LCase(tbl.Code)) = True
Next
"""
    )
    for kind, names in data["cdm"].items():
        reverse += f"' Verify {len(names)} CDM {kind}\n"
        reverse += 'For Each expected In Split("' + " ".join(names) + '", " ")\n'
        reverse += """    If Not seen.Exists(expected) Then
        Err.Raise 5, "Topic12", "Missing table " & expected
    End If
Next
"""
    for filename, script in [
        (cdm, block + end.replace("EXT", "cdm")),
        (pdm, reverse + end.replace("EXT", "pdm")),
    ]:
        (HERE / filename).write_text(script, encoding="ascii", newline="\r\n")


def verify():
    data = model()
    for file in sorted(HERE.glob("*.vbs")):
        s = file.read_text(encoding="ascii")
        stack = []
        counts = {"Sub": 0, "Function": 0, "If": 0}
        for line in s.splitlines():
            m = re.match(r"^\s*(End )?(Sub|Function|If)\b", line)
            if m:
                if m[1]:
                    assert stack.pop() == m[2]
                else:
                    stack.append(m[2])
                    counts[m[2]] += 1
        assert not stack and all(ord(c) < 128 for c in s)
        print(file.name, "ASCII PASS", counts)
        assert all(name in s for name in data["pdm"])
        if file.name.startswith("build"):
            for key, flag in [("entities", "False"), ("associations", "True")]:
                assert set(
                    re.findall(r'^AddEntity "(\w+)".*' + flag + "$", s, re.MULTILINE)
                ) == set(data["cdm"][key])
            assert len(re.findall("^Rel ", s, re.MULTILINE)) == len(
                data["foreign_keys"]
            )
            print("19 entities + 7 associations, 47 relationships PASS")


if __name__ == "__main__":
    if "--check" not in sys.argv:
        create()
    verify()
