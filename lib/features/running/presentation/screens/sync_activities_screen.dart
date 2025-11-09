import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum SyncMode { range, weeks }

class SyncActivitiesScreen extends StatefulWidget {
  const SyncActivitiesScreen({super.key});

  @override
  State<SyncActivitiesScreen> createState() => _SyncActivitiesScreenState();
}

class _SyncActivitiesScreenState extends State<SyncActivitiesScreen> {
  SyncMode _mode = SyncMode.weeks;
  DateTime? _start;
  DateTime? _end;
  int _weeks = 4;
  bool _loading = false;

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final res = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _start != null && _end != null
          ? DateTimeRange(start: _start!, end: _end!)
          : null,
    );
    if (res != null) {
      setState(() {
        _start = DateTime(res.start.year, res.start.month, res.start.day);
        _end = DateTime(res.end.year, res.end.month, res.end.day, 23, 59, 59);
      });
    }
  }

  Future<void> _sync() async {
    setState(() => _loading = true);
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      final headers = jwt != null
          ? {'Authorization': 'Bearer $jwt'}
          : <String, String>{};
      final body = _mode == SyncMode.range
          ? {
              'mode': 'range',
              'start': _start?.toIso8601String(),
              'end': _end?.toIso8601String(),
            }
          : {'mode': 'weeks', 'weeks': _weeks};
      final res = await Supabase.instance.client.functions.invoke(
        'strava_sync_activities',
        body: body,
        headers: headers,
      );
      if (!mounted) return;
      final data = res.data;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '동기화 완료: ${data is Map && data['imported'] != null ? data['imported'] : '성공'}',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('동기화 실패: $e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('러닝 데이터 동기화')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<SyncMode>(
                segments: const [
                  ButtonSegment(value: SyncMode.weeks, label: Text('최근 N주')),
                  ButtonSegment(value: SyncMode.range, label: Text('기간 지정')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: 16),
              if (_mode == SyncMode.weeks) ...[
                Row(
                  children: [
                    const Text('주 수'),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Slider(
                        value: _weeks.toDouble(),
                        min: 1,
                        max: 12,
                        divisions: 11,
                        label: '$_weeks 주',
                        onChanged: (v) => setState(() => _weeks = v.toInt()),
                      ),
                    ),
                    Text('$_weeks주'),
                  ],
                ),
              ] else ...[
                Text(
                  _start == null || _end == null
                      ? '기간을 선택해 주세요'
                      : '${_start!.toString().split(' ').first} ~ ${_end!.toString().split(' ').first}',
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _pickRange,
                  child: const Text('기간 선택'),
                ),
              ],
              const Spacer(),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _loading
                      ? null
                      : () {
                          if (_mode == SyncMode.range &&
                              (_start == null || _end == null)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('기간을 선택해 주세요')),
                            );
                            return;
                          }
                          _sync();
                        },
                  child: _loading
                      ? const CircularProgressIndicator.adaptive()
                      : const Text('동기화 시작'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
