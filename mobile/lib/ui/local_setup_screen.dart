import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ads/ad_banner.dart';
import '../local/local_game.dart';
import 'local_game_screen.dart';
import 'theme.dart';

class _Row {
  _Row(this.id, String text) : controller = TextEditingController(text: text);
  final int id;
  final TextEditingController controller;
  final focus = FocusNode();
  String? error;

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

/// "Chơi 1 máy": enter 1–8 names, then start. No server involved.
class LocalSetupScreen extends StatefulWidget {
  const LocalSetupScreen({super.key, this.random});

  /// Passed on to the game; injectable for tests.
  final math.Random? random;

  @override
  State<LocalSetupScreen> createState() => _LocalSetupScreenState();
}

class _LocalSetupScreenState extends State<LocalSetupScreen> {
  int _nextId = 0;
  late final List<_Row> _rows = () {
    final rows = <_Row>[];
    for (var i = 0; i < LocalRules.minPlayers; i++) {
      rows.add(_newRow([for (final r in rows) r.controller.text]));
    }
    return rows;
  }();

  _Row _newRow(Iterable<String> taken) =>
      _Row(_nextId++, LocalRules.defaultName(taken));

  List<String> get _names => [for (final r in _rows) r.controller.text];

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _add() {
    if (_rows.length >= LocalRules.maxPlayers) return;
    setState(() => _rows.add(_newRow(_names)));
  }

  void _remove(_Row row) {
    if (_rows.length <= LocalRules.minPlayers) return;
    setState(() => _rows.remove(row));
    // Disposed after the frame: the field is still mounted until then.
    WidgetsBinding.instance.addPostFrameCallback((_) => row.dispose());
  }

  void _start() {
    final names = _names;
    _Row? firstBad;
    setState(() {
      for (var i = 0; i < _rows.length; i++) {
        final error = LocalRules.validateName(names, i);
        _rows[i].error = error;
        if (error != null) firstBad ??= _rows[i];
      }
    });
    if (firstBad != null) {
      firstBad!.focus.requestFocus();
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => LocalGameScreen(
          names: [for (final n in names) n.trim()],
          random: widget.random,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final full = _rows.length >= LocalRules.maxPlayers;
    return Scaffold(
      bottomNavigationBar: const AdBanner(),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('local_back'),
                        tooltip: 'Về trang chủ',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Palette.muted,
                        ),
                      ),
                      const Expanded(
                        child: Text(
                          'Chơi 1 máy',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            color: Palette.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
                    children: [
                      const Text(
                        'Thêm 2–8 người theo thứ tự lượt.',
                        style: TextStyle(color: Palette.muted, fontSize: 16),
                      ),
                      const SizedBox(height: 16),
                      for (var i = 0; i < _rows.length; i++)
                        _NameRow(
                          key: ValueKey('local_row_${_rows[i].id}'),
                          row: _rows[i],
                          last: i == _rows.length - 1,
                          canRemove: _rows.length > LocalRules.minPlayers,
                          onRemove: () => _remove(_rows[i]),
                          onChanged: () {
                            if (_rows[i].error != null) {
                              setState(() => _rows[i].error = null);
                            }
                          },
                          onNext: () {
                            if (i < _rows.length - 1) {
                              _rows[i + 1].focus.requestFocus();
                            } else {
                              FocusScope.of(context).unfocus();
                            }
                          },
                        ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const ValueKey('local_add_player'),
                          onPressed: full ? null : _add,
                          child: const Text('+ Thêm người'),
                        ),
                      ),
                      if (full)
                        const Text(
                          'Tối đa 8 người',
                          key: ValueKey('local_max_note'),
                          style: TextStyle(color: Palette.muted, fontSize: 14),
                        ),
                    ],
                  ),
                ),
                Padding(
                  // >= 24dp between "Bắt đầu" and the banner below.
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: FilledButton(
                    key: const ValueKey('local_start'),
                    onPressed: _start,
                    child: const Text('Bắt đầu'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NameRow extends StatelessWidget {
  const _NameRow({
    super.key,
    required this.row,
    required this.last,
    required this.canRemove,
    required this.onRemove,
    required this.onChanged,
    required this.onNext,
  });

  final _Row row;
  final bool last;
  final bool canRemove;
  final VoidCallback onRemove;
  final VoidCallback onChanged;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: ValueKey('local_name_${row.id}'),
              controller: row.controller,
              focusNode: row.focus,
              maxLength: LocalRules.maxNameLength,
              textCapitalization: TextCapitalization.words,
              textInputAction: last
                  ? TextInputAction.done
                  : TextInputAction.next,
              onSubmitted: (_) => onNext(),
              onChanged: (_) => onChanged(),
              decoration: InputDecoration(
                hintText: 'Tên người chơi',
                errorText: row.error,
                counterText: '',
              ),
            ),
          ),
          if (canRemove)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: IconButton(
                key: ValueKey('local_remove_${row.id}'),
                tooltip: 'Xoá',
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded, color: Palette.muted),
              ),
            ),
        ],
      ),
    );
  }
}
