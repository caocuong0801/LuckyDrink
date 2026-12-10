import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ads/ad_banner.dart';
import '../net/protocol.dart';
import '../net/room_client.dart';
import '../state/app_controller.dart';
import 'theme.dart';
import 'widgets.dart';

class LobbyScreen extends StatelessWidget {
  const LobbyScreen({
    super.key,
    required this.controller,
    this.invite,
    this.inviteHint = 'Mời thêm bạn bè bằng mã phòng — cần ít nhất 2 người.',
  });
  final AppController controller;

  /// Wi-Fi host: replaces the room-code card with the QR invite.
  final Widget? invite;

  /// Shown under the player list while fewer than 2 players joined.
  final String inviteHint;

  Future<void> _confirmLeave(BuildContext context) async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rời phòng?'),
        content: const Text('Bạn sẽ thoát khỏi phòng này.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ở lại'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Rời phòng'),
          ),
        ],
      ),
    );
    if (leave == true) await controller.leave();
  }

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final room = state.room!;
    final amHost = room.hostId == state.myPlayerId;
    final enough = room.players.length >= 2;
    final online = state.status == ConnectionStatus.connected;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave(context);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('Phòng chờ'),
          actions: [
            TextButton(
              key: const ValueKey('leave_button'),
              onPressed: () => _confirmLeave(context),
              child: const Text('Rời phòng'),
            ),
          ],
        ),
        bottomNavigationBar: const AdBanner(),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (invite != null)
                  invite!
                else
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Palette.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'Mã phòng',
                          style: TextStyle(color: Palette.muted),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            RoomCodeChip(code: room.code, fontSize: 40),
                            IconButton(
                              key: const ValueKey('copy_code'),
                              tooltip: 'Sao chép mã phòng',
                              iconSize: 28,
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: room.code),
                                );
                                controller.showMessage('Đã sao chép mã phòng');
                              },
                              icon: const Icon(
                                Icons.copy_rounded,
                                color: Palette.cyan,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 20),
                Text(
                  'Người chơi ${room.players.length}/8',
                  key: const ValueKey('player_count'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Palette.text,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: room.players.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => i == room.players.length
                        ? const Text(
                            'Ngồi vòng tròn theo đúng thứ tự trong danh sách.',
                            key: ValueKey('seating_hint'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Palette.text, fontSize: 14),
                          )
                        : _PlayerTile(
                            player: room.players[i],
                            slot: i,
                            isHost: room.players[i].id == room.hostId,
                            isMe: room.players[i].id == state.myPlayerId,
                          ),
                  ),
                ),
                if (!enough)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      inviteHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Palette.muted),
                    ),
                  ),
                if (amHost)
                  FilledButton(
                    key: const ValueKey('start_game'),
                    onPressed: enough && online ? controller.startGame : null,
                    child: const Text('Bắt đầu'),
                  )
                else
                  const Center(
                    child: Text(
                      'Chờ host bắt đầu…',
                      key: ValueKey('waiting_host'),
                      style: TextStyle(color: Palette.muted, fontSize: 17),
                    ),
                  ),
                const SizedBox(height: 12),
                const ResponsibleNote(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlayerTile extends StatelessWidget {
  const _PlayerTile({
    required this.player,
    required this.slot,
    required this.isHost,
    required this.isMe,
  });
  final Player player;
  final int slot;
  final bool isHost;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          PlayerAvatar(player: player, slot: slot),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              isMe ? '${player.name} (bạn)' : player.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Palette.text,
              ),
            ),
          ),
          if (!player.connected)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.wifi_off_rounded, color: Palette.coral),
            ),
          if (isHost)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Palette.lime,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Host',
                style: TextStyle(
                  color: Palette.navy,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
