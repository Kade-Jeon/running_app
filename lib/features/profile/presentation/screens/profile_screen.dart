import 'package:flutter/material.dart';
import 'package:running_app/core/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final user = Supabase.instance.client.auth.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('프로필')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: cs.primaryContainer,
                        foregroundColor: cs.onPrimaryContainer,
                        child: const Icon(Icons.person),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.email ?? '-',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            FutureBuilder<List<dynamic>>(
                              future: Supabase.instance.client
                                  .rpc('get_provider_links')
                                  .select(),
                              builder: (context, snap) {
                                if (!snap.hasData)
                                  return const Text('연동 조회 중...');
                                final list = snap.data ?? const [];
                                if (list.isEmpty)
                                  return const Text('연동된 서비스 없음');
                                final providers = list
                                    .map(
                                      (e) => (e as Map)['provider'] as String,
                                    )
                                    .toSet()
                                    .join(', ');
                                return Text('연동: $providers');
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.dark_mode),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('야간 모드')),
                      ValueListenableBuilder<ThemeMode>(
                        valueListenable: AppTheme.mode,
                        builder: (_, mode, __) {
                          return SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(
                                value: ThemeMode.light,
                                label: Text('라이트'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.system,
                                label: Text('시스템'),
                              ),
                              ButtonSegment(
                                value: ThemeMode.dark,
                                label: Text('다크'),
                              ),
                            ],
                            selected: {mode},
                            onSelectionChanged: (s) =>
                                AppTheme.mode.value = s.first,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Supabase.instance.client.auth.signOut();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('로그아웃 완료')));
                    Navigator.of(context).popUntil((r) => r.isFirst);
                  },
                  icon: const Icon(Icons.logout),
                  label: const Text('로그아웃'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
