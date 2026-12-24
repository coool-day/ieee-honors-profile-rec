"""Replay the same requests against SQLite and the Pages TypeScript module."""

import json
import subprocess

from smoke import APP, call, check_history, server

NODE = """
import { transformWithEsbuild } from "vite";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
const file = "src/staticApi.ts";
const {code} = await transformWithEsbuild(readFileSync(file, "utf8"), file,
  {define: {"import.meta.env.BASE_URL": '"/"'}});
const moduleUrl = "data:text/javascript;base64," + Buffer.from(code).toString("base64");
const {staticApi: api, resetStaticState} = await import(moduleUrl);
let loads=0;
globalThis.fetch = async url => {
  assert.equal(url, "/static-seed.json");
  loads++;
  return new Response(readFileSync("public/static-seed.json"));
};
const initial=await api("system/status");
assert.equal(initial.mode, "static");
assert.equal(initial.table_count, 26);
const ref = await api("admin/profile-benchmark");
assert.equal(ref.mode, "static");
assert.equal(ref.is_reference, true);
assert.equal(ref.row_count, 6);
assert.match(ref.note, /静态演示参考数据/);
assert.equal(ref.speedup, Number((ref.source_ms / ref.wide_ms).toFixed(2)));
for (const key of ["source","wide"]) {
  assert.ok(ref["planning_"+key+"_ms"] > 0 && ref[key+"_ms"] > 0);
  assert.ok(ref[key+"_plan_text"].includes(ref[key+"_plan_node"]));
}
await assert.rejects(api("system/db-connect",{}), /PostgreSQL 18/);
const results=[];
for(const [path, body, method, expected] of JSON.parse(readFileSync(0,"utf8"))){
  const request=api(path,body,method);
  if(expected===200) results.push(await request);
  else {
    await assert.rejects(request, expected===409 ? /申请不存在或已处理/ : Error);
    results.push(null);
  }
}
const logs = await api("admin/access-logs");
const hidden = results.find(r => r?.effective_visibility?.BASIC_PROFILE === "HIDDEN");
assert.equal(hidden.major_track, "[已隐藏]");
const summary = results.flat().find(r => r?.target_type === "COMPETITION" && r.dismiss_cnt === 2);
const rows = JSON.parse(readFileSync("public/static-seed.json")).tables.rec_result
  .filter(r => r.target_type === "COMPETITION");
assert.equal(summary.total_recommendations, rows.length);
assert.equal(summary.avg_total_score,
  Math.round(rows.reduce((n,r) => n + Math.round(r.total_score * 100), 0) / rows.length) / 100);
assert.deepEqual([summary.impression_cnt, summary.click_cnt, summary.favorite_cnt,
  summary.apply_cnt, summary.dismiss_cnt, summary.ctr_pct, summary.apply_rate_pct],
  [1,1,1,1,2,100,4.17]);
assert.ok(logs[0].effective_visibility.startsWith("BASIC:MASKED|GRADES:MASKED|"));
assert.ok(logs[1].effective_visibility.startsWith("BASIC:HIDDEN|GRADES:HIDDEN|"));
await resetStaticState();
assert.deepEqual(await api("system/status"),initial);
assert.equal(loads,1);
const config = (await api("admin/weights"))[0];
await assert.rejects(api("admin/weights/1", {...config, w_tag_match:0, w_academic_gpa:0,
    w_research:0, w_competition:0}, "PUT"), /权重/);
assert.deepEqual((await api("admin/weights"))[0],config);
// Force a GPA penalty and an expired grant in a separate, in-memory fixture.
const fixture = JSON.parse(readFileSync("public/static-seed.json", "utf8"));
fixture.tables.research_project[0].required_gpa = 5;
fixture.tables.student_privacy_grant[0].expires_at = "2000-01-01 00:00:00";
globalThis.fetch = async () => new Response(JSON.stringify(fixture));
const {staticApi: probe} = await import(moduleUrl + "#fixture");
const recs = await probe("student/1/recommendations/generate",{});
const penalty = recs.find(r=>r.target_project_id===1).score_breakdown;
assert.equal(penalty.meets_gpa_req,false);
assert.equal(penalty.academic_score,70.61);
assert.equal((await probe("mentor/2/student/1/profile")).effective_visibility.CONTACT_INFO,"MASKED");
process.stdout.write(JSON.stringify(results));
"""


