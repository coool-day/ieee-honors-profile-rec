Option Explicit
Dim fso, folder, model
Set fso = CreateObject("Scripting.FileSystemObject")
folder = ScriptDirectory("reverse_sql_to_pdm.vbs")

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
' Verify 19 CDM entities
For Each expected In Split("sys_user academic_term academic_admin student mentor course competition research_project student_research_output tag_category tag_definition tag_audit_request profile_snapshot rec_weight_config rec_result rec_feedback_log privacy_scope student_privacy_grant profile_access_log", " ")
    If Not seen.Exists(expected) Then
        Err.Raise 5, "Topic12", "Missing table " & expected
    End If
Next
' Verify 7 CDM associations
For Each expected In Split("student_course_record student_competition_award student_tag mentor_tag project_tag competition_tag profile_snapshot_dim", " ")
    If Not seen.Exists(expected) Then
        Err.Raise 5, "Topic12", "Missing table " & expected
    End If
Next

ActiveDiagram.AttachAllObjects
ActiveDiagram.AutoLayout
model.Save fso.BuildPath(folder, "IEEE_Topic12.pdm")
Output "Saved IEEE_Topic12.pdm in " & folder
