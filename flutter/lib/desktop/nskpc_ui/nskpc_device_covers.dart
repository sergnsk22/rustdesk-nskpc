import 'package:flutter/material.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'nskpc_sysinfo.dart';
import 'nskpc_theme.dart';
import 'nskpc_ui_controller.dart';

const String kOptionNskpcDeviceType = 'nskpc-device-type';

class NskpcDeviceCover {
  final String key;
  final String label;
  final String assetPath;
  final IconData icon;
  final List<Color> fallbackGradient;

  const NskpcDeviceCover({
    required this.key,
    required this.label,
    required this.assetPath,
    required this.icon,
    required this.fallbackGradient,
  });
}

class NskpcDeviceCovers {
  NskpcDeviceCovers._();

  /// Увеличивается при смене обложки, чтобы все карточки и «Быстрый доступ» мгновенно перерисовались.
  static final RxInt revision = 0.obs;
  static final Map<String, String> _cache = <String, String>{};

  static const List<NskpcDeviceCover> all = [
    NskpcDeviceCover(
      key: 'desktop',
      label: 'ПК (Windows)',
      assetPath: 'assets/device_covers/desktop.webp',
      icon: Icons.desktop_windows_outlined,
      fallbackGradient: [Color(0xFF1D4E9E), Color(0xFF0A1426)],
    ),
    NskpcDeviceCover(
      key: 'laptop',
      label: 'Ноутбук',
      assetPath: 'assets/device_covers/laptop.webp',
      icon: Icons.laptop_windows_outlined,
      fallbackGradient: [Color(0xFF2152A8), Color(0xFF0A1426)],
    ),
    NskpcDeviceCover(
      key: 'server',
      label: 'Сервер',
      assetPath: 'assets/device_covers/server.webp',
      icon: Icons.dns_outlined,
      fallbackGradient: [Color(0xFF193C7A), Color(0xFF091122)],
    ),
    NskpcDeviceCover(
      key: 'minipc',
      label: 'Мини-ПК',
      assetPath: 'assets/device_covers/minipc.webp',
      icon: Icons.memory_outlined,
      fallbackGradient: [Color(0xFF264980), Color(0xFF0B1424)],
    ),
    NskpcDeviceCover(
      key: 'monoblock',
      label: 'Моноблок',
      assetPath: 'assets/device_covers/monoblock.webp',
      icon: Icons.monitor_outlined,
      fallbackGradient: [Color(0xFF2356A8), Color(0xFF0B1528)],
    ),
    NskpcDeviceCover(
      key: 'workstation',
      label: 'Рабочая станция',
      assetPath: 'assets/device_covers/workstation.webp',
      icon: Icons.developer_board_outlined,
      fallbackGradient: [Color(0xFF393678), Color(0xFF0C1226)],
    ),
    NskpcDeviceCover(
      key: 'nas',
      label: 'NAS / Хранилище',
      assetPath: 'assets/device_covers/nas.webp',
      icon: Icons.storage_outlined,
      fallbackGradient: [Color(0xFF22375E), Color(0xFF0A1220)],
    ),
    NskpcDeviceCover(
      key: 'macbook',
      label: 'MacBook',
      assetPath: 'assets/device_covers/macbook.webp',
      icon: Icons.laptop_mac_outlined,
      fallbackGradient: [Color(0xFF33438E), Color(0xFF0C1226)],
    ),
    NskpcDeviceCover(
      key: 'imac',
      label: 'iMac',
      assetPath: 'assets/device_covers/imac.webp',
      icon: Icons.desktop_mac_outlined,
      fallbackGradient: [Color(0xFF3A448E), Color(0xFF0D1326)],
    ),
    NskpcDeviceCover(
      key: 'linux',
      label: 'Linux',
      assetPath: 'assets/device_covers/linux.webp',
      icon: Icons.terminal_outlined,
      fallbackGradient: [Color(0xFF274A85), Color(0xFF0B1324)],
    ),
    NskpcDeviceCover(
      key: 'gaming',
      label: 'Игровой ПК',
      assetPath: 'assets/device_covers/gaming.webp',
      icon: Icons.sports_esports_outlined,
      fallbackGradient: [Color(0xFF2D337A), Color(0xFF0A1022)],
    ),
    NskpcDeviceCover(
      key: 'office',
      label: 'Офисный ПК',
      assetPath: 'assets/device_covers/office.webp',
      icon: Icons.business_center_outlined,
      fallbackGradient: [Color(0xFF1F4C92), Color(0xFF0A1426)],
    ),
  ];

  static NskpcDeviceCover byKey(String key) {
    for (final item in all) {
      if (item.key == key) return item;
    }
    return all.first;
  }

  static String getSavedKey(String peerId) {
    final cached = _cache[peerId];
    if (cached != null) return cached;
    try {
      final saved = bind
          .mainGetPeerFlutterOptionSync(id: peerId, k: kOptionNskpcDeviceType)
          .trim();
      _cache[peerId] = saved;
      return saved;
    } catch (_) {
      return '';
    }
  }

  static void setSavedKey(String peerId, String? key) {
    final val = (key ?? '').trim();
    _cache[peerId] = val;
    try {
      bind.mainSetPeerFlutterOptionSync(
        id: peerId,
        k: kOptionNskpcDeviceType,
        v: val,
      );
    } catch (_) {}
    revision.value++;
  }

