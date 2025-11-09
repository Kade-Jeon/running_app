import "jsr:@supabase/functions-js/edge-runtime.d.ts";

// Strava 인증 URL을 생성하여 클라이언트에 반환
// Verify JWT: OFF (익명 진입 허용)

Deno.serve(async (req: Request) => {
  try {
    const { state } = await req.json().catch(() => ({ state: undefined }));
    const clientId = Deno.env.get("STRAVA_CLIENT_ID");
    if (!clientId) {
      return new Response(
        JSON.stringify({ error: "STRAVA_CLIENT_ID missing" }),
        {
          status: 500,
          headers: { "Content-Type": "application/json" },
        }
      );
    }
    const origin = new URL(req.url).origin; // https://<ref>.supabase.co
    const redirectUri = `${origin}/functions/v1/strava_callback`;

    const url = new URL("https://www.strava.com/oauth/mobile/authorize");
    url.searchParams.set("client_id", clientId);
    url.searchParams.set("redirect_uri", redirectUri);
    url.searchParams.set("response_type", "code");
    url.searchParams.set("approval_prompt", "auto");
    url.searchParams.set("scope", "activity:read");
    if (state) url.searchParams.set("state", String(state));

    return new Response(JSON.stringify({ authorize_url: url.toString() }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
