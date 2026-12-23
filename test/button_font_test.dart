import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myglo/src/core/theme/app_theme.dart';

/// A button's `textStyle` replaces the theme's instead of merging with it, so
/// one that doesn't name the font family falls back to SF Pro / Roboto.
void main() {
  test('every button style in the app names the app font', () {
    final missing = <String>[];
    var checked = 0;
    final files = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final button in RegExp(r'\b(styleFrom|ButtonStyle)\(').allMatches(source)) {
        final style = _call(source, button.end - 1);
        final textStyle = RegExp(r'\btextStyle:\s*').firstMatch(style);
        if (textStyle == null) continue; // Keeps the theme's style, and its font.
        checked++;
        if (!_namesFont(source, style.substring(textStyle.end))) {
          final line = '\n'.allMatches(source.substring(0, button.start)).length + 1;
          missing.add('${file.path}:$line');
        }
      }
    }
    expect(checked, greaterThan(60), reason: 'the scan should be finding the app’s buttons');
    expect(missing, isEmpty, reason: 'add `fontFamily: AppTheme.fontFamily` to these button text styles');
  });

  testWidgets('buttons that keep the theme’s text style use the app font', (tester) async {
    void onPressed() {}
    final buttons = <String, Widget>{
      'Elevated': ElevatedButton(onPressed: onPressed, child: const Text('Elevated')),
      'Filled': FilledButton(onPressed: onPressed, child: const Text('Filled')),
      'Outlined': OutlinedButton(onPressed: onPressed, child: const Text('Outlined')),
      'Text': TextButton(onPressed: onPressed, child: const Text('Text')),
      'Chip': ActionChip(
        onPressed: onPressed,
        label: const Text('Chip'),
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    };
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: Scaffold(body: Column(children: [...buttons.values]))),
    );
    for (final label in buttons.keys) {
      final style = tester.renderObject<RenderParagraph>(find.text(label)).text.style!;
      expect(style.fontFamily, AppTheme.fontFamily, reason: label);
    }
  });
}

/// The bracketed arguments of the call whose `(` is at [open].
String _call(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')' && --depth == 0) return source.substring(open, i + 1);
  }
  return source.substring(open);
}

/// Whether the text style starting [value] sets the font, either in place or
/// in the variable it names.
bool _namesFont(String source, String value) {
  final inline = RegExp(r'^(const )?TextStyle\(').firstMatch(value);
  if (inline != null) return _call(value, inline.end - 1).contains('fontFamily:');
  final name = RegExp(r'^\w+').stringMatch(value);
  final declaration = RegExp('\\b$name = (const )?TextStyle\\(').firstMatch(source);
  return declaration != null && _call(source, declaration.end - 1).contains('fontFamily:');
}
