Option Explicit
Dim fso, folder, model
Set fso = CreateObject("Scripting.FileSystemObject")
folder = ScriptDirectory("build_ieee_topic12_cdm.vbs")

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

AddEntity "sys_user", U("7CFB 7EDF 7528 6237"), False
AddField "sys_user", "user_id", "LI", True, True
AddField "sys_user", "username", "VA50", True, False
AddField "sys_user", "password_hash", "VA255", True, False
AddField "sys_user", "user_role", "VA20", True, False
AddField "sys_user", "email", "VA120", True, False
AddField "sys_user", "phone", "VA30", False, False
AddField "sys_user", "account_status", "VA20", True, False
AddField "sys_user", "created_at", "DT", True, False
AddField "sys_user", "updated_at", "DT", True, False

AddEntity "academic_term", U("5B66 671F"), False
AddField "academic_term", "term_id", "I", True, True
AddField "academic_term", "term_code", "VA20", True, False
AddField "academic_term", "term_name", "VA60", True, False
AddField "academic_term", "start_date", "D", True, False
AddField "academic_term", "end_date", "D", True, False
AddField "academic_term", "is_current", "BL", True, False

AddEntity "academic_admin", U("5B66 4E1A 7BA1 7406 5458"), False
AddField "academic_admin", "admin_id", "LI", True, True
AddField "academic_admin", "staff_no", "VA30", True, False
AddField "academic_admin", "full_name", "VA60", True, False
AddField "academic_admin", "office_name", "VA80", True, False
AddField "academic_admin", "responsibility", "VA120", False, False

AddEntity "student", U("8363 8A89 73ED 5B66 751F"), False
AddField "student", "student_id", "LI", True, True
AddField "student", "student_no", "VA30", True, False
AddField "student", "full_name", "VA60", True, False
AddField "student", "grade_year", "SI", True, False
AddField "student", "major_track", "VA60", True, False
AddField "student", "class_name", "VA60", True, False
AddField "student", "cumulative_gpa", "N4,2", True, False
AddField "student", "total_credits", "N5,1", True, False
AddField "student", "bio", "TXT", False, False
AddField "student", "created_at", "DT", True, False

AddEntity "mentor", U("6559 5E08 5BFC 5E08"), False
AddField "mentor", "mentor_id", "LI", True, True
AddField "mentor", "staff_no", "VA30", True, False
AddField "mentor", "full_name", "VA60", True, False
AddField "mentor", "title", "VA40", True, False
AddField "mentor", "department", "VA80", True, False
AddField "mentor", "lab_name", "VA100", False, False
AddField "mentor", "research_summary", "TXT", False, False
AddField "mentor", "max_mentee_quota", "SI", True, False
AddField "mentor", "current_mentee_count", "SI", True, False
AddField "mentor", "is_accepting", "BL", True, False
AddField "mentor", "created_at", "DT", True, False

AddEntity "course", U("8BFE 7A0B"), False
AddField "course", "course_id", "LI", True, True
AddField "course", "course_code", "VA30", True, False
AddField "course", "course_name", "VA100", True, False
AddField "course", "course_category", "VA20", True, False
AddField "course", "credits", "N3,1", True, False
AddField "course", "department", "VA80", True, False

AddEntity "student_course_record", U("9009 8BFE 6210 7EE9 8BB0 5F55"), True
AddField "student_course_record", "record_id", "LI", True, True
AddField "student_course_record", "numeric_score", "N5,2", True, False
AddField "student_course_record", "grade_point", "N3,2", True, False
AddField "student_course_record", "is_passed", "BL", True, False

AddEntity "competition", U("5B66 79D1 7ADE 8D5B"), False
AddField "competition", "competition_id", "LI", True, True
AddField "competition", "comp_code", "VA40", True, False
AddField "competition", "comp_name", "VA120", True, False
AddField "competition", "comp_tier", "VA20", True, False
AddField "competition", "organizer", "VA100", True, False
AddField "competition", "min_grade_year", "SI", False, False
AddField "competition", "reg_deadline", "D", False, False
AddField "competition", "comp_status", "VA20", True, False
AddField "competition", "description", "TXT", False, False

AddEntity "student_competition_award", U("7ADE 8D5B 83B7 5956 8BB0 5F55"), True
AddField "student_competition_award", "award_id", "LI", True, True
AddField "student_competition_award", "award_tier", "VA20", True, False
AddField "student_competition_award", "team_role", "VA20", True, False
AddField "student_competition_award", "award_score", "N5,2", True, False
AddField "student_competition_award", "award_date", "D", True, False
AddField "student_competition_award", "cert_url", "VA255", False, False

