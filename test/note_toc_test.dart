import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_app/UI/Helfer/note_toc.dart';

void main() {
  test('builds a table of contents and resolves HTML anchor ids', () {
    const markdown = '''
# First heading

<a id="perf-02"></a>
## Performance

```markdown
# Not a heading
<a id="code-anchor"></a>
```
''';

    final navigation = buildNoteNavigation(markdown);

    expect(navigation.entries.map((entry) => entry.title), [
      'First heading',
      'Performance',
    ]);
    expect(navigation.entries.last.level, 2);
    expect(
      navigation.anchorOffsets['perf-02'],
      markdown.indexOf('<a id="perf-02">'),
    );
    expect(navigation.entries.last.offset, navigation.anchorOffsets['perf-02']);
    expect(navigation.anchorOffsets['performance'], isNotNull);
    expect(navigation.anchorOffsets.containsKey('code-anchor'), isFalse);
  });

  test('removes HTML anchor tags without removing their visible text', () {
    expect(
      removeHtmlAnchorTags(
        'Before <a id="perf-02"></a>after <a name="legacy">label</a>',
      ),
      'Before after label',
    );
  });

  test(
    'exposes an HTML anchor without a following heading as a menu entry',
    () {
      final navigation = buildNoteNavigation('<a id="appendix"></a>\nDetails');

      expect(navigation.entries.single.title, 'appendix');
      expect(
        navigation.entries.single.offset,
        navigation.anchorOffsets['appendix'],
      );
    },
  );

  test('does not treat a data-id attribute as an HTML anchor', () {
    final navigation = buildNoteNavigation('<a data-id="not-an-anchor"></a>');

    expect(navigation.entries, isEmpty);
    expect(navigation.anchorOffsets, isEmpty);
    expect(removeHtmlAnchorTags('<a data-id="visible"></a>'), contains('<a'));
  });
}
