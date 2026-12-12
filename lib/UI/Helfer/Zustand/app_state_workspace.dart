part of 'app_state.dart';

/// Zustandsoperationen für Arbeitsbereiche und Ansichten.

/// Verwaltung von Ansichten, Bereichen und Homescreen-Widget.
extension AppStateWorkspace on AppState {
  Future<void> toggleWidget(Note note) async {
    if (!widgetIds.remove(note.id)) widgetIds.add(note.id);
    await this._persist();
    notifyListeners();
  }

  Future<void> saveView(SavedView view) async {
    final index = savedViews.indexWhere((candidate) => candidate.id == view.id);
    if (index < 0) {
      savedViews.add(view);
    } else {
      savedViews[index] = view;
    }
    await this._persist();
    notifyListeners();
  }

  Future<void> deleteView(String id) async {
    savedViews.removeWhere((view) => view.id == id);
    if (navigation.kind == NavigationKind.view && navigation.id == id) {
      navigation = const NavigationTarget(NavigationKind.all);
    }
    await this._persist();
    notifyListeners();
  }

  Future<void> saveSpace(MemoSpace space) async {
    final saved = space.name.isEmpty
        ? await api.createSpace(space)
        : await api.updateSpace(space);
    spaces.removeWhere((current) => current.name == saved.name);
    spaces.add(saved);
    spaces.sort(
      (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    spacesSupported = true;
    await this._persist();
    notifyListeners();
  }

  /// Löscht einen Bereich. Memos löscht dabei serverseitig auch alle Notizen
  /// des Bereichs; sie werden hier ebenfalls lokal entfernt.
  Future<void> deleteSpace(MemoSpace space) async {
    await api.deleteSpace(space);
    spaces.removeWhere((current) => current.name == space.name);
    final removed = notes.where((note) => note.space == space.name).toList();
    for (final note in removed) {
      _sync.cancelPush(note);
    }
    notes.removeWhere((note) => note.space == space.name);
    if (navigation.kind == NavigationKind.space && navigation.id == space.id) {
      navigation = const NavigationTarget(NavigationKind.all);
    }
    widgetIds.removeWhere((id) => !notes.any((note) => note.id == id));
    await this._persist();
    notifyListeners();
    for (final note in removed) {
      await _attachments.removeFiles(note.pendingAttachments);
    }
  }


}
