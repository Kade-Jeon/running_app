import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, SupabaseClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const GEMINI_API_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";

// --- Helper Functions ---

async function getUserId(req: Request): Promise<string | null> {
  const jwt = req.headers.get("Authorization") ?? "";
  const userClient = createClient(SUPABASE_URL, SERVICE_ROLE, {
    global: { headers: { Authorization: jwt } },
  });
  const { data, error } = await userClient.auth.getUser();
  if (error || !data?.user?.id) return null;
  return data.user.id;
}

async function getPromptTemplate(
  admin: SupabaseClient,
  templateName: string
): Promise<{ prompt_text: string; variables: string[] } | null> {
  const { data, error } = await admin
    .from("prompt_templates")
    .select("prompt_text, variables")
    .eq("name", templateName)
    .eq("is_active", true)
    .single();

  if (error || !data) return null;
  return {
    prompt_text: data.prompt_text,
    variables: data.variables as string[],
  };
}

async function fetchActivityData(
  admin: SupabaseClient,
  activityId: number,
  userId: string
): Promise<any> {
  // 활동 기본 정보
  const { data: activity, error: activityError } = await admin
    .from("activities")
    .select("*")
    .eq("id", activityId)
    .eq("user_id", userId)
    .single();

  if (activityError || !activity) return null;

  // 페이스 분할 정보
  const { data: splits } = await admin
    .from("activity_splits")
    .select("*")
    .eq("activity_id", activityId)
    .order("split");

  // 스트림 데이터 (고도, 거리)
  const { data: streams } = await admin
    .from("activity_streams")
    .select("*")
    .eq("activity_id", activityId);

  return {
    activity,
    splits,
    streams,
  };
}

async function fetchMultipleActivityData(
  admin: SupabaseClient,
  activityIds: number[],
  userId: string
): Promise<any[]> {
  const activitiesData = [];

  for (const activityId of activityIds) {
    // 활동 기본 정보
    const { data: activity, error: activityError } = await admin
      .from("activities")
      .select("*")
      .eq("id", activityId)
      .eq("user_id", userId)
      .single();

    if (activityError || !activity) continue;

    // 페이스 분할 정보
    const { data: splits } = await admin
      .from("activity_splits")
      .select("*")
      .eq("activity_id", activityId)
      .order("split");

    // 스트림 데이터 (고도, 거리)
    const { data: streams } = await admin
      .from("activity_streams")
      .select("*")
      .eq("activity_id", activityId);

    activitiesData.push({
      activity,
      splits,
      streams,
    });
  }

  return activitiesData;
}

function formatDataSummary(data: any): string {
  const { activity, splits, streams } = data;

  let summary = `**활동 정보**
- 날짜: ${new Date(activity.start_date).toLocaleDateString("ko-KR")}
- 총 거리: ${(activity.distance / 1000).toFixed(2)}km
- 총 시간: ${Math.floor(activity.moving_time / 60)}분 ${
    activity.moving_time % 60
  }초
- 평균 페이스: ${Math.floor(activity.average_speed * 3.6)}분/km
- 총 상승고도: ${activity.total_elevation_gain || 0}m`;

  if (splits && splits.length > 0) {
    summary += `\n\n**페이스 분할 (1km 기준)**
- 최고 페이스: ${Math.floor(
      Math.min(...splits.map((s: any) => s.pace_seconds_per_km)) / 60
    )}분 ${Math.min(...splits.map((s: any) => s.pace_seconds_per_km)) % 60}초
- 최저 페이스: ${Math.floor(
      Math.max(...splits.map((s: any) => s.pace_seconds_per_km)) / 60
    )}분 ${Math.max(...splits.map((s: any) => s.pace_seconds_per_km)) % 60}초
- 페이스 변동성: ${splits.length > 1 ? "높음" : "낮음"}`;
  }

  if (streams && streams.length > 0) {
    const altitudeStream = streams.find(
      (s: any) => s.stream_type === "altitude"
    );
    if (altitudeStream && altitudeStream.data) {
      const altitudes = altitudeStream.data as number[];
      const minAlt = Math.min(...altitudes);
      const maxAlt = Math.max(...altitudes);
      summary += `\n\n**고도 정보**
- 최저 고도: ${minAlt}m
- 최고 고도: ${maxAlt}m
- 고도 변화: ${maxAlt - minAlt}m`;
    }
  }

  return summary;
}

