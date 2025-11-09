import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:running_app/core/utils/poly_decode.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ActivityDetailScreen extends StatefulWidget {
  const ActivityDetailScreen({super.key, required this.activityId});

  final int activityId;

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  Map<String, dynamic>? _activityData;
  Map<String, dynamic>? _weatherData;
  final List<Map<String, dynamic>> _splits = [];
  Map<String, dynamic>? _analysisResult;
  bool _isAnalyzing = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadActivityData();
    _loadWeatherData();
    _loadSplits();
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _loadActivityData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
    });

    final data = await Supabase.instance.client
        .from('activities')
        .select()
        .eq('id', widget.activityId)
        .maybeSingle();

    if (data != null) {
      _activityData = data;
      // DB에 날씨 정보가 있는지 확인
      if (data['weather'] != null) {
        _weatherData = data['weather'] as Map<String, dynamic>;
      } else {
        // 없으면 엣지 펑션 호출
        _fetchAndSetWeather();
      }
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _loadWeatherData() async {
    if (_weatherData != null) return;
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      final result = await Supabase.instance.client.functions.invoke(
        'get_weather_for_activity',
        body: {'activity_id': widget.activityId},
        headers: jwt != null ? {'Authorization': 'Bearer $jwt'} : null,
      );
      if (result.data != null && mounted) {
        setState(() {
          _weatherData = result.data as Map<String, dynamic>;
        });
      }
    } catch (e) {
      // 날씨 정보 가져오기 실패는 앱 흐름에 치명적이지 않으므로,
      // 사용자에게 오류를 표시하지 않고 콘솔에만 기록합니다.
      debugPrint('Error fetching weather: $e');
    }
  }

  Future<void> _fetchAndSetWeather() async {
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      final result = await Supabase.instance.client.functions.invoke(
        'get_weather_for_activity',
        body: {'activity_id': widget.activityId},
        headers: jwt != null ? {'Authorization': 'Bearer $jwt'} : null,
      );
      if (result.data != null && mounted) {
        setState(() {
          _weatherData = result.data as Map<String, dynamic>;
        });
      }
    } catch (e) {
      // 날씨 정보 가져오기 실패는 앱 흐름에 치명적이지 않으므로,
      // 사용자에게 오류를 표시하지 않고 콘솔에만 기록합니다.
      debugPrint('Error fetching weather: $e');
    }
  }

  Future<Map<String, dynamic>> _loadStreams() async {
    // 1) DB에서 먼저 조회
    final List<dynamic> dbResult = await Supabase.instance.client
        .from('activity_streams')
        .select('stream_type, data')
        .eq('activity_id', widget.activityId);

    if (dbResult.isNotEmpty) {
      final streams = <String, dynamic>{};
      for (final row in dbResult) {
        streams[row['stream_type']] = {'data': row['data']};
      }
      return streams;
    }

    // 2) 없으면 함수 호출로 채우고 반환
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      final result = await Supabase.instance.client.functions.invoke(
        'strava_activity_streams',
        body: {'activity_id': widget.activityId},
        headers: jwt != null ? {'Authorization': 'Bearer $jwt'} : null,
      );
      if (result.data != null) {
        return result.data as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('Error fetching streams: $e');
    }

    return {};
  }

  Future<List<Map<String, dynamic>>> _loadSplits() async {
    // 1) DB에서 먼저 조회
    final List<dynamic> first = await Supabase.instance.client
        .from('activity_splits')
        .select(
          'split,distance_m,moving_time_s,elapsed_time_s,average_speed_mps,pace_seconds_per_km',
        )
        .eq('activity_id', widget.activityId)
        .order('split');
    if (first.isNotEmpty) {
      return first.cast<Map<String, dynamic>>();
    }

    // 2) 없으면 함수 호출로 채우고 재조회
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      await Supabase.instance.client.functions.invoke(
        'strava_activity_detail',
        body: {'activity_id': widget.activityId},
        headers: jwt != null ? {'Authorization': 'Bearer $jwt'} : null,
      );
    } catch (_) {}

    final List<dynamic> second = await Supabase.instance.client
        .from('activity_splits')
        .select(
          'split,distance_m,moving_time_s,elapsed_time_s,average_speed_mps,pace_seconds_per_km',
        )
        .eq('activity_id', widget.activityId)
        .order('split');
    if (second.isNotEmpty) return second.cast<Map<String, dynamic>>();
    return <Map<String, dynamic>>[];
  }

  String _fmtDistance(num? meters) {
    if (meters == null) return '-';
    final km = meters / 1000.0;
    return '${km.toStringAsFixed(2)} km';
  }

  String _fmtDuration(num? sec) {
    if (sec == null) return '-';
    final total = sec.toInt();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) return '${h}h ${m}m ${s}s';
    return '${m}m ${s}s';
  }

  String _fmtPace(num? secPerKm) {
    if (secPerKm == null) return '-';
    final min = secPerKm ~/ 60;
    final sec = (secPerKm % 60).round();
    return "$min'${sec.toString().padLeft(2, '0')}\"";
  }

  String _weekdayKr(int w) {
    switch (w) {
      case DateTime.monday:
        return '월';
      case DateTime.tuesday:
        return '화';
      case DateTime.wednesday:
        return '수';
      case DateTime.thursday:
        return '목';
      case DateTime.friday:
        return '금';
      case DateTime.saturday:
        return '토';
      case DateTime.sunday:
        return '일';
      default:
        return '';
    }
  }

  String _fmtDateTime(DateTime dt) {
    final localDt = dt.toLocal(); // UTC를 현지 시간으로 변환
    final y = localDt.year;
    final mo = localDt.month.toString().padLeft(2, '0');
    final d = localDt.day.toString().padLeft(2, '0');
    final wd = _weekdayKr(localDt.weekday);
    final hh = localDt.hour.toString().padLeft(2, '0');
    final mm = localDt.minute.toString().padLeft(2, '0');
    return '$y.$mo.$d ($wd) $hh:$mm';
  }

  num? _calcPaceFromSplit(Map<String, dynamic> s) {
    // Strava splits_metric는 distance, elapsed_time 또는 moving_time 등 제공.
    // distance(m)와 moving_time(s)로 페이스 계산
    final distance = (s['distance'] as num?) ?? (s['distance_m'] as num?);
    final moving = (s['moving_time'] as num?) ?? (s['elapsed_time'] as num?);
    if (distance == null || distance <= 0 || moving == null || moving <= 0) {
      return null;
    }
    final km = distance / 1000.0;
    final secPerKm = moving / km;
    return secPerKm;
  }

  // (미사용) 기본 스케일러는 상세 카드에서 별도 구현
  // double _progressFromPace(num? secPerKm) { ... }

  num? _averagePace(List<Map<String, dynamic>> splits) {
    if (splits.isEmpty) return null;
    final totalSec = splits.fold<num>(
      0,
      (p, e) => p + ((e['pace_seconds_per_km'] ?? 0) as num),
    );
    return totalSec / splits.length;
  }

  // WMO Weather code -> IconData
  // https://open-meteo.com/en/docs
  IconData _getIcon(int code) {
    switch (code) {
      case 0:
        return Icons.wb_sunny; // Clear sky
      case 1:
        return Icons.wb_cloudy; // Mainly clear
      case 2:
        return Icons.wb_cloudy; // partly cloudy
      case 3:
        return Icons.cloud; // overcast
      case 45:
        return Icons.foggy; // Fog
      case 48:
        return Icons.foggy; // depositing rime fog
      case 51:
        return Icons.grain; // Drizzle light
      case 53:
        return Icons.grain; // Drizzle moderate
      case 55:
        return Icons.grain; // Drizzle dense
      case 56:
        return Icons.ac_unit; // Freezing Drizzle: Light
      case 57:
        return Icons.ac_unit; // Freezing Drizzle: dense
      case 61:
        return Icons.water_drop; // Rain: Slight
      case 63:
        return Icons.water_drop; // Rain: moderate
      case 65:
        return Icons.water_drop; // Rain: heavy
      case 66:
        return Icons.ac_unit; // Freezing Rain: Light
      case 67:
        return Icons.ac_unit; // Freezing Rain: heavy
      case 71:
        return Icons.snowing; // Snow fall: Slight
      case 73:
        return Icons.snowing; // Snow fall: moderate
      case 75:
        return Icons.snowing; // Snow fall: heavy
      case 77:
        return Icons.grain; // Snow grains
      case 80:
        return Icons.shower; // Rain showers: Slight
      case 81:
        return Icons.shower; // Rain showers: moderate
      case 82:
        return Icons.shower; // Rain showers: violent
      case 85:
        return Icons.snowing; // Snow showers slight
      case 86:
        return Icons.snowing; // Snow showers heavy
      case 95:
        return Icons.thunderstorm; // Thunderstorm: Slight or moderate
      case 96:
        return Icons.thunderstorm; // Thunderstorm with slight hail
      case 99:
        return Icons.thunderstorm; // Thunderstorm with heavy hail
      default:
        return Icons.thermostat;
    }
  }

  // (미사용) 색상 계산은 상세 카드에서 별도 구현
  // Color _colorForSplit(BuildContext context, num? pace, num? avg) { ... }

  Future<void> _requestAIAnalysis() async {
    if (_isAnalyzing) return;

    setState(() {
      _isAnalyzing = true;
    });

    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;

      final body = {
        'activity_id': widget.activityId,
        'analysis_type': 'running_analysis', // 고정
      };

      final result = await Supabase.instance.client.functions.invoke(
        'analyze_running_data',
        body: body,
        headers: jwt != null ? {'Authorization': 'Bearer $jwt'} : null,
      );

      if (result.data != null && result.data['success'] == true) {
        setState(() {
          _analysisResult = result.data;
        });

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('AI 분석이 완료되었습니다!')));
      } else {
        throw Exception('분석 실패');
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('AI 분석 요청 실패: $e')));
    } finally {
      setState(() {
        _isAnalyzing = false;
      });
    }
  }

  String _getWeekday(int weekday) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return weekdays[weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('활동 상세')),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _activityData == null
            ? const Center(child: Text('활동을 불러오지 못했습니다.'))
            : SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if ((_activityData?['start_at'] as String?) != null)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.calendar_today,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _fmtDateTime(
                              DateTime.parse(
                                _activityData!['start_at'] as String,
                              ),
                            ),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          if (_weatherData != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _getIcon(
                                    (_weatherData!['weather_code'] as num)
                                        .toInt(),
                                  ),
                                  size: 20,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${(_weatherData!['temperature'] as num).toStringAsFixed(1)} °C',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ],
                            ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _MetricTile(
                          label: '거리',
                          value: _fmtDistance(
                            _activityData?['distance_m'] as num?,
                          ),
                        ),
                        const SizedBox(width: 12),
                        _MetricTile(
                          label: '시간',
                          value: _fmtDuration(
                            _activityData?['moving_time_s'] as num?,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _MetricTile(
                          label: '페이스',
                          value: _fmtPace(
                            _activityData?['avg_pace_s_per_km'] as num?,
                          ),
                        ),
                        const SizedBox(width: 12),
                        _MetricTile(
                          label: '평균심박',
                          value: _activityData?['avg_hr'] != null
                              ? '${(_activityData?['avg_hr'] as num).toInt()} bpm'
                              : '-',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _MetricTile(
                          label: '상승 고도',
                          value: _activityData?['total_elevation_gain'] != null
                              ? '${(_activityData!['total_elevation_gain'] as num).toStringAsFixed(1)} m'
                              : '-',
                        ),
                        const SizedBox(width: 12),
                        const Expanded(child: SizedBox()), // 빈 공간 채우기
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 스플릿(1km 페이스) 카드
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _loadSplits(),
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final splits = snap.data ?? const [];
                        if (splits.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final avg = _averagePace(splits);
                        return Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                          ),
                          child: _SplitsCard(
                            splits: splits,
                            avgPaceSec: avg,
                            fmtPace: _fmtPace,
                            calcPaceFromSplit: _calcPaceFromSplit,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    // --- 고도 그래프 카드 ---
                    FutureBuilder<Map<String, dynamic>>(
                      future: _loadStreams(),
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final streams = snap.data ?? {};
                        final distanceStream =
                            streams['distance']?['data'] as List<dynamic>?;
                        final altitudeStream =
                            streams['altitude']?['data'] as List<dynamic>?;

                        if (distanceStream == null ||
                            altitudeStream == null ||
                            distanceStream.isEmpty ||
                            altitudeStream.isEmpty) {
                          return const SizedBox.shrink();
                        }

                        return Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '고도',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 16),
                                SizedBox(
                                  height: 150,
                                  child: _ElevationChart(
                                    distanceStream: distanceStream.cast<num>(),
                                    altitudeStream: altitudeStream.cast<num>(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Builder(
                      builder: (context) {
                        final raw =
                            _activityData?['raw'] as Map<String, dynamic>?;
                        final mapObj = raw?['map'] as Map<String, dynamic>?;
                        final poly = mapObj?['summary_polyline'] as String?;
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            height: 240,
                            child: poly == null || poly.isEmpty
                                ? Container(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHighest,
                                    child: const Center(
                                      child: Text('지도 정보가 없습니다'),
                                    ),
                                  )
                                : _MapWithPolyline(summaryPolyline: poly),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    if (_activityData?['raw'] != null)
                      ExpansionTile(
                        title: const Text('원본 데이터 보기'),
                        children: [
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Text(_activityData!['raw'].toString()),
                          ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    // --- AI 분석 요청 카드 ---
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.psychology,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'AI 분석',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '이 러닝 활동을 AI 코치가 분석해드립니다',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 16),

                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _isAnalyzing
                                    ? null
                                    : _requestAIAnalysis,
                                icon: _isAnalyzing
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.auto_awesome),
                                label: Text(
                                  _isAnalyzing ? '분석 중...' : '성과 분석 요청',
                                ),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // --- AI 분석 결과 ---
                    if (_analysisResult != null)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.psychology,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'AI 분석 결과',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    onPressed: () {
                                      setState(() {
                                        _analysisResult = null;
                                      });
                                    },
                                    icon: const Icon(Icons.close),
                                    tooltip: '결과 닫기',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withOpacity(0.3),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  _analysisResult!['result'] ?? '분석 결과가 없습니다.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
      ),
    );
  }
}

class _ElevationChart extends StatelessWidget {
  const _ElevationChart({
    required this.distanceStream,
    required this.altitudeStream,
  });

  final List<num> distanceStream;
  final List<num> altitudeStream;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spots = <FlSpot>[];
    for (int i = 0; i < distanceStream.length; i++) {
      spots.add(
        FlSpot(
          distanceStream[i].toDouble() / 1000, // km 단위
          altitudeStream[i].toDouble(),
        ),
      );
    }

    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (value, meta) {
                return Text(
                  '${value.toInt()}m',
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.left,
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: (distanceStream.last.toDouble() / 1000 / 5)
                  .ceilToDouble(),
              getTitlesWidget: (value, meta) {
                return Text(
                  '${value.toInt()}km',
                  style: theme.textTheme.bodySmall,
                );
              },
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: theme.colorScheme.primary,
            barWidth: 2,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                colors: [
                  theme.colorScheme.primary.withOpacity(0.3),
                  theme.colorScheme.primary.withOpacity(0.0),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                value,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// 커스텀 페인터 기반 프리뷰는 제거하고 실제 지도 SDK로 렌더링

class _MapWithPolyline extends StatelessWidget {
  const _MapWithPolyline({required this.summaryPolyline});
  final String summaryPolyline;

  @override
  Widget build(BuildContext context) {
    final points = PolyDecode()
        .decode(summaryPolyline, accuracy: 100000)
        .map((p) => LatLng(p[0], p[1]))
        .toList();

    if (points.isEmpty) {
      return Container(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Center(child: Text('경로 정보 없음')),
      );
    }
    return FlutterMap(
      options: MapOptions(
        initialCenter: points[points.length ~/ 2],
        initialZoom: 13,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.running_app',
        ),
        PolylineLayer(
          polylines: [
            Polyline(
              points: points,
              strokeWidth: 4,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ],
    );
  }
}

class SplitDisplaySettings {
  final double colorThreshold;
  final double minPace;
  final double maxPace;
  final double? goalPace;

  const SplitDisplaySettings({
    required this.colorThreshold,
    required this.minPace,
    required this.maxPace,
    this.goalPace,
  });

  SplitDisplaySettings copyWith({
    double? colorThreshold,
    double? minPace,
    double? maxPace,
    double? goalPace,
  }) {
    return SplitDisplaySettings(
      colorThreshold: colorThreshold ?? this.colorThreshold,
      minPace: minPace ?? this.minPace,
      maxPace: maxPace ?? this.maxPace,
      goalPace: goalPace ?? this.goalPace,
    );
  }
}

class _SplitsCard extends StatefulWidget {
  const _SplitsCard({
    required this.splits,
    required this.avgPaceSec,
    required this.fmtPace,
    required this.calcPaceFromSplit,
  });
  final List<Map<String, dynamic>> splits;
  final num? avgPaceSec;
  final String Function(num?) fmtPace;
  final num? Function(Map<String, dynamic>) calcPaceFromSplit;

  @override
  State<_SplitsCard> createState() => _SplitsCardState();
}

class _SplitsCardState extends State<_SplitsCard> {
  late SplitDisplaySettings _settings;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _settings = SplitDisplaySettings(
        colorThreshold: prefs.getDouble('split_color_threshold') ?? 30.0,
        minPace: prefs.getDouble('split_min_pace') ?? 180.0,
        maxPace: prefs.getDouble('split_max_pace') ?? 420.0,
        goalPace: prefs.getDouble('split_goal_pace'),
      );
    } catch (e) {
      // 기본값 사용
      _settings = const SplitDisplaySettings(
        colorThreshold: 30.0,
        minPace: 180.0,
        maxPace: 420.0,
      );
    }

    setState(() {
      _isLoading = false;
    });
  }

  void _onSettingsChanged(SplitDisplaySettings newSettings) {
    setState(() {
      _settings = newSettings;
    });
  }

  // 사용자 커스터마이즈 값(초)
  final double _thresholdSec = 10; // ± 임계값(기본 10초)
  final double _minPaceSec = 180; // 3:00/km
  final double _maxPaceSec = 480; // 8:00/km
  String? _goalPaceInput; // m:ss/km 형식 입력값

  num? get _goalPaceSec {
    final v = _parsePaceToSec(_goalPaceInput);
    return v;
  }

  num? _parsePaceToSec(String? s) {
    if (s == null || s.trim().isEmpty) return null;
    final parts = s.trim().split(':');
    if (parts.length != 2) return null;
    final m = int.tryParse(parts[0]);
    final sec = int.tryParse(parts[1]);
    if (m == null || sec == null) return null;
    return m * 60 + sec;
  }

  double _progressFromPace(num? secPerKm) {
    if (secPerKm == null) return 0.0;
    final v =
        1.0 -
        ((secPerKm.toDouble() - _minPaceSec) / (_maxPaceSec - _minPaceSec));
    return v.clamp(0.0, 1.0);
  }

  Color _colorForSplit(num? pace, num? ref) {
    final cs = Theme.of(context).colorScheme;
    if (pace == null || ref == null) return cs.primary;
    final diff = pace.toDouble() - ref.toDouble();
    if (diff <= -_thresholdSec) return const Color(0xFF2E7D32); // 빠름(그린)
    if (diff >= _thresholdSec) return const Color(0xFFD32F2F); // 느림(레드)
    return const Color(0xFFF9A825); // 근처(옐로우)
  }

  @override
  Widget build(BuildContext context) {
    final avg = widget.avgPaceSec;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('1km 스플릿', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              // 설정 버튼(바텀시트로 옵션)
              IconButton(
                icon: const Icon(Icons.tune),
                onPressed: () async {
                  await showModalBottomSheet(
                    context: context,
                    showDragHandle: true,
                    builder: (_) => _SettingsSheet(
                      onSettingsChanged: _onSettingsChanged,
                      initialSettings: _settings,
                    ),
                  );
                },
              ),
            ],
          ),
          if (avg != null) ...[
            Text(
              '평균 페이스: ${widget.fmtPace(avg)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 8),
          ...widget.splits.map((s) {
            final idx = s['split'] as int?;
            final pace =
                (s['pace_seconds_per_km'] as num?) ??
                widget.calcPaceFromSplit(s);
            final barColor = _colorForSplit(pace, _goalPaceSec ?? avg);
            return InkWell(
              onTap: () => _showSplitDetail(context, s),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(width: 36, child: Text('${idx ?? '-'}')),
                    Expanded(
                      child: SizedBox(
                        height: 14,
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final w = c.maxWidth;
                            final p = _progressFromPace(pace);
                            final ref = _goalPaceSec ?? avg;
                            final refP = _progressFromPace(ref);
                            return Stack(
                              children: [
                                Container(
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                ),
                                FractionallySizedBox(
                                  widthFactor: p,
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: barColor,
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                  ),
                                ),
                                if (ref != null)
                                  Positioned(
                                    left: (w * refP) - 1,
                                    top: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 2,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.secondary,
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(widget.fmtPace(pace)),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  void _showSplitDetail(BuildContext context, Map<String, dynamic> s) {
    final dist = s['distance_m'] ?? s['distance'];
    final mov = s['moving_time_s'] ?? s['moving_time'];
    final el = s['elapsed_time_s'] ?? s['elapsed_time'];
    final spd = s['average_speed_mps'] ?? s['average_speed'];
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('스플릿 상세', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              _kv(
                '거리',
                dist != null
                    ? '${((dist as num) / 1000).toStringAsFixed(2)} km'
                    : '-',
              ),
              _kv('이동시간', mov != null ? _fmtDurationLocal(mov as num) : '-'),
              _kv('경과시간', el != null ? _fmtDurationLocal(el as num) : '-'),
              _kv(
                '평균속도',
                spd != null ? '${(spd as num).toStringAsFixed(2)} m/s' : '-',
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 80, child: Text(k)),
          const SizedBox(width: 8),
          Expanded(child: Text(v, textAlign: TextAlign.right)),
        ],
      ),
    );
  }

  String _fmtDurationLocal(num sec) {
    final total = sec.toInt();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) return '${h}h ${m}m ${s}s';
    return '${m}m ${s}s';
  }
}

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({
    required this.onSettingsChanged,
    required this.initialSettings,
  });

  final Function(SplitDisplaySettings) onSettingsChanged;
  final SplitDisplaySettings initialSettings;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late SplitDisplaySettings _settings;
  late TextEditingController _goalPaceController;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
    _goalPaceController = TextEditingController(
      text: _settings.goalPace != null ? '${_settings.goalPace!.toInt()}' : '',
    );
  }

  @override
  void dispose() {
    _goalPaceController.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('split_color_threshold', _settings.colorThreshold);
      await prefs.setDouble('split_min_pace', _settings.minPace);
      await prefs.setDouble('split_max_pace', _settings.maxPace);
      if (_settings.goalPace != null) {
        await prefs.setDouble('split_goal_pace', _settings.goalPace!);
      } else {
        await prefs.remove('split_goal_pace');
      }

      widget.onSettingsChanged(_settings);
      Navigator.of(context).pop();

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('설정이 저장되었습니다')));
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('설정 저장 실패: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('표시 설정', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          Text('색상 임계값 (±초)'),
          Slider(
            min: 0,
            max: 60,
            divisions: 60,
            value: _settings.colorThreshold,
            label: '${_settings.colorThreshold.toInt()}초',
            onChanged: (v) => setState(
              () => _settings = _settings.copyWith(colorThreshold: v),
            ),
          ),
          const SizedBox(height: 8),
          Text('스케일 범위 (분:초/km) — 최소'),
          Row(
            children: [
              Expanded(
                child: Slider(
                  min: 120,
                  max: 600,
                  value: _settings.minPace,
                  onChanged: (v) => setState(
                    () => _settings = _settings.copyWith(minPace: v),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(_fmt(_settings.minPace)),
            ],
          ),
          const SizedBox(height: 4),
          Text('스케일 범위 (분:초/km) — 최대'),
          Row(
            children: [
              Expanded(
                child: Slider(
                  min: _settings.minPace + 60,
                  max: 900,
                  value: _settings.maxPace,
                  onChanged: (v) => setState(
                    () => _settings = _settings.copyWith(maxPace: v),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(_fmt(_settings.maxPace)),
            ],
          ),
          const SizedBox(height: 8),
          Text('목표 페이스 (m:ss/km)'),
          TextField(
            controller: _goalPaceController,
            decoration: const InputDecoration(hintText: '예: 4:30'),
            keyboardType: TextInputType.datetime,
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              onPressed: _saveSettings,
              child: const Text('적용'),
            ),
          ),
        ],
      ),
    );
  }

  String _fmt(double sec) {
    final s = sec.toInt();
    final m = s ~/ 60;
    final r = s % 60;
    return '$m:${r.toString().padLeft(2, '0')}/km';
  }
}
