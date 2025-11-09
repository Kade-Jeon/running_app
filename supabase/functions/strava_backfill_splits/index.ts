import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

type Json = Record<string, unknown>;

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const STRAVA_CLIENT_ID = Deno.env.get("STRAVA_CLIENT_ID") ?? "";
const STRAVA_CLIENT_SECRET = Deno.env.get("STRAVA_CLIENT_SECRET") ?? "";

function nowEpoch() {
  return Math.floor(Date.now() / 1000);
}
function parseExpiresAt(s: string | null): number | null {
  if (!s) return null;
  const n = Number(s);
  if (!Number.isNaN(n) && `${n}` === s) return n;
  const d = new Date(s);
  return isNaN(d.getTime()) ? null : Math.floor(d.getTime() / 1000);
}

async function getUserIdFromJwt(req: Request): Promise<string | null> {
  const jwt = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, SERVICE_ROLE, {
    global: { headers: { Authorization: jwt } },
  });
  const { data, error } = await userClient.auth.getUser();
  if (error || !data?.user?.id) return null;
  return data.user.id;
}

async function getLink(admin: ReturnType<typeof createClient>, userId: string) {
  const { data } = await admin
    .from("provider_links")
    .select("access_token,refresh_token,expires_at")
    .eq("user_id", userId)
    .eq("provider", "strava")
    .maybeSingle();
  return (data ?? null) as {
    access_token: string | null;
    refresh_token: string | null;
    expires_at: string | null;
  } | null;
}

async function refreshIfNeeded(
  admin: ReturnType<typeof createClient>,
  link: {
    access_token: string | null;
    refresh_token: string | null;
    expires_at: string | null;
  }
) {
  const exp = parseExpiresAt(link.expires_at);
  const need = exp !== null && exp <= nowEpoch() + 30;
  if (!need) return link;
  if (!STRAVA_CLIENT_ID || !STRAVA_CLIENT_SECRET || !link.refresh_token)
    return link;
  const body = new URLSearchParams({
    client_id: STRAVA_CLIENT_ID,
    client_secret: STRAVA_CLIENT_SECRET,
    grant_type: "refresh_token",
    refresh_token: link.refresh_token,
  });
  const r = await fetch("https://www.strava.com/oauth/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body,
  });
  if (!r.ok) return link;
  const tok = (await r.json()) as Json;
  const newLink = {
    access_token:
      (tok["access_token"] as string | undefined) ?? link.access_token,
    refresh_token:
      (tok["refresh_token"] as string | undefined) ?? link.refresh_token,
    expires_at: tok["expires_at"] ? String(tok["expires_at"]) : link.expires_at,
  };
  // best-effort update
  await admin
    .from("provider_links")
    .update(newLink)
    .eq("provider", "strava")
    .eq("user_id", (await admin.auth.getUser()).data?.user?.id ?? "");
  return newLink;
}

function paceSecondsPerKm(distanceM?: number, movingS?: number): number | null {
  if (!distanceM || distanceM <= 0 || !movingS || movingS <= 0) return null;
  return Math.round(movingS / (distanceM / 1000.0));
}

function sleep(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
}

interface Body {
  mode?: "weeks" | "range" | "missing";
  weeks?: number;
  start?: string; // ISO
  end?: string; // ISO
  activity_ids?: number[];
}

Deno.serve(async (req: Request) => {
  try {
    const body = (await req.json().catch(() => ({}))) as Body;
    const userId = await getUserIdFromJwt(req);
    if (!userId)
      return new Response(JSON.stringify({ error: "unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);
    let link = await getLink(admin, userId);
    if (!link?.access_token)
      return new Response(JSON.stringify({ error: "strava not linked" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    link = await refreshIfNeeded(admin, link);

    // 1) 대상 activity id 수집
    let candidateIds: number[] = [];
    if (Array.isArray(body.activity_ids) && body.activity_ids.length > 0) {
      candidateIds = body.activity_ids;
    } else {
      const q = admin
        .from("activities")
        .select("id,start_at")
        .eq("user_id", userId)
        .eq("provider", "strava");
      if (body.mode === "weeks" && typeof body.weeks === "number") {
        const end = new Date();
        const start = new Date(
          end.getTime() -
            Math.max(1, Math.min(52, body.weeks)) * 7 * 24 * 3600 * 1000
        );
        await q
          .gte("start_at", start.toISOString())
          .lte("start_at", end.toISOString());
      } else if (body.mode === "range" && body.start && body.end) {
        await q.gte("start_at", body.start).lte("start_at", body.end);
      }
      const { data: acts } = await q.order("start_at", { ascending: false });
      const ids = (acts ?? []).map((a: any) => a.id as number);
      if (ids.length === 0)
        return new Response(JSON.stringify({ ok: true, backfilled: 0 }), {
          headers: { "Content-Type": "application/json" },
        });
      // 이미 스플릿 있는 활동 제외
      const { data: splits } = await admin
        .from("activity_splits")
        .select("activity_id")
        .in("activity_id", ids);
      const hasSet = new Set(
        (splits ?? []).map((s: any) => s.activity_id as number)
      );
      candidateIds = ids.filter((id: number) => !hasSet.has(id));
    }

    // 2) Strava 상세 → splits_metric 업서트
    let backfilled = 0;
    let backoff = 0;
    for (const id of candidateIds) {
      // 레이트 리밋 백오프
      if (backoff > 0) {
        await sleep(backoff);
        backoff = Math.min(backoff * 2, 4000);
      }
      const url = `https://www.strava.com/api/v3/activities/${id}?include_all_efforts=false`;
      let r = await fetch(url, {
        headers: { Authorization: `Bearer ${link.access_token}` },
      });
      if (r.status === 401) {
        link = await refreshIfNeeded(admin, link);
        r = await fetch(url, {
          headers: { Authorization: `Bearer ${link.access_token}` },
        });
      }
      if (r.status === 429) {
        backoff = backoff === 0 ? 500 : backoff;
        continue;
      }
      if (!r.ok) continue;
      const j = (await r.json()) as Json;
      const splits = Array.isArray(j["splits_metric"])
        ? (j["splits_metric"] as Array<Json>)
        : [];
      if (splits.length === 0) continue;
      const rows = splits.map((s, i) => {
        const distance =
          (s["distance"] as number | undefined) ??
          (s["distance_m"] as number | undefined) ??
          0;
        const moving =
          (s["moving_time"] as number | undefined) ??
          (s["elapsed_time"] as number | undefined) ??
          0;
        return {
          activity_id: id,
          split: (s["split"] as number | undefined) ?? i + 1,
          distance_m: distance,
          moving_time_s: s["moving_time"] ?? null,
          elapsed_time_s: s["elapsed_time"] ?? null,
          average_speed_mps: s["average_speed"] ?? null,
          pace_seconds_per_km: paceSecondsPerKm(distance, moving),
        };
      });
      const { error: upErr } = await admin
        .from("activity_splits")
        .upsert(rows, { onConflict: "activity_id,split" });
      if (!upErr) backfilled += rows.length;
    }

    return new Response(JSON.stringify({ ok: true, backfilled }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
