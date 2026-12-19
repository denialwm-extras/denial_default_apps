/// Tells the plugin's own saves apart from the user's choices, so that
/// showing the real state in Settings never writes to the files.
///
/// The applier saves the effective values with [sync], which records them
/// as already seen. When Settings changes, [changes] returns only
/// the values the user picked that differ from the effective ones: those
/// are the only ones to write.
final class OptionReconciler {
  final Map<String, Object?> _seen = {};

  /// Starts from the values Settings holds now. They were saved before this
  /// session, so they are not choices to apply.
  void start(Map<String, Object?> current) {
    _seen
      ..clear()
      ..addAll(current);
  }

  /// The values to save so Settings shows [effective]. They are recorded as
  /// seen before they are saved, so the change they cause in
  /// Settings is not taken for a choice.
  Map<String, Object> sync(
    Map<String, Object> effective,
    Map<String, Object?> current,
  ) {
    final toSave = <String, Object>{};
    effective.forEach((id, value) {
      if (current[id] == value) return;
      toSave[id] = value;
      _seen[id] = value;
    });
    return toSave;
  }

  /// The user's choices in [current] that must be written: values that
  /// changed since last seen and differ from [effective]. Only IDs in
  /// [effective] are looked at.
  Map<String, Object> changes(
    Map<String, Object?> current,
    Map<String, Object> effective,
  ) {
    final toApply = <String, Object>{};
    for (final MapEntry(key: id, value: wanted) in effective.entries) {
      final value = current[id];
      if (_seen.containsKey(id) && _seen[id] == value) continue;
      _seen[id] = value;
      if (value != null && value != wanted) toApply[id] = value;
    }
    return toApply;
  }
}
