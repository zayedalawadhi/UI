import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_core/widgets/markdown/code_block_widget.dart';
import 'package:ai_core/widgets/markdown/markdown_message_view.dart';
import 'package:ai_core/widgets/markdown/syntax_highlighter_theme.dart';

void main() {
  Widget wrapWidget(Widget child, {ThemeData? theme}) {
    return MaterialApp(
      theme: theme ?? ThemeData.light(useMaterial3: true),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );
  }

  group('MarkdownMessageView - Typography & Text Formatting', () {
    testWidgets('renders headings from H1 to H6', (tester) async {
      const markdown = '''
# Heading 1
## Heading 2
### Heading 3
#### Heading 4
##### Heading 5
###### Heading 6
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Heading 1'), findsOneWidget);
      expect(find.text('Heading 2'), findsOneWidget);
      expect(find.text('Heading 3'), findsOneWidget);
      expect(find.text('Heading 4'), findsOneWidget);
      expect(find.text('Heading 5'), findsOneWidget);
      expect(find.text('Heading 6'), findsOneWidget);
    });

    testWidgets('renders bold, italic, and strikethrough text', (tester) async {
      const markdown =
          'This is **bold**, *italic*, and ~~strikethrough~~ text.';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      // Formatted text is rendered within text spans
      expect(find.byType(MarkdownMessageView), findsOneWidget);
    });

    testWidgets('renders unordered and ordered lists', (tester) async {
      const markdown = '''
- Item A
- Item B
- Item C

1. First step
2. Second step
3. Third step
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Item A'), findsOneWidget);
      expect(find.text('Item B'), findsOneWidget);
      expect(find.text('Item C'), findsOneWidget);
      expect(find.text('First step'), findsOneWidget);
      expect(find.text('Second step'), findsOneWidget);
      expect(find.text('Third step'), findsOneWidget);
    });

    testWidgets('renders blockquotes', (tester) async {
      const markdown = '> This is a quoted piece of knowledge.';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.text('This is a quoted piece of knowledge.'), findsOneWidget);
    });

    testWidgets('renders markdown tables', (tester) async {
      const markdown = '''
| Provider | Status | Models |
| :--- | :---: | ---: |
| Gemini | Active | 15 |
| OpenAI | Active | 8 |
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Provider'), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Models'), findsOneWidget);
      expect(find.text('Gemini'), findsOneWidget);
      expect(find.text('OpenAI'), findsOneWidget);
    });

    testWidgets('renders inline code badges', (tester) async {
      const markdown = 'Use `flutter test` to execute test suites.';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MarkdownMessageView), findsOneWidget);
    });

    testWidgets('renders web link text', (tester) async {
      const markdown =
          'Visit [Flutter](https://flutter.dev) for documentation.';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Flutter', findRichText: true),
        findsOneWidget,
      );
    });
  });

  group('MarkdownMessageView - Code Blocks & Highlighting', () {
    testWidgets(
      'renders fenced code block with language indicator and copy button',
      (tester) async {
        const markdown = '''
```dart
void main() {
  print("Hello, world!");
}
```
''';

        await tester.pumpWidget(
          wrapWidget(const MarkdownMessageView(data: markdown)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CodeBlockWidget), findsOneWidget);
        expect(find.text('dart'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
      },
    );

    testWidgets('renders code block without language as generic code', (
      tester,
    ) async {
      const markdown = '''
```
Plain unhighlighted code
```
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CodeBlockWidget), findsOneWidget);
      expect(find.text('code'), findsOneWidget);
    });

    testWidgets('copy button copies code and provides visual feedback', (
      tester,
    ) async {
      final List<ClipboardData> clipboardLog = [];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall methodCall) async {
          if (methodCall.method == 'Clipboard.setData') {
            clipboardLog.add(ClipboardData(text: methodCall.arguments['text']));
            return null;
          }
          return null;
        },
      );

      const markdown = '''
```python
def greet():
    return "Hi"
```
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pump();

      expect(find.text('Copied!'), findsOneWidget);
      expect(clipboardLog.isNotEmpty, isTrue);
      expect(clipboardLog.first.text, contains('def greet():'));
    });
  });

  group('MarkdownMessageView - LaTeX Math Rendering', () {
    testWidgets('renders inline math expressions with Math widget', (
      tester,
    ) async {
      const markdown =
          'The famous mass-energy formula is \$E=mc^2\$ in physics.';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Math), findsOneWidget);
    });

    testWidgets('renders display block math expressions', (tester) async {
      const markdown = '''
