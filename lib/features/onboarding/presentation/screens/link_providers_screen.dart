import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class LinkProvidersScreen extends StatefulWidget {
  const LinkProvidersScreen({super.key});

  @override
  State<LinkProvidersScreen> createState() => _LinkProvidersScreenState();
}

class _LinkProvidersScreenState extends State<LinkProvidersScreen> {
  final AppLinks _appLinks = AppLinks();
  bool _listening = false;

  Future<void> _linkStrava() async {
    const redirectUri = 'runningapp://oauth/strava';
    // 최초 한 번만 링크 수신 리스너 등록
    if (!_listening) {
      _listening = true;
      _appLinks.uriLinkStream.listen((uri) {
        if (!mounted) return;
        if (uri.scheme == 'runningapp' &&
            uri.host == 'oauth' &&
            uri.path == '/strava') {
          final code = uri.queryParameters['code'];
          if (code != null && code.isNotEmpty) {
            _exchangeStravaCode(code, redirectUri);
          }
        }
      }, onError: (_) {});
    }
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      final headers = jwt != null
          ? {'Authorization': 'Bearer $jwt'}
          : <String, String>{};
      final res = await Supabase.instance.client.functions.invoke(
        'strava_authorize',
        body: {'redirect_uri': redirectUri, 'state': 'runningapp'},
        headers: headers,
      );
      final data = res.data as Map<String, dynamic>;
      final url = data['authorize_url'] as String?;
      if (url == null || url.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Strava 인증 URL 생성 실패')));
        return;
      }
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Strava 연동 시작 실패: $e')));
    }
  }

  Future<void> _exchangeStravaCode(String code, String redirectUri) async {
    try {
      final session = Supabase.instance.client.auth.currentSession;
      final jwt = session?.accessToken;
      if (jwt == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('로그인 세션이 만료되었습니다. 다시 로그인해 주세요.')),
        );
        return;
      }
      final res = await Supabase.instance.client.functions.invoke(
        'strava_token_exchange',
        body: {'code': code, 'redirect_uri': redirectUri},
        headers: {'Authorization': 'Bearer $jwt'},
      );
      if (!mounted) return;
      if (res.data is Map && (res.data as Map)['ok'] == true) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Strava 연동 완료')));
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('토큰 교환 실패: ${res.data}')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('토큰 교환 실패: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('서비스 연동')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('연동할 서비스를 선택하세요.'),
              const SizedBox(height: 16),
              Wrap(
                runSpacing: 12,
                spacing: 12,
                children: [
                  _ProviderButton(
                    label: 'Strava',
                    color: cs.primary,
                    onPressed: _linkStrava,
                  ),
                  _ProviderButton(
                    label: 'Apple 건강',
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Apple 건강은 준비 중입니다.')),
                      );
                    },
                  ),
                  _ProviderButton(
                    label: 'Samsung Health',
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Samsung Health는 준비 중입니다.'),
                        ),
                      );
                    },
                  ),
                  _ProviderButton(
                    label: 'Garmin',
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Garmin은 준비 중입니다.')),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProviderButton extends StatelessWidget {
  const _ProviderButton({required this.label, this.onPressed, this.color});

  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      height: 44,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: color != null ? Colors.white : null,
        ),
        child: Text(label),
      ),
    );
  }
}
