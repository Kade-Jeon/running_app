import 'package:flutter/material.dart';

/// 앱 전역 테마 모드 제어를 위한 간단한 ValueNotifier
/// - 영속 저장은 추후 필요 시 SharedPreferences로 확장
class AppTheme {
  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );
}