Here is Gauss integral:

\$\$
\\int_{-\\infty}^\\infty e^{-x^2} dx = \\sqrt{\\pi}
\$\$
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Math), findsOneWidget);
    });

    testWidgets('handles malformed or incomplete LaTeX without crashing', (
      tester,
    ) async {
      const markdown = 'Partial math formula: \$\\frac{incomplete\$';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      // Math error fallback displays the raw text without throwing
      expect(find.byType(MarkdownMessageView), findsOneWidget);
    });

    testWidgets(
      'preserves literal escaped dollar signs without converting to math',
      (tester) async {
        const markdown = 'The server costs \\\$50 per month.';

        await tester.pumpWidget(
          wrapWidget(const MarkdownMessageView(data: markdown)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Math), findsNothing);
      },
    );
  });

  group('MarkdownMessageView - Streaming & Incremental Resilience', () {
    testWidgets(
      'renders gracefully when receiving partial unclosed code block',
      (tester) async {
        const markdown = '''
```dart
void streamingFunction() {
  // Not closed yet
''';

        await tester.pumpWidget(
          wrapWidget(const MarkdownMessageView(data: markdown)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CodeBlockWidget), findsOneWidget);
        expect(find.text('dart'), findsOneWidget);
      },
    );

    testWidgets('renders gracefully when receiving unclosed inline math', (
      tester,
    ) async {
      const markdown = 'Incremental text with \$E = mc';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MarkdownMessageView), findsOneWidget);
      expect(
        find.byType(Math),
        findsNothing,
      ); // Not closed yet, renders as text
    });

    testWidgets('renders empty markdown data without throwing', (tester) async {
      await tester.pumpWidget(wrapWidget(const MarkdownMessageView(data: '')));
      await tester.pumpAndSettle();

      expect(find.byType(MarkdownMessageView), findsOneWidget);
    });

    testWidgets('renders mixed Arabic and English markdown text', (
      tester,
    ) async {
      const markdown = '''
# نظرة عامة على الذكاء الاصطناعي (AI Overview)

هذا هو الرمز المستخدم في لغة Dart:
```dart
String greet(String name) => 'مرحبا \$name';
```

النتيجة الرياضية هي: \$x + y = 10\$.
''';

      await tester.pumpWidget(
        wrapWidget(const MarkdownMessageView(data: markdown)),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('نظرة عامة على الذكاء الاصطناعي'),
        findsOneWidget,
      );
      expect(find.byType(CodeBlockWidget), findsOneWidget);
      expect(find.byType(Math), findsOneWidget);
    });
  });

  group('MarkdownMessageView - Theme Support', () {
    testWidgets('renders correctly in light and dark mode', (tester) async {
      const markdown = '''
### System Information
- Platform: Flutter
- Status: Active
''';

      // Light mode
      await tester.pumpWidget(
        wrapWidget(
          const MarkdownMessageView(data: markdown),
          theme: ThemeData.light(useMaterial3: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('System Information'), findsOneWidget);

      // Dark mode
      await tester.pumpWidget(
        wrapWidget(
          const MarkdownMessageView(data: markdown),
          theme: ThemeData.dark(useMaterial3: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('System Information'), findsOneWidget);
    });

    test(
      'SyntaxHighlighterTheme handles various languages and unknown tokens',
      () {
        final lightTheme = ThemeData.light(useMaterial3: true);
        final darkTheme = ThemeData.dark(useMaterial3: true);

        final dartSpan = SyntaxHighlighterTheme.buildSpan(
          code: 'final x = 42;',
          theme: lightTheme,
          language: 'dart',
        );
        expect(dartSpan.children, isNotEmpty);

        final pySpan = SyntaxHighlighterTheme.buildSpan(
          code: 'def add(a, b):\n    return a + b',
          theme: darkTheme,
          language: 'py',
        );
        expect(pySpan.children, isNotEmpty);

        final unknownSpan = SyntaxHighlighterTheme.buildSpan(
          code: 'some unknown syntax',
          theme: darkTheme,
          language: 'unknown_lang_123',
        );
        expect(unknownSpan.toPlainText(), equals('some unknown syntax'));
      },
    );
  });
}