  /// Автоматическое определение типа устройства по SMBIOS (если собран снимок), ОС и имени хоста.
  static String detectKey(Peer peer) {
    final autoChassis = NskpcSysInfoStore.getCachedChassis(peer.id);
    if (autoChassis.isNotEmpty &&
        all.any((c) => c.key == autoChassis)) {
      return autoChassis;
    }
    final platform = peer.platform.toLowerCase();
    final combined =
        '${peer.alias} ${peer.hostname} ${peer.username}'.toLowerCase();

    bool hasAny(List<String> tokens) {
      for (final t in tokens) {
        if (combined.contains(t)) return true;
      }
      return false;
    }

    if (hasAny(['nas', 'synology', 'qnap', 'truenas', 'storage'])) {
      return 'nas';
    }
    if (hasAny([
      'server',
      'srv',
      'msdsrv',
      '-dc',
      'dc0',
      'dc1',
      'sql',
      'ad-',
      'hyperv',
      'esxi',
      'сервер',
    ])) {
      return 'server';
    }
    if (platform.contains('mac')) {
      if (hasAny(['imac', 'macmini', 'mac-mini', 'macpro', 'studio'])) {
        return 'imac';
      }
      return 'macbook';
    }
    if (platform.contains('linux')) {
      return 'linux';
    }
    if (hasAny(['imac'])) return 'imac';
    if (hasAny(['macbook'])) return 'macbook';
    if (hasAny([
      'laptop',
      'notebook',
      'thinkpad',
      'ideapad',
      'zenbook',
      'vivobook',
      'ultrabook',
      'surface',
      'ноут',
      '-nb',
      'nb-',
    ])) {
      return 'laptop';
    }
    if (hasAny(['minipc', 'mini-pc', 'nuc', 'nettop', 'мини'])) {
      return 'minipc';
    }
    if (hasAny(['monoblock', 'all-in-one', 'aio', 'моноблок'])) {
      return 'monoblock';
    }
    if (hasAny(['workstation', 'cad', 'render', 'станц'])) {
      return 'workstation';
    }
    if (hasAny(['gaming', 'game', 'rtx', 'игров'])) {
      return 'gaming';
    }
    if (hasAny([
      'buh',
      'бух',
      'office',
      'офис',
      'kassa',
      'касса',
      'manager',
      'менедж',
      '1c',
      '1с',
    ])) {
      return 'office';
    }
    return 'desktop';
  }

  static NskpcDeviceCover resolve(Peer peer) {
    final saved = getSavedKey(peer.id);
    if (saved.isNotEmpty) {
      return byKey(saved);
    }
    return byKey(detectKey(peer));
  }

  static Future<void> showPickerDialog(
    BuildContext context,
    Peer peer, {
    VoidCallback? onChanged,
  }) async {
    final currentSaved = getSavedKey(peer.id);
    final autoCover = byKey(detectKey(peer));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBlue = NskpcUiController.to.variant.value == NskpcUiVariant.blue;
    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
    final titleName = peer.alias.isNotEmpty
        ? peer.alias
        : (peer.hostname.isNotEmpty ? peer.hostname : peer.id);

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        String selected = currentSaved;
        return StatefulBuilder(
          builder: (ctx, setState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              title: Row(
                children: [
                  Icon(Icons.image_outlined, color: accent, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Тип устройства: $titleName',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 560,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setSavedKey(peer.id, '');
                        onChanged?.call();
                        Navigator.of(ctx).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: selected.isEmpty
                              ? accent.withOpacity(0.12)
                              : (isDark
                                  ? Colors.white.withOpacity(0.05)
                                  : const Color(0xFFF3F6FB)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected.isEmpty
                                ? accent
                                : (isDark
                                    ? Colors.white12
                                    : const Color(0xFFDCE3EE)),
                            width: selected.isEmpty ? 1.6 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.auto_awesome_rounded,
                                size: 18, color: accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Автоопределение (сейчас: ${autoCover.label})',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (selected.isEmpty)
                              Icon(Icons.check_circle_rounded,
                                  size: 18, color: accent),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 360,
                      child: GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.55,
                        ),
                        itemCount: all.length,
                        itemBuilder: (_, index) {
                          final item = all[index];
                          final isSelected = selected == item.key;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () {
                              setState(() => selected = item.key);
                              setSavedKey(peer.id, item.key);
                              onChanged?.call();
                              Navigator.of(ctx).pop();
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? accent
                                      : Colors.white.withOpacity(0.16),
                                  width: isSelected ? 2.4 : 1,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8.5),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.asset(
                                      item.assetPath,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Container(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: item.fallbackGradient,
                                          ),
                                        ),
                                        child: Icon(item.icon,
                                            color: Colors.white70, size: 32),
                                      ),
                                    ),
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        padding: const EdgeInsets.fromLTRB(
                                            8, 14, 8, 6),
                                        decoration: const BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              Color(0xE6080E1B),
                                            ],
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                item.label,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            if (isSelected)
                                              const Icon(
                                                Icons.check_circle_rounded,
                                                color: Colors.white,
                                                size: 15,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Закрыть'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