AddEntity "research_project", U("79D1 7814 8BFE 9898"), False
AddField "research_project", "project_id", "LI", True, True
AddField "research_project", "project_code", "VA40", True, False
AddField "research_project", "project_title", "VA150", True, False
AddField "research_project", "project_level", "VA20", True, False
AddField "research_project", "required_gpa", "N4,2", True, False
AddField "research_project", "recruit_quota", "SI", True, False
AddField "research_project", "project_status", "VA20", True, False
AddField "research_project", "start_date", "D", False, False
AddField "research_project", "end_date", "D", False, False
AddField "research_project", "summary", "TXT", False, False

AddEntity "student_research_output", U("5B66 751F 79D1 7814 6210 679C"), False
AddField "student_research_output", "output_id", "LI", True, True
AddField "student_research_output", "output_type", "VA30", True, False
AddField "student_research_output", "output_title", "VA180", True, False
AddField "student_research_output", "venue_or_pub", "VA120", False, False
AddField "student_research_output", "author_order", "SI", True, False
AddField "student_research_output", "quality_score", "N5,2", True, False
AddField "student_research_output", "evidence_url", "VA255", False, False

AddEntity "tag_category", U("6807 7B7E 7EF4 5EA6 5206 7C7B"), False
AddField "tag_category", "category_id", "I", True, True
AddField "tag_category", "category_code", "VA20", True, False
AddField "tag_category", "category_name", "VA40", True, False
AddField "tag_category", "base_weight", "N4,2", True, False
AddField "tag_category", "description", "VA200", False, False

AddEntity "tag_definition", U("6807 7B7E 5B9A 4E49"), False
AddField "tag_definition", "tag_id", "LI", True, True
AddField "tag_definition", "tag_code", "VA50", True, False
AddField "tag_definition", "tag_name", "VA80", True, False
AddField "tag_definition", "tag_level", "SI", True, False
AddField "tag_definition", "is_active", "BL", True, False

AddEntity "student_tag", U("5B66 751F 6301 6709 6807 7B7E"), True
AddField "student_tag", "student_tag_id", "LI", True, True
AddField "student_tag", "source_type", "VA25", True, False
AddField "student_tag", "proficiency_score", "N5,2", True, False
AddField "student_tag", "is_verified", "BL", True, False
AddField "student_tag", "verified_at", "DT", False, False
AddField "student_tag", "updated_at", "DT", True, False

AddEntity "tag_audit_request", U("6807 7B7E 7533 62A5 5BA1 6838 5355"), False
AddField "tag_audit_request", "audit_id", "LI", True, True
AddField "tag_audit_request", "claimed_score", "N5,2", True, False
AddField "tag_audit_request", "evidence_desc", "TXT", True, False
AddField "tag_audit_request", "evidence_url", "VA255", False, False
AddField "tag_audit_request", "audit_status", "VA20", True, False
AddField "tag_audit_request", "approved_score", "N5,2", False, False
AddField "tag_audit_request", "review_comment", "TXT", False, False
AddField "tag_audit_request", "submitted_at", "DT", True, False
AddField "tag_audit_request", "reviewed_at", "DT", False, False

AddEntity "mentor_tag", U("5BFC 5E08 7814 7A76 6807 7B7E"), True
AddField "mentor_tag", "mentor_id", "LI", True, True
AddField "mentor_tag", "tag_id", "LI", True, True
AddField "mentor_tag", "tag_weight", "N4,2", True, False

AddEntity "project_tag", U("8BFE 9898 6280 80FD 6807 7B7E"), True
AddField "project_tag", "project_id", "LI", True, True
AddField "project_tag", "tag_id", "LI", True, True
AddField "project_tag", "tag_weight", "N4,2", True, False
AddField "project_tag", "is_mandatory", "BL", True, False

AddEntity "competition_tag", U("7ADE 8D5B 80FD 529B 6807 7B7E"), True
AddField "competition_tag", "competition_id", "LI", True, True
AddField "competition_tag", "tag_id", "LI", True, True
AddField "competition_tag", "tag_weight", "N4,2", True, False

