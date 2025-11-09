import 'package:flutter/material.dart';
import 'package:running_app/features/onboarding/presentation/screens/link_providers_screen.dart';
import 'package:running_app/features/running/presentation/screens/sync_activities_screen.dart';
import 'package:running_app/features/running/presentation/screens/activity_detail_screen.dart';
import 'package:running_app/features/profile/presentation/screens/profile_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:convert'; // Added for jsonDecode

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;
  final List<Map<String, dynamic>> _activities = [];
  final bool _isLoading = false;

  // 훈련 프로그램 요청 관련 상태
  final List<int> _selectedActivityIds = [];
  double? _selectedTargetDistance; // null로 초기화
  int? _selectedTargetTimeHours; // 시간 단위 추가
  int? _selectedTargetTimeMinutes; // 분 단위
  Map<String, dynamic>? _trainingProgramResult;
  bool _isAnalyzing = false;

  // 저장된 훈련 프로그램 표시 상태
  bool _showTrainingCreation = false;
  // 활동 선택 화면 표시 상태
  bool _showActivitySelection = false;

  @override
  void initState() {
    super.initState();
    _fetchActivities();

    // 현재 활동 데이터를 기반으로 기본 목표 설정
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setDefaultGoals();
    });
  }

  @override
  void dispose() {
    super.dispose();
  }

  void _setDefaultGoals() {
    if (_activities.isNotEmpty) {
      final currentDistance =
          (_activities.first['distance_m'] as num) / 1000; // km
      final currentTime = _activities.first['moving_time_s'] as num; // 초

      // 현재 거리의 1.2배, 현재 시간의 0.9배를 기본 목표로 설정
      _selectedTargetDistance = (currentDistance * 1.2).clamp(1.0, 42.2);
      final targetTimeSeconds = (currentTime * 0.9).clamp(
        600,
        14400,
      ); // 10분~4시간
      _selectedTargetTimeHours = (targetTimeSeconds / 3600).floor(); // 시간 계산
      _selectedTargetTimeMinutes = ((targetTimeSeconds % 3600) / 60)
          .floor(); // 분 계산

      setState(() {}); // UI 업데이트
    } else {
      // 활동이 없는 경우 기본값 설정
      _selectedTargetDistance = 5.0;
      _selectedTargetTimeHours = 0;
      _selectedTargetTimeMinutes = 30;
      setState(() {});
    }
  }

  Future<List<Map<String, dynamic>>> _fetchActivities() async {
    // RLS가 사용자 기준으로 필터링하므로 별도 user_id 필터 없이 조회 가능
    final res = await Supabase.instance.client
        .from('activities')
        .select('id,start_at,distance_m,moving_time_s,avg_pace_s_per_km,avg_hr')
        .eq('provider', 'strava')
        .order('start_at', ascending: false)
        .limit(100);
    return (res as List).cast<Map<String, dynamic>>();
  }

  Future<void> _openSync() async {
    final refreshed = await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SyncActivitiesScreen()));
    if (refreshed == true && mounted) setState(() {});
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
    if (h > 0) {
      return '${h}h ${m}m';
    }
    return '${m}m ${s}s';
  }

  String _fmtPace(num? secPerKm) {
    if (secPerKm == null || secPerKm <= 0) return '-';
    final sec = secPerKm.toInt();
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}/km';
  }

  void _openDetail(int activityId) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivityDetailScreen(activityId: activityId),
      ),
    );
  }

  Future<bool> _isAnyProviderLinked() async {
    try {
      final List<dynamic> result = await Supabase.instance.client
          .rpc('get_provider_links')
          .select();
      if (result.isNotEmpty) return true;
    } catch (_) {
      // 함수 미존재/권한 오류 시 미연동으로 간주
    }
    return false;
  }

  Widget _linkRequired(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.link_off, size: 48, color: cs.primary),
            const SizedBox(height: 12),
            const Text(
              '연동된 서비스가 없습니다.\n데이터를 보려면 먼저 서비스를 연동해 주세요.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 44,
              child: ElevatedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const LinkProvidersScreen(),
                    ),
                  );
                  if (mounted) setState(() {});
                },
                child: const Text('연동하기'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _records(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAnyProviderLinked(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data != true) return _linkRequired(context);

        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  // '활동' 제목 (왼쪽에 간단하게 배치)
                  Text(
                    '활동',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // 동기화 버튼을 오른쪽 끝으로 이동
                  const Spacer(),
                  IconButton(
                    onPressed: _openSync,
                    icon: const Icon(Icons.sync),
                    style: IconButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      foregroundColor: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _fetchActivities(),
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final items = snap.data!;
                    if (items.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('표시할 활동이 없습니다.'),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: _openSync,
                              icon: const Icon(Icons.sync),
                              label: const Text('동기화 시작'),
                            ),
                          ],
                        ),
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: () async => setState(() {}),
                      child: ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final a = items[index];
                          final startAtStr = a['start_at'] as String?;
                          final startAt = startAtStr != null
                              ? DateTime.tryParse(startAtStr)
                              : null;
                          final title = startAt != null
                              ? '${startAt.year}-${startAt.month.toString().padLeft(2, '0')}-${startAt.day.toString().padLeft(2, '0')}'
                              : '러닝';
                          return ListTile(
                            leading: const Icon(Icons.directions_run),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(title), // 날짜
                                ),
                                // 소스 정보 (나중에 아이콘으로 대체 예정)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary.withOpacity(0.3),
                                    ),
                                  ),
                                  child: Text(
                                    _getSourceName(a['source'] ?? 'strava'),
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 10,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              '${_fmtDistance(a['distance_m'] as num?)} · ${_fmtDuration(a['moving_time_s'] as num?)} · 페이스 ${_fmtPace(a['avg_pace_s_per_km'] as num?)}',
                            ),
                            trailing: a['avg_hr'] != null
                                ? Text('${(a['avg_hr'] as num).toInt()} bpm')
                                : null,
                            onTap: () {
                              final id = a['id'];
                              if (id is int) {
                                _openDetail(id);
                              } else if (id is num) {
                                _openDetail(id.toInt());
                              }
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // 훈련 탭
  Widget _training() {
    return Column(
      children: [
        // 제목
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            '훈련 프로그램',
            textAlign: TextAlign.left,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),

        // 저장된 훈련 프로그램 목록
        Expanded(child: _buildSavedTrainingPrograms()),

        // 훈련 생성하기 버튼 (하단 고정)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16.0),
          child: ElevatedButton.icon(
            onPressed: () {
              setState(() {
                _showTrainingCreation = true;
              });
            },
            icon: const Icon(Icons.add),
            label: const Text('훈련 프로그램 생성하기'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  // 저장된 훈련 프로그램 목록
  Widget _buildSavedTrainingPrograms() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _fetchSavedTrainingPrograms(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  '훈련 프로그램을 불러오는데 실패했습니다',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    setState(() {});
                  },
                  child: const Text('다시 시도'),
                ),
              ],
            ),
          );
        }

        final programs = snapshot.data ?? [];

        if (programs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.fitness_center_outlined,
                  size: 64,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(height: 16),
                Text(
                  '저장된 훈련 프로그램이 없습니다',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'AI를 통해 맞춤형 훈련 프로그램을 생성해보세요!',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          itemCount: programs.length,
          itemBuilder: (context, index) {
            final program = programs[index];
            return _buildTrainingProgramCard(program);
          },
        );
      },
    );
  }

  // 훈련 프로그램 카드
  Widget _buildTrainingProgramCard(Map<String, dynamic> program) {
    final createdAt =
        DateTime.tryParse(program['created_at'] ?? '') ?? DateTime.now();
    final targetDistance = program['target_distance']?.toString() ?? '0';
    final targetTime = program['target_time']?.toString() ?? '0';

    return Card(
      margin: const EdgeInsets.only(bottom: 12.0),
      child: InkWell(
        onTap: () {
          _showTrainingProgramDetail(program);
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.fitness_center,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '훈련 프로그램',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '2주',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '목표 거리',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.outline,
                              ),
                        ),
                        Text(
                          '${targetDistance}km',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '목표 시간',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.outline,
                              ),
                        ),
                        Text(
                          _formatTargetTime(int.tryParse(targetTime) ?? 0),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 12),
              Text(
                '생성일: ${_formatDate(createdAt)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 훈련 프로그램 상세 보기
  void _showTrainingProgramDetail(Map<String, dynamic> program) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              // 헤더
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.fitness_center,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '훈련 프로그램 상세',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),

              // 내용
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(16),
                  child: _buildTrainingProgramDetails(
                    Map<String, dynamic>.from(program),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 목표 시간 포맷팅
  String _formatTargetTime(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;

    if (hours > 0) {
      return '$hours시간 $minutes분';
    } else {
      return '$minutes분';
    }
  }

  // 날짜 포맷팅
  String _formatDate(DateTime date) {
    return '${date.year}년 ${date.month}월 ${date.day}일';
  }

  // 저장된 훈련 프로그램 가져오기
  Future<List<Map<String, dynamic>>> _fetchSavedTrainingPrograms() async {
    try {
      final currentUser = Supabase.instance.client.auth.currentUser;
      if (currentUser == null) {
        print('사용자가 로그인되지 않았습니다.');
        return [];
      }

      final response = await Supabase.instance.client
          .from('recommendation_programs')
          .select()
          .eq('user_id', currentUser.id)
          .order('created_at', ascending: false);

      return List<Map<String, dynamic>>.from(response);
    } catch (e) {
      print('훈련 프로그램 가져오기 실패: $e');
      return [];
    }
  }

  Widget _trainingCreation(BuildContext context) {
    // 활동 선택 화면이 활성화된 경우
    if (_showActivitySelection) {
      return _buildActivitySelectionScreen(context);
    }

    return FutureBuilder<bool>(
      future: _isAnyProviderLinked(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data != true) {
          return _linkRequired(context);
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 제목과 뒤로가기 버튼을 같은 줄에 배치 (훈련 프로그램과 동일한 구조)
              Padding(
                padding: const EdgeInsets.only(top: 16.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 뒤로가기 버튼 (왼쪽) - 크기 명시적 지정
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        onPressed: () {
                          setState(() {
                            _showTrainingCreation = false;
                          });
                        },
                        icon: const Icon(Icons.arrow_back),
                        style: IconButton.styleFrom(
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.surface,
                          foregroundColor: Theme.of(
                            context,
                          ).colorScheme.onSurface,
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    // 제목 (중앙)
                    Expanded(
                      child: Text(
                        '맞춤 훈련 생성',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    // 오른쪽 공간을 위한 투명한 아이콘 (제목 중앙 정렬을 위해)
                    const SizedBox(width: 48), // IconButton과 동일한 너비
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 활동 선택 카드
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
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '활동 선택',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '훈련 프로그램 생성에 사용할 활동들을 선택하세요',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () {
                              setState(() {
                                _showActivitySelection = true;
                              });
                            },
                            icon: const Icon(Icons.list, size: 18),
                            label: const Text('가져오기'),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.primary,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // 선택된 활동 표시
                      if (_selectedActivityIds.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              context,
                            ).colorScheme.primary.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withOpacity(0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle,
                                color: Theme.of(context).colorScheme.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${_selectedActivityIds.length}개의 활동이 선택되었습니다',
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.primary,
                                      ),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  setState(() {
                                    _selectedActivityIds.clear();
                                  });
                                },
                                child: const Text('선택 해제'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerHighest
                                .withOpacity(0.3),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant.withOpacity(0.3),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: Theme.of(context).colorScheme.outline,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '활동을 선택하지 않았습니다. "가져오기" 버튼을 눌러 활동을 선택해주세요.',
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.outline,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 목표 설정 카드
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
                      Text(
                        '목표 설정',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '목표 거리',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 8),
                                DropdownButtonFormField<double>(
                                  value: _selectedTargetDistance ?? 5.0,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  items:
                                      [
                                        1.0,
                                        2.0,
                                        3.0,
                                        4.0,
                                        5.0,
                                        6.0,
                                        7.0,
                                        8.0,
                                        9.0,
                                        10.0,
                                        12.0,
                                        15.0,
                                        18.0,
                                        21.0,
                                        25.0,
                                        30.0,
                                        35.0,
                                        42.2,
                                      ].map((distance) {
                                        return DropdownMenuItem(
                                          value: distance,
                                          child: Text(
                                            '${distance.toStringAsFixed(1)}km',
                                          ),
                                        );
                                      }).toList(),
                                  onChanged: (value) {
                                    if (value != null) {
                                      setState(() {
                                        _selectedTargetDistance = value;
                                      });
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '목표 시간',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: DropdownButtonFormField<int>(
                                        value: _selectedTargetTimeHours ?? 0,
                                        decoration: const InputDecoration(
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 6,
                                          ),
                                          isDense: true,
                                        ),
                                        items:
                                            List.generate(
                                              25,
                                              (index) => index,
                                            ).map((hour) {
                                              return DropdownMenuItem(
                                                value: hour,
                                                child: Text(
                                                  '$hour시간',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                        onChanged: (value) {
                                          if (value != null) {
                                            setState(() {
                                              _selectedTargetTimeHours = value;
                                            });
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: DropdownButtonFormField<int>(
                                        value: _selectedTargetTimeMinutes ?? 30,
                                        decoration: const InputDecoration(
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 6,
                                          ),
                                          isDense: true,
                                        ),
                                        items:
                                            List.generate(
                                              60,
                                              (index) => index,
                                            ).map((minute) {
                                              return DropdownMenuItem(
                                                value: minute,
                                                child: Text(
                                                  '$minute분',
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              );
                                            }).toList(),
                                        onChanged: (value) {
                                          if (value != null) {
                                            setState(() {
                                              _selectedTargetTimeMinutes =
                                                  value;
                                            });
                                          }
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 훈련 프로그램 요청 버튼
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _selectedActivityIds.isEmpty || _isAnalyzing
                      ? null
                      : _requestTrainingProgram,
                  icon: _isAnalyzing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.fitness_center),
                  label: Text(_isAnalyzing ? '훈련 프로그램 생성 중...' : '훈련 프로그램 생성'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                ),
              ),

              // 훈련 프로그램 결과
              if (_trainingProgramResult != null) ...[
                const SizedBox(height: 24),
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
                              Icons.fitness_center,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '훈련 프로그램',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: () {
                                setState(() {
                                  _trainingProgramResult = null;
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
                          child: Column(
                            children: [
                              SingleChildScrollView(
                                child: _buildTrainingProgramResult(
                                  _trainingProgramResult!,
                                ),
                              ),
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    // TODO: 훈련 프로그램 저장 기능 구현
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('훈련 프로그램이 저장되었습니다!'),
                                        backgroundColor: Colors.green,
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.save),
                                  label: const Text('훈련 프로그램 저장하기'),
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 16,
                                    ),
                                    backgroundColor: Theme.of(
                                      context,
                                    ).colorScheme.secondary,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _requestTrainingProgram() async {
    if (_selectedActivityIds.isEmpty) return;

    // 목표 값 검증
    if (_selectedTargetDistance == null || _selectedTargetDistance! <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('올바른 목표 거리를 선택해주세요')));
      return;
    }

    if (_selectedTargetTimeHours == null ||
        _selectedTargetTimeMinutes == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('목표 시간을 선택해주세요')));
      return;
    }

    final targetTimeSeconds =
        _selectedTargetTimeHours! * 3600 + _selectedTargetTimeMinutes! * 60;
    if (targetTimeSeconds <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('올바른 목표 시간을 선택해주세요')));
      return;
    }

    setState(() {
      _isAnalyzing = true;
    });

    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;

      final result = await Supabase.instance.client.functions.invoke(
        'analyze_running_data',
        body: {
          'activity_ids': _selectedActivityIds,
          'analysis_type': 'training_program',
          'target_distance': _selectedTargetDistance,
          'target_time': targetTimeSeconds,
        },
        headers: jwt != null ? {'Authorization': 'Bearer $jwt'} : null,
      );

      if (result.data != null && result.data['success'] == true) {
        setState(() {
          _trainingProgramResult = result.data;
        });

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('훈련 프로그램이 생성되었습니다!')));
      } else {
        throw Exception('훈련 프로그램 생성 실패');
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('훈련 프로그램 생성 실패: $e')));
    } finally {
      setState(() {
        _isAnalyzing = false;
      });
    }
  }

  int? _parseTimeInput(String input) {
    try {
      final parts = input.split(':');
      if (parts.length == 2) {
        final minutes = int.parse(parts[0]);
        final seconds = int.parse(parts[1]);
        return minutes * 60 + seconds;
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  String _fmtDateTime(DateTime dt) {
    return '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')} (${_getWeekday(dt.weekday)}) ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _getWeekday(int weekday) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return weekdays[weekday - 1];
  }

  Widget _profile(BuildContext context) {
    return const ProfileScreen();
  }

  // 훈련 프로그램 결과를 구조화된 UI로 표시
  Widget _buildTrainingProgramResult(Map<String, dynamic> result) {
    try {
      final responseText = result['result'] as String?;
      if (responseText == null) return const SizedBox.shrink();

      // 단계별 디버깅 정보 출력
      print('=== JSON 파싱 디버깅 시작 ===');
      print('원본 응답: $responseText');

      // JSON 파싱 시도 (정규식 기반)
      Map<String, dynamic>? parsedData;
      String jsonText = responseText; // 변수를 try 블록 밖으로 이동

      try {
        // 복잡한 정규식 대신 간단한 문자열 처리로 JSON 추출

        // ```json으로 시작하면 제거
        if (jsonText.startsWith('```json')) {
          jsonText = jsonText.substring(7);
        }
        // ```으로 시작하면 제거 (라벨 없는 경우)
        else if (jsonText.startsWith('```')) {
          jsonText = jsonText.substring(3);
        }

        // 끝의 ``` 제거
        if (jsonText.endsWith('```')) {
          jsonText = jsonText.substring(0, jsonText.length - 3);
        }

        // 앞뒤 공백 제거
        jsonText = jsonText.trim();

        // 디버깅: 정리된 텍스트 출력 (처음 500자로 증가)
        final previewText = jsonText.length > 500
            ? '${jsonText.substring(0, 500)}...'
            : jsonText;
        print('정리된 JSON 텍스트 (미리보기): $previewText');

        // 추가 디버깅: 전체 텍스트 길이와 마지막 부분 확인
        print('전체 텍스트 길이: ${jsonText.length}');
        if (jsonText.length > 100) {
          print('마지막 100자: ${jsonText.substring(jsonText.length - 100)}');
        }

        // JSON 파싱 시도
        parsedData = jsonDecode(jsonText) as Map<String, dynamic>;
        print('JSON 파싱 성공!');

        // 파싱 성공 시 구조화된 UI 반환
        return _buildStructuredTrainingProgram(parsedData);
      } catch (parseError) {
        print('JSON 파싱 실패: $parseError');
        print('정리된 텍스트 길이: ${jsonText.length}');
        print(
          '정리된 텍스트 (처음 100자): ${jsonText.length > 100 ? jsonText.substring(0, 100) : jsonText}',
        );

        // JSON 자동 복구 시도
        try {
          print('JSON 자동 복구 시도 중...');
          final repairedJson = _repairJson(jsonText);
          print('JSON 복구 완료, 길이: ${repairedJson.length}');

          // 복구된 JSON으로 다시 파싱 시도
          parsedData = jsonDecode(repairedJson) as Map<String, dynamic>;
          print('복구된 JSON 파싱 성공!');

          return _buildStructuredTrainingProgram(parsedData);
        } catch (repairError) {
          print('JSON 복구 실패: $repairError');

          // 복구도 실패하면 사용자 친화적인 에러 메시지 표시
          return _buildErrorResult(responseText);
        }
      }
    } catch (e) {
      print('전체 처리 실패: $e');
      return _buildErrorResult(result['result']?.toString() ?? '오류가 발생했습니다.');
    }
  }

  // JSON 파싱 실패 시에도 읽기 쉽게 표시하는 위젯
  Widget _buildFormattedTextResult(String text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'AI 응답 (JSON 파싱 실패)',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest.withOpacity(0.3),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AI가 생성한 훈련 프로그램:',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(text, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              Text(
                '참고: JSON 파싱에 실패하여 원본 텍스트로 표시됩니다.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 구조화된 훈련 프로그램 UI 표시
  Widget _buildStructuredTrainingProgram(Map<String, dynamic> data) {
    try {
      // 타입 안전성을 위한 데이터 검증
      final currentLevel = data['current_level']?.toString() ?? 'unknown';
      final strengths = data['strengths'] as List<dynamic>? ?? [];
      final improvementAreas =
          data['improvement_areas'] as List<dynamic>? ?? [];
      final goalFeasibility = data['goal_feasibility']?.toString() ?? 'unknown';
      final trainingProgram =
          data['training_program'] as Map<String, dynamic>? ?? {};

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AI 훈련 프로그램',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 16),

          // 현재 레벨
          _buildInfoCard('현재 레벨', currentLevel),
          const SizedBox(height: 8),

          // 강점
          if (strengths.isNotEmpty)
            _buildInfoCard('강점', strengths.join(', '))
          else
            _buildInfoCard('강점', '아직 파악되지 않음'),
          const SizedBox(height: 8),

          // 개선 영역
          if (improvementAreas.isNotEmpty)
            _buildInfoCard('개선 영역', improvementAreas.join(', '))
          else
            _buildInfoCard('개선 영역', '아직 파악되지 않음'),
          const SizedBox(height: 8),

          // 목표 달성 가능성
          _buildInfoCard('목표 달성 가능성', goalFeasibility),
          const SizedBox(height: 16),

          // 훈련 프로그램
          if (trainingProgram.isNotEmpty)
            _buildTrainingProgramDetails(trainingProgram)
          else
            _buildInfoCard('훈련 프로그램', '훈련 프로그램 정보가 없습니다.'),
        ],
      );
    } catch (e) {
      print('구조화된 UI 생성 실패: $e');
      return _buildErrorResult('UI 생성 중 오류가 발생했습니다: $e');
    }
  }

  // 정보 카드 위젯
  Widget _buildInfoCard(String title, String content) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withOpacity(0.3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(content, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }

  // 훈련 프로그램 상세 정보
  Widget _buildTrainingProgramDetails(Map<String, dynamic> program) {
    final weeks = program.keys.where((key) => key.startsWith('week')).toList();

    // 주차별로 정렬 (week1, week2 순서)
    weeks.sort((a, b) {
      final aNum = int.tryParse(a.replaceAll('week', '')) ?? 0;
      final bNum = int.tryParse(b.replaceAll('week', '')) ?? 0;
      return aNum.compareTo(bNum);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '훈련 프로그램 (${weeks.length}주)',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),

        ...weeks.map((weekKey) {
          final weekData = program[weekKey] as Map<String, dynamic>? ?? {};
          final focus = weekData['focus']?.toString() ?? '목표 없음';
          final sessions = weekData['sessions'] as List<dynamic>? ?? [];

          // 주차 번호 추출 (week1 -> 1주차)
          final weekNumber = weekKey.replaceAll('week', '');

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  '$weekNumber주차',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text('목표: $focus', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),

              ...sessions.map((session) {
                final sessionData = session as Map<String, dynamic>? ?? {};
                final day = sessionData['day']?.toString() ?? '요일 없음';
                final type = sessionData['type']?.toString() ?? '유형 없음';
                final distance = sessionData['distance']?.toString() ?? '0';
                final duration = sessionData['duration']?.toString() ?? '0분';
                final intensity = sessionData['intensity']?.toString() ?? 'low';
                final targetPace =
                    sessionData['target_pace']?.toString() ?? 'N/A';
                final heartRateZone =
                    sessionData['heart_rate_zone']?.toString() ?? 'N/A';
                final description =
                    sessionData['description']?.toString() ?? '설명 없음';

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Theme.of(
                        context,
                      ).colorScheme.outlineVariant.withOpacity(0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              day,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _getIntensityColor(intensity),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              type,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // 상세 정보 행
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '거리: ${distance}km',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                Text(
                                  '시간: $duration',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '목표 페이스: $targetPace',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                Text(
                                  '심박수 구간: $heartRateZone',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 8),
                      Text(
                        description,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                );
              }),

              if (weekKey != weeks.last)
                const Divider(height: 24, thickness: 1),
            ],
          );
        }),
      ],
    );
  }

  // 강도에 따른 색상 반환
  Color _getIntensityColor(String intensity) {
    switch (intensity.toLowerCase()) {
      case 'low':
        return Colors.green;
      case 'medium':
        return Colors.orange;
      case 'high':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  // JSON 자동 복구 로직
  String _repairJson(String jsonText) {
    print('JSON 복구 시작: 원본 길이 ${jsonText.length}');

    // 1. 불완전한 줄 제거 (마지막 줄이 완성되지 않은 경우)
    final lines = jsonText.split('\n');
    List<String> cleanLines = [];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();

      // 빈 줄은 건너뛰기
      if (line.isEmpty) {
        cleanLines.add('');
        continue;
      }

      // 완성되지 않은 줄 감지 및 제거 (더 관대하게)
      if (_isIncompleteLine(line)) {
        print('불완전한 줄 감지 (${i + 1}번째): $line');
        // 이 줄은 건너뛰고 계속 진행 (break 제거)
        continue;
      }

      cleanLines.add(lines[i]);
    }

    // 2. 정리된 텍스트 생성
    final cleanedText = cleanLines.join('\n');
    print('정리된 텍스트 길이: ${cleanedText.length}');

    // 3. JSON 구조 검증 및 복구 (안전장치 추가)
    String repairedText = cleanedText;

    // 불완전한 객체/배열 닫기
    final openBraces = '{'.allMatches(cleanedText).length;
    final closeBraces = '}'.allMatches(cleanedText).length;
    final openBrackets = '['.allMatches(cleanedText).length;
    final closeBrackets = ']'.allMatches(cleanedText).length;

    print('브레이스 개수: {=$openBraces, }=$closeBraces');
    print('브래킷 개수: [=$openBrackets, ]=$closeBrackets');

    // 부족한 닫는 괄호 추가 (안전장치: 최대 10개까지만)
    int addedBraces = 0;
    int addedBrackets = 0;

    while (openBraces > closeBraces && addedBraces < 10) {
      repairedText += '\n}';
      addedBraces++;
      print('닫는 중괄호 추가 ($addedBraces/10)');
    }

    while (openBrackets > closeBrackets && addedBrackets < 10) {
      repairedText += '\n]';
      addedBrackets++;
      print('닫는 대괄호 추가 ($addedBrackets/10)');
    }

    // 4. 불완전한 문자열 필드 복구 (강화된 로직)
    repairedText = _repairIncompleteStrings(repairedText);

    // 5. 새로운 복구 로직: 중간에 잘린 JSON 복구
    repairedText = _repairTruncatedJson(repairedText);

    print('복구 완료: 최종 길이 ${repairedText.length}');
    return repairedText;
  }

  // 중간에 잘린 JSON 복구 (새로운 로직)
  String _repairTruncatedJson(String text) {
    print('잘린 JSON 복구 시작...');

    // 마지막 줄에서 불완전한 필드 찾기
    final lines = text.split('\n');
    if (lines.isEmpty) return text;

    String lastLine = lines.last.trim();
    print('마지막 줄: $lastLine');

    // 불완전한 문자열 필드 복구
    if (lastLine.contains('"') && !lastLine.endsWith('"')) {
      // 따옴표가 열린 상태로 끝나는 경우
      if (lastLine.contains('": "') && !lastLine.endsWith('"')) {
        // 값이 시작되었지만 끝나지 않은 경우
        final colonIndex = lastLine.lastIndexOf('": "');
        if (colonIndex != -1) {
          // 불완전한 값을 제거하고 기본값으로 대체
          final beforeColon = lastLine.substring(0, colonIndex + 3);
          lastLine = '$beforeColon"incomplete"';
          print('불완전한 문자열 필드 복구: $lastLine');
        }
      }
    }

    // 불완전한 객체나 배열 복구
    if (lastLine.endsWith(',')) {
      // 콤마로 끝나는 경우 제거
      lastLine = lastLine.substring(0, lastLine.length - 1);
      print('끝의 콤마 제거: $lastLine');
    }

    // 수정된 마지막 줄로 교체
    lines[lines.length - 1] = lastLine;

    return lines.join('\n');
  }

  // 불완전한 줄인지 확인 (더 관대하게)
  bool _isIncompleteLine(String line) {
    // 빈 줄은 정상
    if (line.isEmpty) return false;

    // 따옴표가 열린 상태로 끝나는지 확인 (더 정확하게)
    if (line.contains('"')) {
      // 이스케이프된 따옴표를 고려한 실제 따옴표 개수 계산
      int actualQuotes = 0;
      bool inEscape = false;

      for (int i = 0; i < line.length; i++) {
        if (line[i] == '\\') {
          inEscape = !inEscape;
        } else if (line[i] == '"' && !inEscape) {
          actualQuotes++;
        } else {
          inEscape = false;
        }
      }

      // 홀수면 따옴표가 열린 상태
      if (actualQuotes % 2 == 1) {
        return true;
      }
    }

    // 콤마로 끝나는 줄은 정상 (다음 필드가 올 예정)
    if (line.endsWith(',')) {
      return false;
    }

    // 중괄호나 대괄호로 끝나는 줄은 정상
    if (line.endsWith('{') ||
        line.endsWith('[') ||
        line.endsWith('}') ||
        line.endsWith(']')) {
      return false;
    }

    // 숫자나 불린 값으로 끝나는 줄은 정상
    if (RegExp(r'[0-9a-zA-Z]$').hasMatch(line)) {
      return false;
    }

    // 기본적으로는 정상으로 간주 (더 관대하게)
    return false;
  }

  // 불완전한 문자열 필드 복구
  String _repairIncompleteStrings(String text) {
    // 따옴표가 열린 상태로 끝나는 줄 찾기
    final lines = text.split('\n');
    List<String> repairedLines = [];

    for (int i = 0; i < lines.length; i++) {
      String line = lines[i];

      // 따옴표가 열린 상태로 끝나는지 확인
      if (line.contains('"') && !line.endsWith('"') && !line.endsWith('\\"')) {
        final quoteCount = '"'.allMatches(line).length;
        if (quoteCount % 2 == 1) {
          // 따옴표가 열린 상태면 닫기
          line += '"';
          print('${i + 1}번째 줄: 따옴표 닫기 추가');
        }
      }

      repairedLines.add(line);
    }

    return repairedLines.join('\n');
  }

  // 사용자 친화적인 에러 메시지 표시
  Widget _buildErrorResult(String text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'AI 응답 (훈련 프로그램 생성 실패)',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.error,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest.withOpacity(0.3),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'AI가 생성한 훈련 프로그램:',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(text, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              Text(
                '참고: 훈련 프로그램 생성에 실패하여 원본 텍스트로 표시됩니다. 다시 시도해주세요.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // 소스 이름 변환
  String _getSourceName(String source) {
    switch (source.toLowerCase()) {
      case 'strava':
        return 'Strava';
      case 'apple_health':
        return 'Apple Health';
      case 'samsung_health':
        return 'Samsung Health';
      case 'garmin':
        return 'Garmin';
      default:
        return source;
    }
  }

  // 활동 선택 화면
  Widget _buildActivitySelectionScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('활동 선택'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            setState(() {
              // 뒤로가기 시 선택된 활동들을 모두 취소
              _selectedActivityIds.clear();
              _showActivitySelection = false;
            });
          },
        ),
        actions: [
          // 취소 버튼
          TextButton(
            onPressed: () {
              setState(() {
                // 취소 시 선택된 활동들을 모두 취소
                _selectedActivityIds.clear();
                _showActivitySelection = false;
              });
            },
            child: const Text(
              '취소',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          // 확인 버튼 (활동이 선택된 경우에만 활성화)
          if (_selectedActivityIds.isNotEmpty)
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _showActivitySelection = false;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '${_selectedActivityIds.length}개의 활동이 선택되었습니다',
                    ),
                    backgroundColor: Theme.of(context).colorScheme.primary,
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Theme.of(context).colorScheme.primary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
              child: const Text(
                '확인',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _fetchActivities(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final activities = snapshot.data ?? [];
          if (activities.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.fitness_center_outlined,
                    size: 64,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '동기화된 활동이 없습니다',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '먼저 활동을 동기화해주세요',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ],
              ),
            );
          }

          return Column(
            children: [
              // 최대 3개 선택 버튼
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: activities.isNotEmpty
                            ? () {
                                setState(() {
                                  // 최대 3개까지 자동 선택 (최신 순)
                                  _selectedActivityIds.clear();
                                  final maxSelection =
                                      3; // 나중에 모델 변경 시 이 값만 수정하면 됨
                                  final count = activities.length < maxSelection
                                      ? activities.length
                                      : maxSelection;

                                  for (int i = 0; i < count; i++) {
                                    _selectedActivityIds.add(
                                      activities[i]['id'],
                                    );
                                  }
                                });

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      '최대 ${_selectedActivityIds.length}개의 활동이 선택되었습니다',
                                    ),
                                    backgroundColor: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                                );
                              }
                            : null,
                        icon: const Icon(Icons.select_all),
                        label: const Text('최대 3개 선택'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    // 선택 개수 표시
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Theme.of(
                            context,
                          ).colorScheme.primary.withOpacity(0.3),
                        ),
                      ),
                      child: Text(
                        '${_selectedActivityIds.length}/3 선택됨',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 활동 목록
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: activities.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final activity = activities[index];
                    final isSelected = _selectedActivityIds.contains(
                      activity['id'],
                    );

                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isSelected
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            if (isSelected) {
                              _selectedActivityIds.remove(activity['id']);
                            } else {
                              _selectedActivityIds.add(activity['id']);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              // 체크박스
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isSelected
                                      ? Theme.of(context).colorScheme.primary
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: isSelected
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context).colorScheme.outline,
                                    width: 2,
                                  ),
                                ),
                                child: isSelected
                                    ? const Icon(
                                        Icons.check,
                                        color: Colors.white,
                                        size: 16,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 16),

                              // 활동 정보
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // 첫 번째 줄: 날짜와 소스
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _fmtDateTime(
                                              DateTime.parse(
                                                activity['start_at'],
                                              ),
                                            ),
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.outline,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                        ),
                                        // 소스 정보 (나중에 아이콘으로 대체 예정)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary
                                                .withOpacity(0.1),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withOpacity(0.3),
                                            ),
                                          ),
                                          child: Text(
                                            _getSourceName(
                                              activity['source'] ?? 'strava',
                                            ),
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 10,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    // 두 번째 줄: 거리, 시간 (좌측)과 페이스 (우측)
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${_fmtDistance(activity['distance_m'])} · ${_fmtDuration(activity['moving_time_s'])}',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                        ),
                                        // 페이스를 소스 밑에 우측 정렬
                                        Text(
                                          _fmtPace(
                                            activity['avg_pace_s_per_km'],
                                          ),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium
                                              ?.copyWith(
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.secondary,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      _records(context),
      _showTrainingCreation ? _trainingCreation(context) : _training(),
      _profile(context),
    ];
    return Scaffold(
      body: SafeArea(child: pages[_index]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          setState(() {
            _index = i;
            // 훈련 탭을 선택할 때는 항상 훈련 프로그램 목록을 보여줌
            if (i == 1) {
              _showTrainingCreation = false;
            }
          });
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.show_chart), label: '기록'),
          NavigationDestination(icon: Icon(Icons.fitness_center), label: '훈련'),
          NavigationDestination(icon: Icon(Icons.person), label: '프로필'),
        ],
      ),
    );
  }
}
