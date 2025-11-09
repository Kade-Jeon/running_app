import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:running_app/features/onboarding/presentation/screens/splash_screen.dart';
import 'package:running_app/core/theme/app_theme.dart';

// 앱 기본 색상(토스 블루 유사 톤)
const Color _tossBlue = Color(0xFF0064FF);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    anonKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final ColorScheme lightScheme = ColorScheme.fromSeed(
      seedColor: _tossBlue,
      brightness: Brightness.light,
    );
    final ColorScheme darkScheme = ColorScheme.fromSeed(
      seedColor: _tossBlue,
      brightness: Brightness.dark,
    );

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.mode,
      builder: (_, mode, __) {
        return MaterialApp(
          title: 'Running App',
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightScheme,
            appBarTheme: AppBarTheme(backgroundColor: lightScheme.surface),
            scaffoldBackgroundColor: lightScheme.surface,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkScheme,
            appBarTheme: AppBarTheme(backgroundColor: darkScheme.surface),
            scaffoldBackgroundColor: darkScheme.surface,
          ),
          themeMode: mode,
          home: const SplashScreen(),
        );
      },
    );
  }
}
