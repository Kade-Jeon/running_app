import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, SupabaseClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const STRAVA_CLIENT_ID = Deno.env.get("STRAVA_CLIENT_ID") ?? "";
const STRAVA_CLIENT_SECRET = Deno.env.get("STRAVA_CLIENT_SECRET") ?? "";

// --- Helper Functions (토큰 갱신 등) ---

function nowEpoch() {
  return Math.floor(Date.now() / 1000);
}

function parseExpiresAt(s: string | null): number | null {
  if (!s) return null;
  const d = new Date(s);
  return isNaN(d.getTime()) ? null : Math.floor(d.getTime() / 1000);
}

async function getUserId(req: Request): Promise<string | null> {
  const jwt = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, SERVICE_ROLE, {
    global: { headers: { Authorization: jwt } },
  });
  const { data, error } = await userClient.auth.getUser();
  if (error || !data?.user?.id) return null;
  return data.user.id;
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
  if (!r.ok) return null;

  const tok = await r.json();
  const accessToken = tok["access_token"] as string;
  const refreshToken = tok["refresh_token"] as string;
  const expiresAtSec = tok["expires_at"] as number;

  await admin
    .from("provider_links")
    .update({
      access_token: accessToken,
      refresh_token: refreshToken,
      expires_at: new Date(expiresAtSec * 1000).toISOString(),
    })
    .eq("user_id", userId)
    .eq("provider", "strava");

  return accessToken;
}

// --- Main Handler ---

Deno.serve(async (req: Request) => {
  try {
    const { activity_id } = await req.json().catch(() => ({}));
    const activityId = Number(activity_id);
    if (!activityId || Number.isNaN(activityId)) {
      return new Response(JSON.stringify({ error: "activity_id required" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    const userId = await getUserId(req);
    if (!userId) {
      return new Response(JSON.stringify({ error: "unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });
    }

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);

    // 1. 사용자 소유의 활동인지 먼저 확인
    const { error: ownerErr } = await admin
      .from("activities")
      .select("id")
      .eq("id", activityId)
      .eq("user_id", userId)
      .single();
    if (ownerErr) {
      return new Response(
        JSON.stringify({ error: "activity not found or not owned by user" }),
        {
          status: 404,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    // 2. 토큰 가져오기 및 갱신
    const { data: link } = await admin
      .from("provider_links")
      .select("access_token, refresh_token, expires_at")
      .eq("user_id", userId)
      .eq("provider", "strava")
      .single();

    if (!link?.access_token) {
      return new Response(JSON.stringify({ error: "strava not linked" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });
    }

    let accessToken = link.access_token;
    const exp = parseExpiresAt(link.expires_at as string | null);
    if (exp && exp <= nowEpoch() + 60) {
      accessToken =
        (await refreshStravaToken(admin, userId, link)) ?? accessToken;
    }

    // 3. Strava API에서 스트림 데이터 요청
    const keys = "distance,altitude";
    const url = `https://www.strava.com/api/v3/activities/${activityId}/streams?keys=${keys}&key_by_type=true`;

    let r = await fetch(url, {
      headers: { Authorization: `Bearer ${accessToken}` },
    });

    if (r.status === 401) {
      // 토큰 만료 시 재시도
      accessToken =
        (await refreshStravaToken(admin, userId, link)) ?? accessToken;
      r = await fetch(url, {
        headers: { Authorization: `Bearer ${accessToken}` },
      });
    }

    if (!r.ok) {
      const msg = await r.text();
      return new Response(
        JSON.stringify({ error: "strava streams fetch failed", detail: msg }),
        {
          status: 502,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    const streams = await r.json();

    // 4. DB에 스트림 데이터 저장 (Upsert)
    const upsertPayload = Object.entries(streams).map(([type, data]) => ({
      activity_id: activityId,
      stream_type: type,
      data: (data as any).data, // Strava는 { data: [...] } 구조로 반환
    }));

    if (upsertPayload.length > 0) {
      const { error: upsertErr } = await admin
        .from("activity_streams")
        .upsert(upsertPayload, { onConflict: "activity_id,stream_type" });

      if (upsertErr) {
        console.error("Failed to upsert activity streams", upsertErr);
        // 실패해도 에러를 반환하지 않고, 일단 조회된 데이터를 클라이언트에 전달
      }
    }

    return new Response(JSON.stringify(streams), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
