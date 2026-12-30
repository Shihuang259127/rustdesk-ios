import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart' show MyTheme;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'Chinese iOS keeps system weights and Chinese fallbacks across route and IME changes',
      (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final editor = TextEditingController(text: '123 456 789');
    addTearDown(editor.dispose);
    const label = '远程桌面 Windows 123';
    for (final theme in [MyTheme.lightTheme, MyTheme.darkTheme]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(children: [
            const Text(label, style: TextStyle(fontWeight: FontWeight.w600)),
            TextField(controller: editor),
            const Icon(Icons.settings),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      final context = tester.element(find.text(label));
      final nav = Navigator.of(context);
      await tester.showKeyboard(find.byType(TextField));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
      nav.pop();
      await tester.pumpAndSettle();
      final text = tester.widget<RichText>(find.descendant(
          of: find.text(label), matching: find.byType(RichText)));
      expect(text.text.style?.fontWeight, FontWeight.w600);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      for (final style in [text.text.style!, field.style]) {
        expect(style.fontFamily, startsWith('CupertinoSystem'));
        expect(style.fontFamilyFallback,
            const ['PingFang SC', 'PingFang TC', 'NotoSansSC']);
      }
      expect(field.controller.text, '123 456 789');
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