def cases():
    queries = []

    def add(path, body=None, method=None, expected=200):
        queries.append(
            (path, body, method or ("GET" if body is None else "POST"), expected)
        )

    for route in (
        "schema/model",
        "student/list",
        "mentor/list",
        "mentor/1/students",
        "admin/audits",
        "admin/overview",
        "admin/weights",
        "admin/rec-performance",
    ):
        add(route)
    for sid in range(1, 7):
        add(f"student/{sid}/profile")
        add(f"student/{sid}/recommendations/generate", {})
        add(f"student/{sid}/profile")
        add(f"mentor/1/student/{sid}/profile")

    base = "student/1/"
    claim = {"tag_id": 1, "claimed_score": "95", "evidence_desc": "课程实验"}
    add(base + "tag-audit", {**claim, "evidence_desc": " "}, expected=422)
    add(base + "tag-audit", claim)
    review = "admin/audits/5/review"
    add(review, {"audit_status": "APPROVED", "approved_score": "97"})
    add(review, {"audit_status": "REJECTED"}, expected=409)
    add("admin/audits/1/review", {"audit_status": "APPROVED"})
    add("admin/audits/2/review", {"audit_status": "REJECTED"})
    add("admin/audits")
    add("admin/profile-wide/refresh", {})
    add("admin/snapshots/create", {"term_id": 1})
    add("admin/snapshots/create", {"term_id": 1})
    for sid in range(1, 7):
        add(f"student/{sid}/profile")
    for rid, action in [
        (9, "DISMISS"),
        (10, "FAVORITE"),
        (9, "DISMISS"),
        (10, "APPLY"),
        (10, "CLICK"),
        (10, "IMPRESSION"),
    ]:
        add(f"recommendations/{rid}/feedback", {"action_type": action})
    add("admin/rec-performance")
    add(base + "recommendations/generate", {"term_id": 1})
    add(base + "recommendations?term_id=1")
    add(base + "recommendations/generate", {})
    w = {
        "w_tag_match": 0.1,
        "w_academic_gpa": 0.3,
        "w_competition": 0.2,
        "w_research": 0.15,
        "w_feedback_adj": 0.12,
        "recalculate": True,
    }
    add("admin/weights/1", {**w, "w_research": -1}, "PUT", 422)
    add("admin/weights/1", w, "PUT")
    for sid in range(1, 7):
        add(f"student/{sid}/recommendations")
    add("admin/rec-performance")

    for scope in (
        "BASIC_PROFILE",
        "COURSE_GRADES",
        "CONTACT_INFO",
        "COMPETITION_AWARDS",
        "RESEARCH_OUTPUTS",
        "TAG_DETAILS",
    ):
        grant = {
            "scope_code": scope,
            "grantee_type": "ALL_MENTORS",
            "visibility_level": "FULL",
        }
        add(base + "privacy", {**grant, "grantee_mentor_id": 1}, "PUT", 422)
        add(base + "privacy", grant, "PUT")
        add(base + "privacy", {**grant, "grantee_type": "ADMIN_ONLY"}, "PUT")
        add(
            base + "privacy",
            {
                **grant,
                "grantee_type": "SPECIFIC_MENTOR",
                "grantee_mentor_id": 2,
                "visibility_level": "MASKED",
            },
            "PUT",
        )
    add(base + "privacy")
    for mid in (1, 2):
        add(f"mentor/{mid}/students")
        add(f"mentor/{mid}/student/1/profile")
    add("admin/access-logs")
    add("admin/overview")
    return queries


def normalize(obj):
    if isinstance(obj, list):
        return [normalize(x) for x in obj]
    if isinstance(obj, dict):
        return {
            k: (
                "<time>"
                if v is not None and (k.endswith("_at") or k == "elapsed_ms")
                else normalize(v)
            )
            for k, v in obj.items()
        }
    return obj


if __name__ == "__main__":
    queries = cases()
    result = subprocess.run(
        ["node", "--input-type=module", "-e", NODE],
        cwd=APP / "frontend",
        input=json.dumps(queries).encode(),
        stdout=subprocess.PIPE,
        check=True,
    )
    actual = json.loads(result.stdout)
    initial = {}
    for (path, *_), response in zip(queries, actual, strict=True):
        initial.setdefault(path, response)
    check_history(
        [initial[f"student/{sid}/profile"] for sid in range(1, 7)],
        initial["admin/overview"],
    )
    with server() as url:
        for query, got in zip(queries, actual, strict=True):
            expected = call(url, *query)
            assert normalize(got) == normalize(expected), query[0]
    print(
        f"Static vs SQLite {len(queries)}/{len(queries)} requests | 72/72 scores, "
        "ranks, breakdowns and reasons | one fetch + reset PASS"
    )
