import 'dart:async';

import 'package:flutter/material.dart';

import '../../common.dart';
import '../../common/formatter/id_formatter.dart';
import '../../common/widgets/peer_tab_page.dart';
import '../../desktop/nskpc_ui/nskpc_theme.dart';
import '../../models/peer_model.dart';
import '../../models/platform_model.dart';

/// Шапка как в Windows-версии: синий значок, название и красная плашка.
class NskpcMobileTitle extends StatelessWidget {
  const NskpcMobileTitle({Key? key}) : super(key: key);

  Widget _badge(String text, Color color, double size, double radius) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(radius)),
        child: Text(text,
            style: TextStyle(
                color: Colors.white,
                fontSize: size,
                fontWeight: FontWeight.w800)),
      );

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _badge('N', NskpcColors.bluePrimary, 18, 7),
          const SizedBox(width: 8),
          const Text('NSKPC',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          _badge('ДОСТУП', NskpcColors.blueBadgeRed, 11, 10),
        ],
      );
}

/// Быстрый доступ: недавние устройства списком со статусом.
class NskpcQuickAccess extends StatefulWidget {
  const NskpcQuickAccess({Key? key}) : super(key: key);

  @override
  State<NskpcQuickAccess> createState() => _NskpcQuickAccessState();
}

class _NskpcQuickAccessState extends State<NskpcQuickAccess> {
  Timer? _timer;
  int _tick = 0;

  @override
  void initState() {
    super.initState();
    bind.mainLoadRecentPeers();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _tick++;
      if (_tick > 3 && _tick % 6 != 0) return;
      final ids = gFFI.recentPeersModel.peers.map((e) => e.id).toList();
      if (ids.isNotEmpty) bind.queryOnlines(ids: ids);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _showAll() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Все устройства')),
              body: Padding(
                  padding: const EdgeInsets.all(8), child: PeerTabPage()),
            )));
  }

  void _showMenu(Peer peer) {
    Widget item(IconData icon, String text, VoidCallback action) => ListTile(
          leading: Icon(icon, color: NskpcColors.bluePrimary),
          title: Text(text),
          onTap: () {
            Navigator.of(context).pop();
            action();
          },
        );
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          item(Icons.desktop_windows_outlined, 'Подключиться',
              () => connect(context, peer.id)),
          item(Icons.folder_outlined, 'Передача файлов',
              () => connect(context, peer.id, isFileTransfer: true)),
        ]),
      ),
    );
  }

  Widget _row(Peer peer) {
    final name = peer.alias.isNotEmpty
        ? peer.alias
        : (peer.hostname.isNotEmpty ? peer.hostname : formatID(peer.id));
    return ListTile(
      leading: Stack(children: [
        const Icon(Icons.computer, size: 34, color: NskpcColors.bluePrimary),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: peer.online
                  ? NskpcColors.statusReady
                  : NskpcColors.statusConnecting,
            ),
          ),
        ),
      ]),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(formatID(peer.id)),
      trailing: IconButton(
          icon: const Icon(Icons.more_vert), onPressed: () => _showMenu(peer)),
      onTap: () => connect(context, peer.id),
      onLongPress: () => _showMenu(peer),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: AnimatedBuilder(
        animation: gFFI.recentPeersModel,
        builder: (context, _) {
          final peers = gFFI.recentPeersModel.peers;
          return Column(children: [
            ListTile(
              title: const Text('Быстрый доступ',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              trailing: TextButton(
                  onPressed: _showAll, child: const Text('Показать все')),
            ),
            const Divider(height: 1),
            Expanded(
              child: peers.isEmpty
                  ? const Center(child: Text('Пока нет подключений'))
                  : ListView.separated(
                      itemCount: peers.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) => _row(peers[i]),
                    ),
            ),
          ]);
        },
      ),
    );
  }
}