AddEntity "profile_snapshot", U("753B 50CF 5B66 671F 5FEB 7167"), False
AddField "profile_snapshot", "snapshot_id", "LI", True, True
AddField "profile_snapshot", "gpa_at_snapshot", "N4,2", True, False
AddField "profile_snapshot", "total_credits_at_snapshot", "N5,1", True, False
AddField "profile_snapshot", "composite_score", "N5,2", True, False
AddField "profile_snapshot", "top_tags_json", "TXT", True, False
AddField "profile_snapshot", "created_at", "DT", True, False

AddEntity "profile_snapshot_dim", U("5FEB 7167 7EF4 5EA6 660E 7EC6"), True
AddField "profile_snapshot_dim", "snapshot_dim_id", "LI", True, True
AddField "profile_snapshot_dim", "dim_score", "N5,2", True, False
AddField "profile_snapshot_dim", "grade_rank", "I", True, False

AddEntity "rec_weight_config", U("63A8 8350 6743 91CD 914D 7F6E"), False
AddField "rec_weight_config", "config_id", "I", True, True
AddField "rec_weight_config", "config_name", "VA80", True, False
AddField "rec_weight_config", "target_type", "VA20", True, False
AddField "rec_weight_config", "w_tag_match", "N4,2", True, False
AddField "rec_weight_config", "w_academic_gpa", "N4,2", True, False
AddField "rec_weight_config", "w_competition", "N4,2", True, False
AddField "rec_weight_config", "w_research", "N4,2", True, False
AddField "rec_weight_config", "w_feedback_adj", "N4,2", True, False
AddField "rec_weight_config", "is_active", "BL", True, False
AddField "rec_weight_config", "updated_at", "DT", True, False

AddEntity "rec_result", U("63A8 8350 7ED3 679C"), False
AddField "rec_result", "rec_id", "LI", True, True
AddField "rec_result", "target_type", "VA20", True, False
AddField "rec_result", "total_score", "N5,2", True, False
AddField "rec_result", "rec_rank", "SI", True, False
AddField "rec_result", "score_breakdown", "TXT", True, False
AddField "rec_result", "explain_reason", "TXT", True, False
AddField "rec_result", "generated_at", "DT", True, False

AddEntity "rec_feedback_log", U("63A8 8350 53CD 9988 65E5 5FD7"), False
AddField "rec_feedback_log", "feedback_id", "LI", True, True
AddField "rec_feedback_log", "action_type", "VA20", True, False
AddField "rec_feedback_log", "dwell_seconds", "I", False, False
AddField "rec_feedback_log", "feedback_note", "VA200", False, False
AddField "rec_feedback_log", "created_at", "DT", True, False

AddEntity "privacy_scope", U("9690 79C1 6743 9650 57DF"), False
AddField "privacy_scope", "scope_id", "I", True, True
AddField "privacy_scope", "scope_code", "VA30", True, False
AddField "privacy_scope", "scope_name", "VA60", True, False
AddField "privacy_scope", "default_level", "VA20", True, False
AddField "privacy_scope", "description", "VA200", False, False

AddEntity "student_privacy_grant", U("5B66 751F 9690 79C1 6388 6743"), False
AddField "student_privacy_grant", "grant_id", "LI", True, True
AddField "student_privacy_grant", "grantee_type", "VA20", True, False
AddField "student_privacy_grant", "visibility_level", "VA20", True, False
AddField "student_privacy_grant", "expires_at", "DT", False, False
AddField "student_privacy_grant", "is_active", "BL", True, False
AddField "student_privacy_grant", "updated_at", "DT", True, False

AddEntity "profile_access_log", U("753B 50CF 8BBF 95EE 65E5 5FD7"), False
AddField "profile_access_log", "access_log_id", "LI", True, True
AddField "profile_access_log", "accessed_scopes", "VA255", True, False
AddField "profile_access_log", "effective_visibility", "VA100", True, False
AddField "profile_access_log", "access_purpose", "VA120", False, False
AddField "profile_access_log", "accessed_at", "DT", True, False