function formatMultipleDataSummary(activitiesData: any[]): string {
  if (activitiesData.length === 0) return "활동 데이터가 없습니다.";

  let summary = `**종합 활동 정보 (${activitiesData.length}개 활동)**
`;

  // 전체 통계 계산
  let totalDistance = 0;
  let totalTime = 0;
  let totalElevation = 0;
  const allPaces: number[] = [];
  const allSplits: any[] = [];

  for (const data of activitiesData) {
    const { activity, splits } = data;

    totalDistance += activity.distance;
    totalTime += activity.moving_time;
    totalElevation += activity.total_elevation_gain || 0;

    if (activity.average_speed > 0) {
      allPaces.push(activity.average_speed);
    }

    if (splits && splits.length > 0) {
      allSplits.push(...splits);
    }
  }

  // 평균 계산
  const avgDistance = totalDistance / activitiesData.length;
  const avgTime = totalTime / activitiesData.length;
  const avgElevation = totalElevation / activitiesData.length;
  const avgPace =
    allPaces.length > 0
      ? allPaces.reduce((a, b) => a + b) / allPaces.length
      : 0;

  summary += `- 총 거리: ${(totalDistance / 1000).toFixed(2)}km
- 평균 거리: ${(avgDistance / 1000).toFixed(2)}km
- 총 시간: ${Math.floor(totalTime / 60)}분 ${totalTime % 60}초
- 평균 시간: ${Math.floor(avgTime / 60)}분 ${avgTime % 60}초
- 평균 페이스: ${Math.floor(avgPace * 3.6)}분/km
- 총 상승고도: ${totalElevation.toFixed(0)}m
- 평균 상승고도: ${avgElevation.toFixed(0)}m`;

  // 페이스 분할 통계
  if (allSplits.length > 0) {
    const minPace = Math.min(
      ...allSplits.map((s: any) => s.pace_seconds_per_km)
    );
    const maxPace = Math.max(
      ...allSplits.map((s: any) => s.pace_seconds_per_km)
    );

    summary += `\n\n**페이스 분할 통계 (${allSplits.length}개 분할)**
- 최고 페이스: ${Math.floor(minPace / 60)}분 ${minPace % 60}초
- 최저 페이스: ${Math.floor(maxPace / 60)}분 ${maxPace % 60}초
- 페이스 변동성: ${allSplits.length > 1 ? "높음" : "낮음"}`;
  }

  // 개별 활동 요약
  summary += `\n\n**개별 활동 요약**`;
  for (let i = 0; i < activitiesData.length; i++) {
    const data = activitiesData[i];
    const { activity } = data;
    const date = new Date(activity.start_date).toLocaleDateString("ko-KR");

    summary += `\n${i + 1}. ${date}: ${(activity.distance / 1000).toFixed(
      2
    )}km, ${Math.floor(activity.moving_time / 60)}분, 페이스 ${Math.floor(
      activity.average_speed * 3.6
    )}분/km`;
  }

  return summary;
}

async function callGemini(prompt: string): Promise<string> {
  if (!GEMINI_API_KEY) {
    throw new Error("Gemini API key not configured");
  }

  const response = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=${GEMINI_API_KEY}`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        contents: [
          {
            parts: [
              {
                text: prompt,
              },
            ],
          },
        ],
        generationConfig: {
          temperature: 0.7,
          maxOutputTokens: 2000,
          topP: 0.8,
          topK: 40,
        },
      }),
    }
  );

  if (!response.ok) {
    const error = await response.text();
    throw new Error(`Gemini API error: ${error}`);
  }

  const result = await response.json();

  if (
    result.candidates &&
    result.candidates[0] &&
    result.candidates[0].content
  ) {
    const aiResponse = result.candidates[0].content.parts[0].text;

    // JSON 응답 검증 및 정리
    try {
      // JSON 코드 블록에서 실제 JSON 추출
      let jsonText = aiResponse;

      // ```json ... ``` 형태의 코드 블록이 있다면 제거
      if (aiResponse.includes("```json")) {
        const jsonStart = aiResponse.indexOf("```json") + 7;
        const jsonEnd = aiResponse.lastIndexOf("```");
        if (jsonStart > 6 && jsonEnd > jsonStart) {
          jsonText = aiResponse.substring(jsonStart, jsonEnd).trim();
        }
      } else if (aiResponse.includes("```")) {
        // 일반 코드 블록 제거
        const jsonStart = aiResponse.indexOf("```") + 3;
        const jsonEnd = aiResponse.lastIndexOf("```");
        if (jsonStart > 2 && jsonEnd > jsonStart) {
          jsonText = aiResponse.substring(jsonStart, jsonEnd).trim();
        }
      }

      // JSON 파싱 테스트
      const parsedJson = JSON.parse(jsonText);

      // 응답이 유효한 JSON인지 확인
      if (typeof parsedJson === "object" && parsedJson !== null) {
        return jsonText; // 정리된 JSON 반환
      }
    } catch (parseError) {
      console.warn(
        "Failed to parse JSON response, returning raw text:",
        parseError
      );
    }

    // JSON 파싱 실패 시 원본 응답 반환
    return aiResponse;
  } else {
    throw new Error("Invalid response format from Gemini API");
  }
}

