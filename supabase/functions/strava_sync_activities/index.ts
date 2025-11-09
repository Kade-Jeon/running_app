import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, SupabaseClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const STRAVA_CLIENT_ID = Deno.env.get("STRAVA_CLIENT_ID") ?? "";
const STRAVA_CLIENT_SECRET = Deno.env.get("STRAVA_CLIENT_SECRET") ?? "";

type Body = {
  mode: "weeks" | "range";
  weeks?: number;
  start?: string;
  end?: string;
};

// --- Helper Functions Start ---

function toEpochSeconds(d: Date) {
  return Math.floor(d.getTime() / 1000);
}

function sleep(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
}

function nowEpoch() {
  return Math.floor(Date.now() / 1000);
}

function parseExpiresAt(s: string | null): number | null {
  if (!s) return null;
  const n = Number(s);
  if (!Number.isNaN(n) && `${n}` === s) return n; // epoch seconds as string
  const d = new Date(s); // ISO string
  return isNaN(d.getTime()) ? null : Math.floor(d.getTime() / 1000);
}

async function refreshStravaToken(
  admin: SupabaseClient,
  userId: string,
  link: { refresh_token: string | null }
): Promise<string | null> {
  if (!link.refresh_token || !STRAVA_CLIENT_ID || !STRAVA_CLIENT_SECRET) {
    return null;
  }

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

  if (!r.ok) {
    console.error("Failed to refresh Strava token", await r.text());
    return null;
  }

  const tok = await r.json();
  const accessToken = tok["access_token"] as string;
  const refreshToken = tok["refresh_token"] as string;
  const expiresAtSec = tok["expires_at"] as number;

  const { error: upErr } = await admin
    .from("provider_links")
    .update({
      access_token: accessToken,
      refresh_token: refreshToken,
      expires_at: new Date(expiresAtSec * 1000).toISOString(),
    })
    .eq("user_id", userId)
    .eq("provider", "strava");

  if (upErr) {
    console.error("Failed to update new Strava token in DB", upErr);
    // DB 업데이트에 실패해도, 현재 세션에서는 새 토큰을 사용할 수 있으므로 반환.
  }
  return accessToken;
}

// --- Helper Functions End ---

Deno.serve(async (req: Request) => {
  try {
    const body = (await req.json()) as Body;
    const jwt = req.headers.get("Authorization") ?? "";
    const userClient = createClient(SUPABASE_URL, SERVICE_ROLE, {
      global: { headers: { Authorization: jwt } },
    });
    const { data: u, error: uerr } = await userClient.auth.getUser();
    if (uerr || !u?.user)
      return new Response(JSON.stringify({ error: "unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });
    const userId = u.user.id;

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);
    const { data: link } = await admin
      .from("provider_links")
      .select("access_token, refresh_token, expires_at")
      .eq("user_id", userId)
      .eq("provider", "strava")
      .single();

    if (!link?.access_token)
      return new Response(JSON.stringify({ error: "strava not linked" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });

    // --- Token Refresh Logic Start ---
    let accessToken = link.access_token;
    const exp = parseExpiresAt(link.expires_at as string | null);

    if (exp && exp <= nowEpoch() + 60) {
      // 만료 1분 전이면 갱신
      const newAccessToken = await refreshStravaToken(admin, userId, link);
      if (newAccessToken) {
        accessToken = newAccessToken;
      } else {
        return new Response(
          JSON.stringify({ error: "failed to refresh strava token" }),
          { status: 500, headers: { "Content-Type": "application/json" } }
        );
      }
    }
    // --- Token Refresh Logic End ---

    // 범위 계산
    let after: number | undefined;
    let before: number | undefined;
    const now = new Date();
    if (body.mode === "weeks") {
      const w = Math.max(1, Math.min(52, body.weeks ?? 4));
      const start = new Date(now.getTime() - w * 7 * 24 * 3600 * 1000);
      after = toEpochSeconds(start);
      before = toEpochSeconds(now);
    } else {
      const start = body.start ? new Date(body.start) : undefined;
      const end = body.end ? new Date(body.end) : undefined;
      if (!start || !end)
        return new Response(JSON.stringify({ error: "start/end required" }), {
          status: 400,
          headers: { "Content-Type": "application/json" },
        });
      after = toEpochSeconds(start);
      before = toEpochSeconds(end);
    }

    // 수집
    let page = 1;
    const perPage = 200;
    let imported = 0;
    let backoff = 0;
    while (true) {
      if (backoff > 0) {
        await sleep(backoff);
        backoff = Math.min(backoff * 2, 4000);
      }
      const url = new URL("https://www.strava.com/api/v3/athlete/activities");
      if (after) url.searchParams.set("after", String(after));
      if (before) url.searchParams.set("before", String(before));
      url.searchParams.set("page", String(page));
      url.searchParams.set("per_page", String(perPage));

      let r = await fetch(url, {
        headers: { Authorization: `Bearer ${accessToken}` },
      });

      // --- 401 Unauthorized 처리 (토큰 만료) ---
      if (r.status === 401) {
        const newAccessToken = await refreshStravaToken(admin, userId, link);
        if (newAccessToken) {
          accessToken = newAccessToken;
          r = await fetch(url, {
            // 재시도
            headers: { Authorization: `Bearer ${accessToken}` },
          });
        } else {
          // 갱신 실패 시 루프 중단
          break;
        }
      }

      if (r.status === 429) {
        backoff = backoff === 0 ? 500 : backoff;
        continue;
      }
      if (!r.ok) break;
      const arr = (await r.json()) as any[];
      if (!Array.isArray(arr) || arr.length === 0) break;
      const runs = arr.filter(
        (a) => a?.sport_type === "Run" || a?.type === "Run"
      );
      const rows = runs.map((a) => ({
        id: a.id as number,
        user_id: userId,
        provider: "strava",
        start_at: a.start_date
          ? new Date(a.start_date).toISOString()
          : // start_date가 없는 경우(드물게 발생)에 대한 방어 코드
          a.start_date_local
          ? new Date(a.start_date_local).toISOString()
          : new Date().toISOString(),
        distance_m: typeof a.distance === "number" ? a.distance : null,
        moving_time_s: typeof a.moving_time === "number" ? a.moving_time : null,
        elapsed_time_s:
          typeof a.elapsed_time === "number" ? a.elapsed_time : null,
        total_elevation_gain:
          typeof a.total_elevation_gain === "number"
            ? a.total_elevation_gain
            : null,
        avg_pace_s_per_km:
          typeof a.average_speed === "number" && a.average_speed > 0
            ? Math.round(1000 / a.average_speed)
            : null,
        avg_hr:
          typeof a.average_heartrate === "number"
            ? Math.round(a.average_heartrate)
            : null,
        max_hr:
          typeof a.max_heartrate === "number"
            ? Math.round(a.max_heartrate)
            : null,
        raw: a,
      }));
      if (rows.length > 0) {
        const { error: upErr } = await admin
          .from("activities")
          .upsert(rows, { onConflict: "id" });
        if (!upErr) imported += rows.length;
      }

      backoff = 0; // 성공 시 백오프 초기화
      page++;
    }

    return new Response(JSON.stringify({ ok: true, imported }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
