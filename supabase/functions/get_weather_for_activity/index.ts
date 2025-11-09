import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, SupabaseClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

// JWT에서 사용자 ID를 안전하게 추출하는 헬퍼 함수
async function getUserId(req: Request): Promise<string | null> {
  const jwt = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, SERVICE_ROLE, {
    global: { headers: { Authorization: jwt } },
  });
  const { data, error } = await userClient.auth.getUser();
  if (error || !data?.user?.id) return null;
  return data.user.id;
}

// Open-Meteo API 응답에서 특정 시간에 맞는 날씨 데이터 추출
function findWeatherForHour(
  weatherData: any,
  activityDate: Date
): Record<string, unknown> | null {
  if (
    !weatherData?.hourly?.time ||
    !weatherData?.hourly?.temperature_2m ||
    !weatherData?.hourly?.weathercode
  ) {
    return null;
  }

  const activityHourStr = activityDate.toISOString().slice(0, 13) + ":00";
  const hourIndex = weatherData.hourly.time.indexOf(activityHourStr);

  if (hourIndex === -1) {
    return null;
  }

  return {
    temperature: weatherData.hourly.temperature_2m[hourIndex],
    weather_code: weatherData.hourly.weathercode[hourIndex],
    // 참고: https://open-meteo.com/en/docs#weathervariables
  };
}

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

    // 서비스 롤 클라이언트로 DB 접근 (RLS 우회)
    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);

    // 1. 활동 데이터 조회 (사용자 소유권 확인 포함)
    const { data: activity, error: actErr } = await admin
      .from("activities")
      .select("raw")
      .eq("id", activityId)
      .eq("user_id", userId) // 보안: 요청자가 활동 소유자인지 확인
      .single();

    if (actErr || !activity) {
      return new Response(JSON.stringify({ error: "activity not found" }), {
        status: 404,
        headers: { "Content-Type": "application/json" },
      });
    }

    const raw = activity.raw as Record<string, any>;
    const latlng = raw?.start_latlng as [number, number] | undefined;
    const startDateStr = raw?.start_date_local as string | undefined;

    if (
      !latlng ||
      !Array.isArray(latlng) ||
      latlng.length < 2 ||
      !startDateStr
    ) {
      return new Response(
        JSON.stringify({ error: "missing location or date in activity" }),
        {
          status: 400,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    // 2. Open-Meteo 날씨 API 호출
    const startDate = new Date(startDateStr);
    const dateOnly = startDate.toISOString().slice(0, 10);
    const weatherUrl = new URL("https://api.open-meteo.com/v1/forecast");
    weatherUrl.searchParams.set("latitude", String(latlng[0]));
    weatherUrl.searchParams.set("longitude", String(latlng[1]));
    weatherUrl.searchParams.set("start_date", dateOnly);
    weatherUrl.searchParams.set("end_date", dateOnly);
    weatherUrl.searchParams.set("hourly", "temperature_2m,weathercode");
    weatherUrl.searchParams.set("timezone", "auto");

    const weatherRes = await fetch(weatherUrl);
    if (!weatherRes.ok) {
      const msg = await weatherRes.text();
      return new Response(
        JSON.stringify({ error: "weather api fetch failed", detail: msg }),
        {
          status: 502,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    const weatherData = await weatherRes.json();
    const weatherForHour = findWeatherForHour(weatherData, startDate);

    if (!weatherForHour) {
      return new Response(
        JSON.stringify({
          error: "could not determine weather for the specific hour",
        }),
        {
          status: 404,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    // 3. 조회된 날씨 정보를 DB에 저장 (캐싱)
    const { error: updateErr } = await admin
      .from("activities")
      .update({ weather: weatherForHour })
      .eq("id", activityId);

    if (updateErr) {
      // 실패해도 에러를 반환하지 않고 날씨 정보만 우선 반환
      console.error(
        `Failed to cache weather for activity ${activityId}:`,
        updateErr
      );
    }

    // 4. 클라이언트에 날씨 정보 반환
    return new Response(JSON.stringify(weatherForHour), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 400,
      headers: { "Content-Type": "application/json" },
    });
  }
});
