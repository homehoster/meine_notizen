class NoteTocEntry {
  final String title;
  final int level;
  final int offset;

  const NoteTocEntry({
    required this.title,
    required this.level,
    required this.offset,
  });
}

class NoteNavigation {
  final List<NoteTocEntry> entries;
  final Map<String, int> anchorOffsets;

  const NoteNavigation({required this.entries, required this.anchorOffsets});
}

final _headingPattern = RegExp(r'^ {0,3}(#{1,6})\s+(.+?)\s*#*\s*$');
final _anchorTagPattern = RegExp(r'<a\b[^>]*>', caseSensitive: false);
final _anchorAttributePattern = RegExp(
  r'''(?:^|\s)(?:id|name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
  caseSensitive: false,
);
final _fencePattern = RegExp(r'^ {0,3}(`{3,}|~{3,})');

NoteNavigation buildNoteNavigation(String content) {
  final entries = <NoteTocEntry>[];
  final anchorOffsets = <String, int>{};
  final unassignedAnchors = <String, int>{};
  final pendingAnchors = <int>[];
  final slugCounts = <String, int>{};
  var previousHeadingOffset = 0;
  String? fenceCharacter;
  var fenceLength = 0;
  var lineStart = 0;
  final newlines = RegExp(r'\r\n|\r|\n').allMatches(content).toList();
  var newlineIndex = 0;

  while (lineStart < content.length) {
    final newline = newlineIndex < newlines.length
        ? newlines[newlineIndex++]
        : null;
    final lineEnd = newline?.start ?? content.length;
    final line = content.substring(lineStart, lineEnd);

    final fence = _fencePattern.firstMatch(line);
    if (fenceCharacter != null) {
      if (fence != null &&
          fence.group(1)![0] == fenceCharacter &&
          fence.group(1)!.length >= fenceLength) {
        fenceCharacter = null;
      }
    } else if (fence != null) {
      fenceCharacter = fence.group(1)![0];
      fenceLength = fence.group(1)!.length;
    } else {
      for (final tag in _anchorTagPattern.allMatches(line)) {
        final attribute = _anchorAttributePattern.firstMatch(tag.group(0)!);
        final id =
            attribute?.group(1) ?? attribute?.group(2) ?? attribute?.group(3);
        if (id != null && id.isNotEmpty) {
          anchorOffsets.putIfAbsent(id, () => lineStart + tag.start);
          unassignedAnchors.putIfAbsent(id, () => lineStart + tag.start);
          pendingAnchors.add(lineStart + tag.start);
        }
      }

      final heading = _headingPattern.firstMatch(line);
      if (heading != null) {
        final title = _plainHeading(heading.group(2)!);
        if (title.isNotEmpty) {
          final slug = _uniqueSlug(title, slugCounts);
          anchorOffsets.putIfAbsent(slug, () => lineStart);
          entries.add(
            NoteTocEntry(
              title: title,
              level: heading.group(1)!.length,
              offset: pendingAnchors.isEmpty ? lineStart : pendingAnchors.first,
            ),
          );
        }
        unassignedAnchors.removeWhere(
          (_, offset) => pendingAnchors.contains(offset),
        );
        pendingAnchors.clear();
        previousHeadingOffset = lineStart;
      } else if (lineStart > previousHeadingOffset &&
          removeHtmlAnchorTags(line).trim().isNotEmpty) {
        pendingAnchors.clear();
      }
    }

    if (newline == null) break;
    lineStart = newline.end;
  }

  entries.addAll(
    unassignedAnchors.entries.map(
      (entry) => NoteTocEntry(title: entry.key, level: 1, offset: entry.value),
    ),
  );
  entries.sort((a, b) => a.offset.compareTo(b.offset));
  return NoteNavigation(entries: entries, anchorOffsets: anchorOffsets);
}

String removeHtmlAnchorTags(String markdown) {
  var hiddenAnchorDepth = 0;
  return markdown.replaceAllMapped(
    RegExp(r'</?a\b[^>]*>', caseSensitive: false),
    (match) {
      final tag = match.group(0)!;
      if (RegExp(r'^</a', caseSensitive: false).hasMatch(tag)) {
        if (hiddenAnchorDepth > 0) {
          hiddenAnchorDepth--;
          return '';
        }
        return tag;
      }
      if (_anchorAttributePattern.hasMatch(tag)) {
        if (!tag.endsWith('/>')) hiddenAnchorDepth++;
        return '';
      }
      return tag;
    },
  );
}

String _plainHeading(String heading) => heading
    .replaceAll(RegExp(r'!\[([^\]]*)\]\([^)]+\)'), r'$1')
    .replaceAll(RegExp(r'\[([^\]]+)\]\([^)]+\)'), r'$1')
    .replaceAll(RegExp(r'`+'), '')
    .replaceAll(RegExp(r'[*_~]'), '')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .trim();

String _uniqueSlug(String title, Map<String, int> slugCounts) {
  final base = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s-]', unicode: true), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '-');
  final count = slugCounts.update(
    base,
    (value) => value + 1,
    ifAbsent: () => 1,
  );
  return count == 1 ? base : '$base-$count';
}
