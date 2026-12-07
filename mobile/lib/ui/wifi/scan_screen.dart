import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../lan/invite.dart';
import '../../lan/wifi_session.dart' show cameraDeniedText;
import '../theme.dart';

typedef ScannerBuilder = Widget Function(
  BuildContext context,
  void Function(String raw) onCode,
  void Function(bool cameraDenied) onCameraError,
);

/// Scan the host's QR code, or type the address and room code instead.
/// Pops with a [LanInvite].
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, this.scannerBuilder});

  /// Replaces the camera preview (tests, simulators without a camera).
  final ScannerBuilder? scannerBuilder;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _manual = false;
  String? _error;
  bool _done = false;
  final _address = TextEditingController();
  final _room = TextEditingController();
  MobileScannerController? _scanner;

  @override
  void dispose() {
    _scanner?.dispose();
    _address.dispose();
    _room.dispose();
    super.dispose();
  }

  void _accept(LanInvite invite) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(invite);
  }

  void _onCode(String raw) {
    if (_done) return;
    try {
      _accept(LanInvite.parse(raw));
    } on InviteException catch (e) {
      setState(() => _error = e.message);
    }
  }

  void _onCameraError(bool denied) {
    setState(() {
      _error = denied
          ? cameraDeniedText
          : 'Không mở được camera. Bạn có thể nhập tay.';
      _manual = true;
    });
  }

  void _submitManual() {
    try {
      _accept(LanInvite.manual(_address.text, _room.text));
    } on InviteException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      title: Text(_manual ? 'Nhập tay' : 'Quét mã QR'),
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (!_manual)
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: (widget.scannerBuilder ?? _cameraView)(
                  context,
                  _onCode,
                  _onCameraError,
                ),
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Nhập đúng như trên màn hình của chủ phòng.',
                    style: TextStyle(color: Palette.muted),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('manual_address_field'),
                    controller: _address,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Địa chỉ',
                      hintText: '192.168.1.23:47391',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('manual_room_field'),
                    controller: _room,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                      LengthLimitingTextInputFormatter(6),
                    ],
                    decoration: const InputDecoration(labelText: 'Mã phòng'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey('manual_join'),
                    onPressed: _submitManual,
                    child: const Text('Vào phòng'),
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                _error!,
                key: const ValueKey('scan_error'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.coral, fontSize: 15),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton(
              key: const ValueKey('toggle_manual'),
              onPressed: () => setState(() {
                _manual = !_manual;
                _error = null;
              }),
              child: Text(_manual ? 'Quét mã QR' : 'Nhập tay'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _cameraView(
    BuildContext context,
    void Function(String raw) onCode,
    void Function(bool cameraDenied) onCameraError,
  ) => MobileScanner(
    // Only QR codes, and a code that stays in view is reported once.
    controller: _scanner ??= MobileScannerController(
      formats: const [BarcodeFormat.qrCode],
      detectionSpeed: DetectionSpeed.noDuplicates,
    ),
    onDetect: (capture) {
      for (final barcode in capture.barcodes) {
        final raw = barcode.rawValue;
        if (raw != null) {
          onCode(raw);
          return;
        }
      }
    },
    errorBuilder: (context, error) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_manual) {
          onCameraError(
            error.errorCode == MobileScannerErrorCode.permissionDenied,
          );
        }
      });
      return const SizedBox.shrink();
    },
  );
}
