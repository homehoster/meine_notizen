import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notiz_app/components/note_editor/note_suported_edit.dart';
import 'package:notiz_app/models/task_doc.dart';

void main() {
  testWidgets('task text remains editable without assisted editing', (
    tester,
  ) async {
    final segment = TaskSeg([Task('Editable task')]);
    final edit = TaskEditCtx(segments: () => [segment], reuse: (_, _) {});

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskSegView(
            seg: segment,
            edit: edit,
            onChanged: () {},
            onOpenLink: (_) {},
            assistedEditingEnabled: false,
            textEditable: true,
            blockMarkdownImages: false,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Editable task'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
  });
}
