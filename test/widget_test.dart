import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:running_app/main.dart';

void main() {
  testWidgets('스플래시에서 로그인 화면으로 전환된다', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    // 초기 상태: 스플래시 화면이 보인다
    expect(find.text('Running App'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // 2초 타이머가 만료될 때까지 대기
    await tester.pump(const Duration(seconds: 2));
    // 네비게이션 스케줄 후 한 프레임 렌더링
    await tester.pump();
    // 기본 MaterialPageRoute 전환 애니메이션 완료 대기
    await tester.pump(const Duration(milliseconds: 300));

    // 이제 로그인 화면이 보여야 한다
    expect(find.text('로그인'), findsWidgets); // AppBar + Button
    expect(find.widgetWithText(ElevatedButton, '로그인'), findsOneWidget);
  });

  testWidgets('로그인 화면에서 회원가입 화면으로 이동한다', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 로그인 화면에서 '회원가입' 버튼 탭
    await tester.tap(find.widgetWithText(TextButton, '회원가입'));
    await tester.pumpAndSettle();

    // 회원가입 화면 검증
    expect(find.text('회원가입'), findsWidgets);
    expect(find.widgetWithText(ElevatedButton, '회원가입'), findsOneWidget);
  });
}
