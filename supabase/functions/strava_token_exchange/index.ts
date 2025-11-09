import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

// Verify JWT: ON

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const STRAVA_CLIENT_ID = Deno.env.get("STRAVA_CLIENT_ID")!;
const STRAVA_CLIENT_SECRET = Deno.env.get("STRAVA_CLIENT_SECRET")!;

Deno.serve(async (req: Request) => {
  try {
    const { code } = await req.json();
    if (!code)
      return new Response(JSON.stringify({ error: "code required" }), {
        status: 400,
        headers: { "Content-Type": "application/json" },
      });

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

    const body = new URLSearchParams({
      client_id: STRAVA_CLIENT_ID,
      client_secret: STRAVA_CLIENT_SECRET,
      code,
      grant_type: "authorization_code",
    });
    const r = await fetch("https://www.strava.com/oauth/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body,
    });
    if (!r.ok) {
      const msg = await r.text();
      return new Response(
        JSON.stringify({ error: "strava exchange failed", detail: msg }),
        { status: 502, headers: { "Content-Type": "application/json" } }
      );
    }
    const tok = await r.json();
    const accessToken = tok.access_token as string;
    const refreshToken = tok.refresh_token as string;
    const expiresAtSec = tok.expires_at as number;
    const athleteId = (tok.athlete?.id ?? null) as number | null;
    const scope = (tok?.scope ?? "activity:read") as string;

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);
    const { error: upErr } = await admin.from("provider_links").upsert(
      {
        user_id: userId,
        provider: "strava",
        external_athlete_id: athleteId,
        scope,
        status: "connected",
        access_token: accessToken,
        refresh_token: refreshToken,
        expires_at: new Date(expiresAtSec * 1000).toISOString(),
      },
      { onConflict: "user_id,provider" }
    );
    if (upErr)
      return new Response(
        JSON.stringify({ error: "db upsert failed", detail: upErr }),
        { status: 500, headers: { "Content-Type": "application/json" } }
      );

    return new Response(JSON.stringify({ ok: true }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
