import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

// Verify JWT: ON

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const STRAVA_CLIENT_ID = Deno.env.get("STRAVA_CLIENT_ID") ?? "";
const STRAVA_CLIENT_SECRET = Deno.env.get("STRAVA_CLIENT_SECRET") ?? "";

type Json = Record<string, unknown>;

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

async function getUserId(req: Request) {
  const jwt = req.headers.get("Authorization") ?? "";
  const sb = createClient(SUPABASE_URL, SERVICE_ROLE, {
    global: { headers: { Authorization: jwt } },
  });
  const { data, error } = await sb.auth.getUser();
  if (error || !data?.user?.id) return null;
  return data.user.id;
}

Deno.serve(async (req: Request) => {
  try {
    const { activity_id } = await req.json().catch(() => ({}));
    const activityId = Number(activity_id);
    if (!activityId || Number.isNaN(activityId))
      return new Response(JSON.stringify({ error: "activity_id required" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });

    const userId = await getUserId(req);
    if (!userId)
      return new Response(JSON.stringify({ error: "unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);
    const { data: link } = await admin
      .from("provider_links")
      .select("access_token, refresh_token, expires_at")
      .eq("user_id", userId)
      .eq("provider", "strava")
      .maybeSingle();
    if (!link?.access_token)
      return new Response(JSON.stringify({ error: "strava not linked" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });

    // 토큰 만료시 갱신(선택)
    const exp = parseExpiresAt(link.expires_at as string | null);
    let accessToken: string = link.access_token as string;
    if (
      exp &&
      exp <= nowEpoch() + 30 &&
      STRAVA_CLIENT_ID &&
      STRAVA_CLIENT_SECRET &&
      link.refresh_token
    ) {
      const body = new URLSearchParams({
        client_id: STRAVA_CLIENT_ID,
        client_secret: STRAVA_CLIENT_SECRET,
        grant_type: "refresh_token",
        refresh_token: link.refresh_token as string,
      });
      const rr = await fetch("https://www.strava.com/oauth/token", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body,
      });
      if (rr.ok) {
        const tk = (await rr.json()) as Json;
        accessToken = (tk["access_token"] as string | undefined) ?? accessToken;
      }
    }

    const url = `https://www.strava.com/api/v3/activities/${activityId}?include_all_efforts=false`;
    const r = await fetch(url, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });
    if (!r.ok) {
      const msg = await r.text();
      return new Response(
        JSON.stringify({
          error: "strava fetch failed",
          status: r.status,
          detail: msg,
        }),
        { status: 502, headers: { "Content-Type": "application/json" } }
      );
    }
    const json = (await r.json()) as Json;
    const splits = Array.isArray(json["splits_metric"])
      ? (json["splits_metric"] as Array<Json>)
      : [];
    if (splits.length === 0)
      return new Response(JSON.stringify({ ok: true, imported: 0 }), {
        headers: { "Content-Type": "application/json" },
      });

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
        activity_id: activityId,
        split: (s["split"] as number | undefined) ?? i + 1,
        distance_m: distance,
        moving_time_s: s["moving_time"] ?? null,
        elapsed_time_s: s["elapsed_time"] ?? null,
        average_speed_mps: s["average_speed"] ?? null,
        pace_seconds_per_km:
          moving && distance ? Math.round(moving / (distance / 1000.0)) : null,
      };
    });

    const { error: upErr } = await admin
      .from("activity_splits")
      .upsert(rows, { onConflict: "activity_id,split" });
    if (upErr)
      return new Response(
        JSON.stringify({ error: "db upsert failed", detail: upErr }),
        { status: 500, headers: { "Content-Type": "application/json" } }
      );

    return new Response(JSON.stringify({ ok: true, imported: rows.length }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
