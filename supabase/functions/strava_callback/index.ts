import "jsr:@supabase/functions-js/edge-runtime.d.ts";

// Strava가 리디렉션하는 HTTPS 엔드포인트 → 앱 딥링크로 302
// Verify JWT: OFF

const APP_SCHEME = "runningapp://oauth/strava";

Deno.serve((req: Request) => {
  const u = new URL(req.url);
  const code = u.searchParams.get("code") ?? "";
  const state = u.searchParams.get("state") ?? "";
  const err = u.searchParams.get("error") ?? "";
  const redirect = new URL(APP_SCHEME);
  if (code) redirect.searchParams.set("code", code);
  if (state) redirect.searchParams.set("state", state);
  if (err) redirect.searchParams.set("error", err);
  return new Response(null, {
    status: 302,
    headers: { Location: redirect.toString() },
  });
});