Set arc = model.BusinessRules.CreateNew
arc.Name = "Exactly one recommendation target"
arc.Code = "chk_rec_result_exclusive_arc"
arc.Comment = "CONSTRAINT chk_rec_result_exclusive_arc CHECK ( (target_type = 'MENTOR' AND target_mentor_id IS NOT NULL AND target_project_id IS NULL AND target_competition_id IS NULL) OR (target_type = 'PROJECT' AND target_mentor_id IS NULL AND target_project_id IS NOT NULL AND target_competition_id IS NULL) OR (target_type = 'COMPETITION' AND target_mentor_id IS NULL AND target_project_id IS NULL AND target_competition_id IS NOT NULL) )"
items.Item("rec_result").AttachedRules.Add arc
Rel "sys_user", "academic_admin", "user_id", "0,1", "1,1", False
Rel "sys_user", "student", "user_id", "0,1", "1,1", False
Rel "sys_user", "mentor", "user_id", "0,1", "1,1", False
Rel "student", "student_course_record", "student_id", "0,n", "1,1", False
Rel "course", "student_course_record", "course_id", "0,n", "1,1", False
Rel "academic_term", "student_course_record", "term_id", "0,n", "1,1", False
Rel "student", "student_competition_award", "student_id", "0,n", "1,1", False
Rel "competition", "student_competition_award", "competition_id", "0,n", "1,1", False
Rel "academic_term", "student_competition_award", "term_id", "0,n", "1,1", False
Rel "academic_admin", "student_competition_award", "verified_by", "0,n", "0,1", False
Rel "mentor", "research_project", "mentor_id", "0,n", "1,1", False
Rel "student", "student_research_output", "student_id", "0,n", "1,1", False
Rel "research_project", "student_research_output", "project_id", "0,n", "0,1", False
Rel "academic_term", "student_research_output", "term_id", "0,n", "1,1", False
Rel "mentor", "student_research_output", "verified_by", "0,n", "0,1", False
Rel "tag_category", "tag_definition", "category_id", "0,n", "1,1", False
Rel "tag_definition", "tag_definition", "parent_tag_id", "0,n", "0,1", False
Rel "academic_admin", "tag_definition", "created_by", "0,n", "0,1", False
Rel "student", "student_tag", "student_id", "0,n", "1,1", False
Rel "tag_definition", "student_tag", "tag_id", "0,n", "1,1", False
Rel "student", "tag_audit_request", "student_id", "0,n", "1,1", False
Rel "tag_definition", "tag_audit_request", "tag_id", "0,n", "1,1", False
Rel "sys_user", "tag_audit_request", "reviewer_user_id", "0,n", "0,1", False
Rel "mentor", "mentor_tag", "mentor_id", "0,n", "1,1", False
Rel "tag_definition", "mentor_tag", "tag_id", "0,n", "1,1", False
Rel "research_project", "project_tag", "project_id", "0,n", "1,1", False
Rel "tag_definition", "project_tag", "tag_id", "0,n", "1,1", False
Rel "competition", "competition_tag", "competition_id", "0,n", "1,1", False
Rel "tag_definition", "competition_tag", "tag_id", "0,n", "1,1", False
Rel "student", "profile_snapshot", "student_id", "0,n", "1,1", False
Rel "academic_term", "profile_snapshot", "term_id", "0,n", "1,1", False
Rel "profile_snapshot", "profile_snapshot_dim", "snapshot_id", "1,n", "1,1", False
Rel "tag_category", "profile_snapshot_dim", "category_id", "0,n", "1,1", False
Rel "academic_admin", "rec_weight_config", "updated_by", "0,n", "0,1", False
Rel "student", "rec_result", "student_id", "0,n", "1,1", False
Rel "academic_term", "rec_result", "term_id", "0,n", "1,1", False
Rel "rec_weight_config", "rec_result", "config_id", "0,n", "1,1", False
Rel "mentor", "rec_result", "target_mentor_id", "0,n", "0,1", True
Rel "research_project", "rec_result", "target_project_id", "0,n", "0,1", True
Rel "competition", "rec_result", "target_competition_id", "0,n", "0,1", True
Rel "rec_result", "rec_feedback_log", "rec_id", "0,n", "1,1", False
Rel "student", "rec_feedback_log", "student_id", "0,n", "1,1", False
Rel "student", "student_privacy_grant", "student_id", "0,n", "1,1", False
Rel "privacy_scope", "student_privacy_grant", "scope_id", "0,n", "1,1", False
Rel "mentor", "student_privacy_grant", "grantee_mentor_id", "0,n", "0,1", False
Rel "sys_user", "profile_access_log", "viewer_user_id", "0,n", "1,1", False
Rel "student", "profile_access_log", "student_id", "0,n", "1,1", False

ActiveDiagram.AttachAllObjects
ActiveDiagram.AutoLayout
model.Save fso.BuildPath(folder, "IEEE_Topic12.cdm")
Output "Saved IEEE_Topic12.cdm in " & folder
