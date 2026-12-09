import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config/features.dart';
import '../net/room_client.dart';
import '../state/app_controller.dart';
import 'local_setup_screen.dart';
import 'theme.dart';
import 'widgets.dart';
import 'wifi/wifi_flow.dart';

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    this.showOnline = kOnlineModeEnabled,
  });
  final AppController controller;

  /// Online mode (Rust server) is hidden by default; see `config/features.dart`.
  final bool showOnline;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.controller.settings.displayName,
  );
  final _code = TextEditingController();
  late final TextEditingController _server = TextEditingController(
    text: widget.controller.settings.serverUrl,
  );
  String? _nameError;
  String? _codeError;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _server.dispose();
    super.dispose();
  }

  bool _validName() {
    final ok = _name.text.trim().isNotEmpty;
    setState(() => _nameError = ok ? null : 'Nhập tên của bạn');
    return ok;
  }

  Future<void> _create() async {
    if (!_validName()) return;
    FocusScope.of(context).unfocus();
    await widget.controller.createRoom(_name.text);
  }

  Future<void> _join() async {
    if (!_validName()) return;
    final code = RoomClient.normalizeRoomCode(_code.text);
    if (code.length != 6) {
      setState(() => _codeError = 'Mã phòng gồm 6 ký tự');
      return;
    }
    setState(() => _codeError = null);
    FocusScope.of(context).unfocus();
    await widget.controller.joinRoom(code, _name.text);
  }

  void _openWifi() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WifiFlow(settings: widget.controller.settings),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final busy = widget.controller.busy;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.local_bar_rounded,
                    size: 72,
                    color: Palette.lime,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Quay Là Dzô',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w900,
                      color: Palette.text,
                    ),
                  ),
                  const Text(
                    'Quay vòng thử thách cùng hội bạn',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Palette.muted, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '18+ · Đã uống đồ có cồn thì không lái xe',
                    key: ValueKey('drink_drive_note'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Palette.yellow,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 28),
                  FilledButton(
                    key: const ValueKey('wifi_play'),
                    onPressed: busy ? null : _openWifi,
                    child: const Text('Chơi chung Wi-Fi'),
                  ),
                  const SizedBox(height: 12),
                  if (widget.showOnline) ...[
                    const SizedBox(height: 28),
                    TextField(
                      key: const ValueKey('name_field'),
                      controller: _name,
                      maxLength: 20,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Tên của bạn',
                        errorText: _nameError,
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const ValueKey('create_room'),
                      onPressed: busy ? null : _create,
                      child: busy
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 3),
                            )
                          : const Text('Tạo phòng'),
                    ),
                    const SizedBox(height: 28),
                    TextField(
                      key: const ValueKey('code_field'),
                      controller: _code,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp('[A-Za-z0-9]'),
                        ),
                        _UpperCaseFormatter(),
                        LengthLimitingTextInputFormatter(6),
                      ],
                      style: const TextStyle(
                        fontFamily: 'Menlo',
                        fontFamilyFallback: ['monospace', 'Courier'],
                        fontSize: 22,
                        letterSpacing: 6,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Mã phòng',
                        errorText: _codeError,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      key: const ValueKey('join_room'),
                      onPressed: busy ? null : _join,
                      child: const Text('Vào phòng'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // Offline pass-the-phone mode: needs no name, server or
                  // network, so it ignores the fields above.
                  OutlinedButton(
                    key: const ValueKey('local_play'),
                    onPressed: busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const LocalSetupScreen(),
                            ),
                          ),
                    child: const Text('Chơi 1 máy'),
                  ),
                  if (widget.showOnline) ...[
                    const SizedBox(height: 20),
                    Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        key: const ValueKey('server_settings'),
                        tilePadding: EdgeInsets.zero,
                        title: const Text(
                          'Máy chủ',
                          style: TextStyle(color: Palette.muted),
                        ),
                        children: [
                          TextField(
                            key: const ValueKey('server_field'),
                            controller: _server,
                            keyboardType: TextInputType.url,
                            autocorrect: false,
                            onChanged: widget.controller.setServerUrl,
                            decoration: const InputDecoration(
                              labelText: 'Địa chỉ WebSocket',
                              helperText: 'Android emulator: ws://10.0.2.2:3000/ws · máy thật: ws://<IP-LAN>:3000/ws',
                              helperMaxLines: 2,
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () {
                                widget.controller.resetServerUrl();
                                _server.text =
                                    widget.controller.settings.serverUrl;
                              },
                              child: const Text('Đặt lại mặc định'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const ResponsibleNote(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
