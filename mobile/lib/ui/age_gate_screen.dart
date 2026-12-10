import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

/// First-launch 18+ / responsible-play notice. Text is the Game Designer's
/// draft from CKH-21 (to be reworded to "thưởng" by CKH-25).
class AgeGateScreen extends StatefulWidget {
  const AgeGateScreen({
    super.key,
    required this.onAccept,
    this.onExit,
    this.onOpenPolicy,
  });
  final VoidCallback onAccept;

  /// Defaults to opening [privacyPolicyUrl] in the browser.
  final VoidCallback? onOpenPolicy;

  /// Defaults to closing the app.
  final VoidCallback? onExit;

  @override
  State<AgeGateScreen> createState() => _AgeGateScreenState();
}

class _AgeGateScreenState extends State<AgeGateScreen> {
  bool _underage = false;

  void _openPolicy() =>
      (widget.onOpenPolicy ??
      () => launchUrl(
        Uri.parse(privacyPolicyUrl),
        mode: LaunchMode.externalApplication,
      ))();

  void _exit() => (widget.onExit ?? () => SystemNavigator.pop())();

  @override
  Widget build(BuildContext context) {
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
                    size: 64,
                    color: Palette.lime,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Lưu ý 18+ & Chơi có trách nhiệm',
                    key: ValueKey('age_gate_title'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: Palette.text,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (!_underage) ...const [
                    Text(
                      'Trò chơi dành cho người từ 18 tuổi trở lên.',
                      style: _body,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Phần thưởng do cả bàn tự chọn: ly nước, ly trà hoặc một thử '
                      'thách vui. Không ai bị ép — bạn có thể đổi hoặc bỏ qua bất cứ lúc nào.',
                      style: _body,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Đã uống đồ có cồn thì không lái xe. Chơi vui, văn minh và '
                      'tôn trọng giới hạn của bạn bè.',
                      style: _body,
                    ),
                  ] else
                    const Text(
                      'Ứng dụng chỉ dành cho người từ 18 tuổi trở lên.',
                      key: ValueKey('age_gate_underage'),
                      textAlign: TextAlign.center,
                      style: _body,
                    ),
                  const SizedBox(height: 28),
                  if (!_underage) ...[
                    FilledButton(
                      key: const ValueKey('age_gate_accept'),
                      onPressed: widget.onAccept,
                      child: const Text('Tôi đủ 18+ · Tiếp tục'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      key: const ValueKey('age_gate_decline'),
                      onPressed: () => setState(() => _underage = true),
                      child: const Text('Chưa đủ 18 tuổi (Thoát)'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'App có quảng cáo của Google.',
                      key: ValueKey('age_gate_ads_note'),
                      textAlign: TextAlign.center,
                      style: _body,
                    ),
                    TextButton(
                      key: const ValueKey('age_gate_privacy'),
                      onPressed: _openPolicy,
                      child: const Text('Xem Chính sách quyền riêng tư'),
                    ),
                  ] else
                    FilledButton(
                      key: const ValueKey('age_gate_exit'),
                      onPressed: _exit,
                      child: const Text('Đóng ứng dụng'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const privacyPolicyUrl = 'https://caocuong0801.github.io/LuckyDrink/privacy/';

const _body = TextStyle(color: Palette.text, fontSize: 16, height: 1.4);