// --- Main Handler ---

Deno.serve(async (req: Request) => {
  try {
    const {
      activity_id,
      activity_ids,
      analysis_type = "running_analysis",
      target_distance,
      target_time,
    } = await req.json().catch(() => ({}));

    let activityIds: number[] = [];

    // 단일 활동 또는 여러 활동 처리
    if (activity_ids && Array.isArray(activity_ids)) {
      activityIds = activity_ids
        .map((id) => Number(id))
        .filter((id) => !Number.isNaN(id));
    } else if (activity_id) {
      activityIds = [Number(activity_id)];
    }

    if (activityIds.length === 0) {
      return new Response(
        JSON.stringify({ error: "activity_id or activity_ids required" }),
        {
          status: 400,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    const userId = await getUserId(req);
    if (!userId) {
      return new Response(JSON.stringify({ error: "unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });
    }

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE);

    // 1. 프롬프트 템플릿 가져오기
    const template = await getPromptTemplate(admin, analysis_type);
    if (!template) {
      return new Response(
        JSON.stringify({ error: "prompt template not found" }),
        {
          status: 400,
          headers: { "Content-Type": "application/json" },
        }
      );
    }

    // 2. 활동 데이터 가져오기
    let activityData: any;
    let dataSummary: string;

    if (analysis_type === "training_program" && activityIds.length > 1) {
      // 훈련 프로그램: 여러 활동 데이터 종합
      const activitiesData = await fetchMultipleActivityData(
        admin,
        activityIds,
        userId
      );
      if (activitiesData.length === 0) {
        return new Response(
          JSON.stringify({ error: "no valid activities found" }),
          {
            status: 404,
            headers: { "Content-Type": "application/json" },
          }
        );
      }
      dataSummary = formatMultipleDataSummary(activitiesData);
    } else {
      // 단일 활동 분석
      activityData = await fetchActivityData(admin, activityIds[0], userId);
      if (!activityData) {
        return new Response(JSON.stringify({ error: "activity not found" }), {
          status: 404,
          headers: { "Content-Type": "application/json" },
        });
      }
      dataSummary = formatDataSummary(activityData);
    }

    // 3. 프롬프트에 변수 치환
    let prompt = template.prompt_text;
    prompt = prompt.replace("{data_summary}", dataSummary);

    // 훈련 프로그램 요청 시 목표 값 치환
    if (analysis_type === "training_program") {
      if (target_distance && target_time) {
        const targetDistanceKm = Number(target_distance);
        const targetTimeSeconds = Number(target_time);
        const targetTimeFormatted = `${Math.floor(targetTimeSeconds / 60)}:${(
          targetTimeSeconds % 60
        )
          .toString()
          .padStart(2, "0")}`;

        prompt = prompt.replace(
          "{target_distance}",
          targetDistanceKm.toString()
        );
        prompt = prompt.replace("{target_time}", targetTimeFormatted);
      } else {
        return new Response(
          JSON.stringify({
            error:
              "target_distance and target_time required for training program",
          }),
          {
            status: 400,
            headers: { "Content-Type": "application/json" },
          }
        );
      }
    }

    // 4. AI 서비스 호출 (Gemini)
    let aiResponse: string;
    try {
      aiResponse = await callGemini(prompt);
    } catch (error) {
      console.error("AI service error:", error);
      return new Response(JSON.stringify({ error: "AI analysis failed" }), {
        status: 500,
        headers: { "Content-Type": "application/json" },
      });
    }

    // 5. 분석 결과를 DB에 저장
    const { error: saveError } = await admin.from("analysis_results").upsert(
      {
        user_id: userId,
        activity_id: activityIds[0], // 첫 번째 활동 ID를 메인으로 저장
        analysis_type: analysis_type,
        prompt_used: prompt,
        ai_response: aiResponse,
        created_at: new Date().toISOString(),
      },
      { onConflict: "user_id,activity_id,analysis_type" }
    );

    if (saveError) {
      console.error("Failed to save analysis result:", saveError);
    }

    return new Response(
      JSON.stringify({
        success: true,
        analysis_type: analysis_type,
        result: aiResponse,
        data_summary: dataSummary,
        target_distance: target_distance,
        target_time: target_time,
        activity_count: activityIds.length,
      }),
      {
        headers: { "Content-Type": "application/json" },
      }
    );
  } catch (e) {
    console.error("Analysis error:", e);
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
