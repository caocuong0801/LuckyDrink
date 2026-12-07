import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../lan/invite.dart';
import '../theme.dart';
import '../widgets.dart';

/// The host's lobby header: QR code, plus the same information as text so a
/// guest can type it when the camera or the code does not work.
class InviteCard extends StatelessWidget {
  const InviteCard({
    super.key,
    required this.roomCode,
    required this.qrData,
    required this.addresses,
    this.onCopied,
  });

  final String roomCode;

  /// Null while this phone has no Wi-Fi/hotspot address to offer.
  final String? qrData;
  final List<HostAddress> addresses;
  final void Function(String message)? onCopied;

  @override
  Widget build(BuildContext context) {
    final data = qrData;
    // Small phones: the lobby must still fit, so the QR shrinks a little.
    final qrSize = (MediaQuery.sizeOf(context).height * 0.24).clamp(
      120.0,
      190.0,
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          if (data == null)
            Container(
              key: const ValueKey('no_network'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Palette.coral.withValues(alpha: 0.18),
                border: Border.all(color: Palette.coral, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Máy này chưa có Wi-Fi. Kết nối Wi-Fi hoặc bật hotspot để '
                'mọi người vào được.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Palette.text),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: QrImageView(
                key: const ValueKey('invite_qr'),
                data: data,
                size: qrSize,
                backgroundColor: Colors.white,
                semanticsLabel: 'Mã QR vào phòng $roomCode',
              ),
            ),
          const SizedBox(height: 10),
          const Text(
            'Quét mã này để vào phòng',
            style: TextStyle(color: Palette.muted),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              RoomCodeChip(code: roomCode, fontSize: 30),
              IconButton(
                key: const ValueKey('copy_code'),
                tooltip: 'Sao chép mã phòng',
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: roomCode));
                  onCopied?.call('Đã sao chép mã phòng');
                },
                icon: const Icon(Icons.copy_rounded, color: Palette.cyan),
              ),
            ],
          ),
          if (addresses.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Hoặc nhập tay: ${addresses.map((a) => a.label).join(' · ')}',
                key: const ValueKey('manual_address'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.muted, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}
