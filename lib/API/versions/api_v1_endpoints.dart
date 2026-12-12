part of 'api_v1.dart';

/// Fachliche Endpunkte der ersten Memos-API-Version.
///
/// Das Mixin wird vom HTTP-Adapter eingebunden. Die Methoden erfüllen damit
/// direkt den gemeinsamen [MemosApiContract], ohne Transportdetails nach außen
/// zu geben.
mixin MemosApiV1Endpoints on Object {
  // Abhängigkeiten, die der Transportadapter bereitstellt.
  String get base;
  Uri _u(String path, [Map<String, String>? query]);
  Future<http.Response> _send(String method, Uri uri, {String? body});
  void _check(http.Response response);
  /// Lädt Metadaten der Serverinstanz.
  Future<Map<String, dynamic>> getInstanceProfile() async {
    final response = await _send('GET', _u('instance/profile'));
    _check(response);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  /// Führt eine kleine Anfrage zur Erreichbarkeitsprüfung aus.
  Future<void> ping() async {
    _check(await _send('GET', _u('memos', {'pageSize': '1'})));
  }

  /// Lädt alle Arbeitsbereiche und verarbeitet die Seitennavigation.
  Future<List<MemoSpace>> listSpaces() async {
    final result = <MemoSpace>[];
    String? pageToken;
    do {
      final response = await _send(
        'GET',
        _u('spaces', {
          'pageSize': '200',
          ...?(pageToken == null ? null : {'pageToken': pageToken}),
        }),
      );
      _check(response);
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      for (final value in json['spaces'] as List? ?? const []) {
        result.add(MemoSpace.fromServer(value as Map<String, dynamic>));
      }
      pageToken = json['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);
    return result;
  }

  /// Erstellt einen Arbeitsbereich anhand seiner Request-Daten.
  Future<MemoSpace> createSpace(MemoSpace space) async {
    final response = await _send(
      'POST',
      _u('spaces'),
      body: jsonEncode(space.toRequestJson()),
    );
    _check(response);
    return MemoSpace.fromServer(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  /// Aktualisiert Titel, Beschreibung und Symbol eines Arbeitsbereichs.
  Future<MemoSpace> updateSpace(MemoSpace space) async {
    final response = await _send(
      'PATCH',
      _u('spaces/${space.id}', {'updateMask': 'title,description,icon'}),
      body: jsonEncode(space.toRequestJson()),
    );
    _check(response);
    return MemoSpace.fromServer(
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  /// Entfernt einen Arbeitsbereich vom Server.
  Future<void> deleteSpace(MemoSpace space) async {
    _check(await _send('DELETE', _u('spaces/${space.id}')));
  }

  /// Lädt alle Notizen eines Status inklusive weiterer Ergebnisseiten.
  Future<List<Note>> list({String state = 'NORMAL'}) async {
    final result = <Note>[];
    String? pageToken;
    do {
      final response = await _send(
        'GET',
        _u('memos', {
          'pageSize': '200',
          'state': state,
          ...?(pageToken == null ? null : {'pageToken': pageToken}),
        }),
      );
      _check(response);
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      for (final memo in json['memos'] as List? ?? const []) {
        result.add(Note.fromServer(memo as Map<String, dynamic>));
      }
      pageToken = json['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);
    return result;
  }

  /// Erstellt eine private Notiz und gibt die ID aus dem Ressourcennamen zurück.
  Future<String> create(String content) async {
    final response = await _send(
      'POST',
      _u('memos'),
      body: jsonEncode({'content': content, 'visibility': 'PRIVATE'}),
    );
    _check(response);
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return (json['name'] as String).split('/').last;
  }

  /// Sendet nur die übergebenen Notizfelder an den Server.
  Future<void> updateMemo(String id, Map<String, dynamic> fields) async {
    if (fields.isEmpty) return;
    _check(
      await _send(
        'PATCH',
        _u('memos/$id', {'updateMask': fields.keys.join(',')}),
        body: jsonEncode(fields),
      ),
    );
  }

  /// Aktualisiert die Anlagenliste einer Notiz.
  Future<void> setMemoAttachments(
    String id,
    List<NoteAttachment> attachments,
  ) async {
    _check(
      await _send(
        'PATCH',
        _u('memos/$id/attachments'),
        body: jsonEncode({
          'attachments': attachments
              .map((attachment) => attachment.toJson())
              .toList(),
        }),
      ),
    );
  }

  /// Aktualisiert die Beziehungen zwischen Notizen.
  Future<void> setMemoRelations(String id, List<MemoRelation> relations) async {
    _check(
      await _send(
        'PATCH',
        _u('memos/$id/relations'),
        body: jsonEncode({
          'name': 'memos/$id',
          'relations': relations
              .map((relation) => relation.toServerJson())
              .toList(),
        }),
      ),
    );
  }

  /// Überträgt eine Datei in geprüften Teilstücken an den Server.
  Future<NoteAttachment> uploadAttachment(PendingAttachment pending) async {
    final file = File(pending.path);
    if (!await file.exists()) {
      throw FileSystemException(tr('attachment_local_missing'), pending.path);
    }
    final totalSize = await file.length();
    final initResponse = await _send(
      'POST',
      _u('attachments:upload'),
      body: jsonEncode({
        'spec': {
          'attachment': {'filename': pending.filename, 'type': pending.type},
          'totalSize': '$totalSize',
        },
        'writeOffset': '0',
      }),
    );
    _check(initResponse);
    final initJson =
        jsonDecode(utf8.decode(initResponse.bodyBytes)) as Map<String, dynamic>;
    final uploadId = initJson['uploadId'] as String?;
    final maxChunkSize = initJson['maxChunkSize'] as int? ?? 0;
    if (uploadId == null || uploadId.isEmpty || maxChunkSize <= 0) {
      throw FormatException(tr('upload_invalid_response'));
    }

    final chunkSize = math.min(maxChunkSize, _uploadChunkSize);
    final input = await file.open();
    try {
      var offset = 0;
      while (true) {
        final bytes = await input.read(chunkSize);
        final nextOffset = offset + bytes.length;
        final finished = nextOffset >= totalSize;
        final response = await _send(
          'POST',
          _u('attachments:upload'),
          body: jsonEncode({
            'uploadId': uploadId,
            'writeOffset': '$offset',
            'data': base64Encode(bytes),
            'finishWrite': finished,
          }),
        );
        _check(response);
        final json =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final committed = int.tryParse('${json['committedSize']}');
        if (committed != nextOffset) {
          throw FormatException(tr('upload_offset'));
        }
        if (finished) {
          final attachment = json['attachment'] as Map<String, dynamic>?;
          if (attachment == null) {
            throw FormatException(tr('upload_incomplete'));
          }
          return NoteAttachment.fromServer(attachment);
        }
        offset = nextOffset;
      }
    } finally {
      await input.close();
    }
  }

  /// Lädt die Binärdaten einer Anlage herunter.
  Future<List<int>> downloadAttachment(String id) async {
    final uri = Uri.parse('$base/file/attachments/${Uri.encodeComponent(id)}');
    final response = await _send('GET', uri);
    _check(response);
    return response.bodyBytes;
  }

  /// Löscht die angegebene Notiz auf dem Server.
  Future<void> delete(String id) async {
    _check(await _send('DELETE', _u('memos/$id')));
  }
}
