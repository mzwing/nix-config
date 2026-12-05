import postgres from "postgres";

export interface RoutineRow {
  id: string;
  companyId: string;
  title: string;
  status: string;
  assigneeAgentId: string | null;
}

export interface HeartbeatRunRecord {
  issueId: string | null;
  startedAt: Date | string | null;
  contextSnapshot: Record<string, unknown> | null;
  resultJson: Record<string, unknown> | null;
}

export type RoutineWritableStatus = "active" | "paused";

let sharedSql: postgres.Sql | null = null;

function getSql(): postgres.Sql {
  if (!sharedSql) {
    // Paperclip exposes routines and cross-company lookups only through core tables, not unobstructed plugin RPCs
    sharedSql = postgres({
      host: "/run/postgresql",
      database: "paperclip",
      max: 2,
      idle_timeout: 20,
    });
  }
  return sharedSql;
}

export async function listActiveCompanyIds(): Promise<string[]> {
  const sql = getSql();
  const rows = await sql<{ id: string }[]>`
    SELECT id
    FROM public.companies
    WHERE status <> 'archived'
    ORDER BY created_at ASC
  `;
  return rows.map((row) => row.id);
}

export async function getHeartbeatRun(runId: string): Promise<HeartbeatRunRecord | null> {
  const sql = getSql();
  const rows = await sql<HeartbeatRunRecord[]>`
    SELECT
      COALESCE(issue_id::text, native_issue_id::text) AS "issueId",
      started_at AS "startedAt",
      context_snapshot AS "contextSnapshot",
      result_json AS "resultJson"
    FROM public.heartbeat_runs
    WHERE id = ${runId}
    LIMIT 1
  `;
  return rows[0] ?? null;
}

export async function getHeartbeatRunSummary(runId: string): Promise<string> {
  const sql = getSql();
  const rows = await sql<{ summary: string | null }[]>`
    SELECT COALESCE(result_json->>'summary', result_json->>'result') AS summary
    FROM public.heartbeat_runs
    WHERE id = ${runId}
    LIMIT 1
  `;
  return rows[0]?.summary?.trim() ?? "";
}

export async function listRoutines(): Promise<RoutineRow[]> {
  const sql = getSql();
  return sql<RoutineRow[]>`
    SELECT id, company_id AS "companyId", title, status, assignee_agent_id AS "assigneeAgentId"
    FROM public.routines
    WHERE status <> 'archived'
    ORDER BY title ASC
  `;
}

export async function setAllRoutinesStatus(
  status: RoutineWritableStatus,
): Promise<number> {
  const sql = getSql();
  const rows = await sql<{ id: string }[]>`
    UPDATE public.routines
    SET status = ${status}, updated_at = now()
    WHERE status <> 'archived' AND status <> ${status}
    RETURNING id
  `;
  return rows.length;
}

export async function setAgentRoutinesStatus(
  agentId: string,
  status: RoutineWritableStatus,
): Promise<number> {
  const sql = getSql();
  const rows = await sql<{ id: string }[]>`
    UPDATE public.routines
    SET status = ${status}, updated_at = now()
    WHERE assignee_agent_id = ${agentId} AND status <> 'archived' AND status <> ${status}
    RETURNING id
  `;
  return rows.length;
}

export async function closeLocalPg(): Promise<void> {
  if (!sharedSql) return;
  const current = sharedSql;
  sharedSql = null;
  await current.end({ timeout: 2 });
}
