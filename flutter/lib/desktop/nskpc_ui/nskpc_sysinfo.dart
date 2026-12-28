import 'dart:convert';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'nskpc_device_covers.dart';
import 'nskpc_theme.dart';
import 'nskpc_ui_controller.dart';

const String kOptionNskpcSysInfo = 'nskpc-sysinfo-v1';
const String kOptionNskpcAutoChassis = 'nskpc-auto-chassis';

class NskpcVolumeInfo {
  final String drive;
  final String label;
  final String fs;
  final double totalGb;
  final double freeGb;
  final double usedGb;
  final double freePct;
  final String alert; // ok | warning | critical

  const NskpcVolumeInfo({
    required this.drive,
    required this.label,
    required this.fs,
    required this.totalGb,
    required this.freeGb,
    required this.usedGb,
    required this.freePct,
    required this.alert,
  });

  factory NskpcVolumeInfo.fromJson(Map<String, dynamic> j) {
    return NskpcVolumeInfo(
      drive: (j['drive'] ?? '').toString(),
      label: (j['label'] ?? '').toString(),
      fs: (j['fs'] ?? '').toString(),
      totalGb: (j['total_gb'] as num?)?.toDouble() ?? 0.0,
      freeGb: (j['free_gb'] as num?)?.toDouble() ?? 0.0,
      usedGb: (j['used_gb'] as num?)?.toDouble() ?? 0.0,
      freePct: (j['free_pct'] as num?)?.toDouble() ?? 0.0,
      alert: (j['alert'] ?? 'ok').toString(),
    );
  }
}

class NskpcDiskInfo {
  final String model;
  final String manufacturer;
  final String serial;
  final String mediaType;
  final String busType;
  final double sizeGb;
  final String health;
  final int? tempC;
  final int? wearPct;
  final int readErrors;
  final int writeErrors;
  final int? powerOnHours;
  final String alert; // ok | warning | critical

  const NskpcDiskInfo({
    required this.model,
    this.manufacturer = '',
    this.serial = '',
    required this.mediaType,
    required this.busType,
    required this.sizeGb,
    required this.health,
    required this.tempC,
    required this.wearPct,
    required this.readErrors,
    required this.writeErrors,
    required this.powerOnHours,
    required this.alert,
  });

  String get displayName {
    final m = model.trim();
    final mfg = manufacturer.trim();
    if (mfg.isNotEmpty && m.isNotEmpty) {
      if (m.toLowerCase().contains(mfg.toLowerCase())) return m;
      return '$mfg $m';
    }
    if (m.isNotEmpty) return m;
    if (mfg.isNotEmpty) return mfg;
    return 'Физический диск';
  }

  bool get isNvme =>
      busType.toUpperCase().contains('NVME') ||
      displayName.toUpperCase().contains('NVME');

  bool get isSsd =>
      mediaType.toUpperCase().contains('SSD') ||
      isNvme ||
      displayName.toUpperCase().contains('SSD');

  bool get isHdd =>
      !isSsd &&
      (mediaType.toUpperCase().contains('HDD') ||
          mediaType.toLowerCase().contains('hard disk'));

  String get typeBadge {
    if (isNvme) return 'NVMe';
    if (isSsd) return 'SSD';
    if (isHdd) return 'HDD';
    return 'DISK';
  }

  factory NskpcDiskInfo.fromJson(Map<String, dynamic> j) {
    return NskpcDiskInfo(
      model: (j['model'] ?? '').toString().trim(),
      manufacturer: (j['manufacturer'] ?? '').toString().trim(),
      serial: (j['serial'] ?? '').toString().trim(),
      mediaType: (j['media_type'] ?? '').toString().trim(),
      busType: (j['bus_type'] ?? '').toString().trim(),
      sizeGb: (j['size_gb'] as num?)?.toDouble() ?? 0.0,
      health: (j['health'] ?? '').toString().trim(),
      tempC: (j['temp_c'] as num?)?.toInt(),
      wearPct: (j['wear_pct'] as num?)?.toInt(),
      readErrors: (j['read_errors'] as num?)?.toInt() ?? 0,
      writeErrors: (j['write_errors'] as num?)?.toInt() ?? 0,
      powerOnHours: (j['power_on_hours'] as num?)?.toInt(),
      alert: (j['alert'] ?? 'ok').toString(),
    );
  }
}

class NskpcSysInfoSnapshot {
  final int collectedAt;
  final String hostname;
  final String osName;
  final String osArch;
  final int uptimeSec;
  final String cpuName;
  final int cpuCores;
  final int cpuThreads;
  final int cpuMhz;
  final double ramTotalGb;
  final List<String> ramModules;
  final String board;
  final String bios;
  final List<String> gpus;
  final String chassis;
  final List<NskpcVolumeInfo> volumes;
  final List<NskpcDiskInfo> disks;
  final String alertLevel; // ok | warning | critical
  final List<String> issues;
  final String rawJson;

  const NskpcSysInfoSnapshot({
    required this.collectedAt,
    required this.hostname,
    required this.osName,
    required this.osArch,
    required this.uptimeSec,
    required this.cpuName,
    required this.cpuCores,
    required this.cpuThreads,
    required this.cpuMhz,
    required this.ramTotalGb,
    required this.ramModules,
    required this.board,
    required this.bios,
    required this.gpus,
    required this.chassis,
    required this.volumes,
    required this.disks,
    required this.alertLevel,
    required this.issues,
    required this.rawJson,
  });

  bool get hasWarning => alertLevel == 'warning' || alertLevel == 'critical';
  bool get isCritical => alertLevel == 'critical';

  static NskpcSysInfoSnapshot? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = json.decode(trimmed);
      if (decoded is! Map<String, dynamic>) return null;
      List<String> asStringList(dynamic v) {
        if (v is List) {
          return v
              .map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList();
        }
        if (v is String && v.isNotEmpty) return [v];
        return const <String>[];
      }

      List<Map<String, dynamic>> asMapList(dynamic v) {
        if (v is List) {
          return v
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (v is Map) {
          return [Map<String, dynamic>.from(v)];
        }
        return const <Map<String, dynamic>>[];
      }

      final ramMods = asStringList(decoded['ram_modules']);
      final gpus = asStringList(decoded['gpus']);
      final issues = asStringList(decoded['issues']);
      final vols = asMapList(decoded['volumes'])
          .map((e) => NskpcVolumeInfo.fromJson(e))
          .toList();
      final disks = asMapList(decoded['disks'])
          .map((e) => NskpcDiskInfo.fromJson(e))
          .toList();

      return NskpcSysInfoSnapshot(
        collectedAt: (decoded['collected_at'] as num?)?.toInt() ?? 0,
        hostname: (decoded['hostname'] ?? '').toString(),
        osName: (decoded['os_name'] ?? '').toString(),
        osArch: (decoded['os_arch'] ?? '').toString(),
        uptimeSec: (decoded['uptime_sec'] as num?)?.toInt() ?? 0,
        cpuName: (decoded['cpu_name'] ?? '').toString(),
        cpuCores: (decoded['cpu_cores'] as num?)?.toInt() ?? 0,
        cpuThreads: (decoded['cpu_threads'] as num?)?.toInt() ?? 0,
        cpuMhz: (decoded['cpu_mhz'] as num?)?.toInt() ?? 0,
        ramTotalGb: (decoded['ram_total_gb'] as num?)?.toDouble() ?? 0.0,
        ramModules: ramMods,
        board: (decoded['board'] ?? '').toString(),
        bios: (decoded['bios'] ?? '').toString(),
        gpus: gpus,
        chassis: (decoded['chassis'] ?? '').toString(),
        volumes: vols,
        disks: disks,
        alertLevel: (decoded['alert_level'] ?? 'ok').toString(),
        issues: issues,
        rawJson: trimmed,
      );
    } catch (_) {
      return null;
    }
  }

  String formattedCollectedAt() {
    if (collectedAt <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(collectedAt * 1000).toLocal();
    String two(int n) => n < 10 ? '0$n' : '$n';
    return '${two(dt.day)}.${two(dt.month)}.${dt.year} ${two(dt.hour)}:${two(dt.minute)}';
  }

  String formattedUptime() {
    if (uptimeSec <= 0) return '—';
    final days = uptimeSec ~/ 86400;
    final hours = (uptimeSec % 86400) ~/ 3600;
    final mins = (uptimeSec % 3600) ~/ 60;
    if (days > 0) return '$days дн. $hours ч. $mins мин.';
    if (hours > 0) return '$hours ч. $mins мин.';
    return '$mins мин.';
  }

  String toPlainTextReport(String peerId) {
    final buf = StringBuffer();
    buf.writeln('=== Отчёт о системе (${hostname.isNotEmpty ? hostname : peerId}) ===');
    buf.writeln('ID: $peerId');
    buf.writeln('Обновлено: ${formattedCollectedAt()}');
    if (osName.isNotEmpty) buf.writeln('ОС: $osName ${osArch.isNotEmpty ? "($osArch)" : ""}');
    if (uptimeSec > 0) buf.writeln('Аптайм: ${formattedUptime()}');
    if (cpuName.isNotEmpty) {
      buf.writeln('Процессор: $cpuName ($cpuCores ядер / $cpuThreads потоков)');
    }
    if (ramTotalGb > 0) {
      buf.writeln('ОЗУ: ${ramTotalGb.toStringAsFixed(1)} ГБ');
      for (final m in ramModules) {
        buf.writeln('  - $m');
      }
    }
    if (board.isNotEmpty) buf.writeln('Материнская плата: $board');
    if (bios.isNotEmpty) buf.writeln('BIOS: $bios');
    if (gpus.isNotEmpty) buf.writeln('Видеокарта: ${gpus.join(', ')}');
    if (volumes.isNotEmpty) {
      buf.writeln('\nРазделы:');
      for (final v in volumes) {
        buf.writeln(
            '  ${v.drive} ${v.label} (${v.fs}): свободно ${v.freeGb.toStringAsFixed(1)} / ${v.totalGb.toStringAsFixed(1)} ГБ (${v.freePct.toStringAsFixed(0)}%) [${v.alert}]');
      }
    }
    if (disks.isNotEmpty) {
      buf.writeln('\nНакопители и SMART:');
      for (final d in disks) {
        final tag = d.isNvme
            ? '[NVMe SSD]'
            : (d.isSsd ? '[SSD]' : (d.isHdd ? '[HDD]' : '[DISK]'));
        final sn = d.serial.isNotEmpty ? ' (S/N: ${d.serial})' : '';
        final extras = <String>[
          if (d.busType.isNotEmpty &&
              !(d.isNvme && d.busType.toUpperCase() == 'NVME'))
            d.busType,
          if (d.sizeGb > 0) '${d.sizeGb.toStringAsFixed(0)} ГБ',
          if (d.health.isNotEmpty) 'SMART: ${d.health}',
          if (d.tempC != null) '${d.tempC} °C',
          if (d.wearPct != null) 'износ ${d.wearPct}%',
          if (d.readErrors > 0 || d.writeErrors > 0)
            'ошибки R:${d.readErrors}/W:${d.writeErrors}',
          if (d.powerOnHours != null) '${d.powerOnHours} ч.',
        ];
        buf.writeln('  $tag ${d.displayName}$sn — ${extras.join(', ')}');
      }
    }
    if (issues.isNotEmpty) {
      buf.writeln('\nОбнаруженные проблемы:');
      for (final issue in issues) {
        buf.writeln('  ! $issue');
      }
    }
    return buf.toString().trim();
  }
}

class NskpcTelemetrySample {
  final int cpu;
  final int ram;
  final int ramUsedMb;
  final int ramTotalMb;
  final int hdd;
  final DateTime updatedAt;

  const NskpcTelemetrySample({
    required this.cpu,
    required this.ram,
    required this.ramUsedMb,
    required this.ramTotalMb,
    required this.hdd,
    required this.updatedAt,
  });

  static NskpcTelemetrySample? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final j = json.decode(trimmed);
      if (j is! Map<String, dynamic>) return null;
      return NskpcTelemetrySample(
        cpu: ((j['cpu'] as num?)?.toInt() ?? 0).clamp(0, 100),
        ram: ((j['ram'] as num?)?.toInt() ?? 0).clamp(0, 100),
        ramUsedMb: (j['ram_used_mb'] as num?)?.toInt() ?? 0,
        ramTotalMb: (j['ram_total_mb'] as num?)?.toInt() ?? 0,
        hdd: ((j['hdd'] as num?)?.toInt() ?? 0).clamp(0, 100),
        updatedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }
}

class _CachedSysInfo {
  final DateTime loadedAt;
  final NskpcSysInfoSnapshot? snapshot;
  _CachedSysInfo(this.loadedAt, this.snapshot);
}

class _CachedChassis {
  final DateTime loadedAt;
  final String value;
  _CachedChassis(this.loadedAt, this.value);
}

class NskpcSysInfoStore {
  NskpcSysInfoStore._();

  static final RxInt revision = 0.obs;
  static final Map<String, _CachedSysInfo> _cache = {};
  static final Map<String, _CachedChassis> _chassisCache = {};
  static final Map<String, Rxn<NskpcTelemetrySample>> _telemetry = {};
  static final Map<String, RxBool> _loading = {};

  static Rxn<NskpcTelemetrySample> telemetryFor(String peerId) {
    return _telemetry.putIfAbsent(peerId, () => Rxn<NskpcTelemetrySample>());
  }

  static RxBool loadingFor(String peerId) {
    return _loading.putIfAbsent(peerId, () => false.obs);
  }

  static NskpcSysInfoSnapshot? getCached(
    String peerId, {
    bool forceReload = false,
  }) {
    final now = DateTime.now();
    final entry = _cache[peerId];
    if (!forceReload && entry != null) {
      final ttl = entry.snapshot == null
          ? const Duration(seconds: 8)
          : const Duration(seconds: 30);
      if (now.difference(entry.loadedAt) < ttl) {
        return entry.snapshot;
      }
    }
    try {
      final raw = bind.mainGetPeerFlutterOptionSync(
        id: peerId,
        k: kOptionNskpcSysInfo,
      );
      final snap = NskpcSysInfoSnapshot.tryParse(raw);
      _cache[peerId] = _CachedSysInfo(now, snap);
      return snap;
    } catch (_) {
      return entry?.snapshot;
    }
  }

  static String getCachedChassis(String peerId) {
    final now = DateTime.now();
    final entry = _chassisCache[peerId];
    if (entry != null &&
        now.difference(entry.loadedAt) < const Duration(seconds: 20)) {
      return entry.value;
    }
    try {
      final val = bind
          .mainGetPeerFlutterOptionSync(
            id: peerId,
            k: kOptionNskpcAutoChassis,
          )
          .trim();
      _chassisCache[peerId] = _CachedChassis(now, val);
      return val;
    } catch (_) {
      return entry?.value ?? '';
    }
  }

  static void saveFromSession(String peerId, String rawJson) {
    final snap = NskpcSysInfoSnapshot.tryParse(rawJson);
    loadingFor(peerId).value = false;
    if (snap == null) return;

    final now = DateTime.now();
    _cache[peerId] = _CachedSysInfo(now, snap);
    try {
      bind.mainSetPeerFlutterOptionSync(
        id: peerId,
        k: kOptionNskpcSysInfo,
        v: rawJson,
      );
      if (snap.chassis.isNotEmpty) {
        _chassisCache[peerId] = _CachedChassis(now, snap.chassis);
        bind.mainSetPeerFlutterOptionSync(
          id: peerId,
          k: kOptionNskpcAutoChassis,
          v: snap.chassis,
        );
      }
    } catch (_) {}
    revision.value++;
    NskpcDeviceCovers.revision.value++;
  }

  static void updateTelemetry(String peerId, String rawJson) {
    final sample = NskpcTelemetrySample.tryParse(rawJson);
    if (sample == null) return;
    telemetryFor(peerId).value = sample;
  }

  static void clearTelemetry(String peerId) {
    _telemetry[peerId]?.value = null;
  }

  static void requestSysInfo(SessionID sessionId, String peerId) {
    loadingFor(peerId).value = true;
    try {
      bind.sessionPeerOption(
        sessionId: sessionId,
        name: 'nskpc-custom-req',
        value: 'nskpc:sysinfo_req',
      );
    } catch (_) {
      loadingFor(peerId).value = false;
    }
  }

  static void requestTelemetry(SessionID sessionId) {
    try {
      bind.sessionPeerOption(
        sessionId: sessionId,
        name: 'nskpc-custom-req',
        value: 'nskpc:telemetry_req',
      );
    } catch (_) {}
  }

  static Color alertColor(String level) {
    switch (level) {
      case 'critical':
        return NskpcColors.statusError;
      case 'warning':
        return NskpcColors.statusConnecting;
      default:
        return NskpcColors.statusReady;
    }
  }

  static String chassisLabel(String key) {
    switch (key) {
      case 'server':
        return 'Сервер';
      case 'laptop':
        return 'Ноутбук';
      case 'monoblock':
        return 'Моноблок';
      case 'minipc':
        return 'Мини-ПК';
      case 'workstation':
        return 'Рабочая станция';
      case 'macbook':
        return 'MacBook';
      case 'linux':
        return 'Linux';
      default:
        return 'Настольный ПК';
    }
  }

  static Widget _buildBsodSection(
      NskpcSysInfoSnapshot snap, Color accent, bool isDark) {
    Map<String, dynamic> j;
    try {
      j = Map<String, dynamic>.from(json.decode(snap.rawJson) as Map);
    } catch (_) {
      return const SizedBox.shrink();
    }
    // Старая версия на удалённом ПК не присылает это поле.
    if (j['bsod'] is! List) return const SizedBox.shrink();
    final list = (j['bsod'] as List).whereType<Map>().toList();
    final error = (j['bsod_error'] ?? '').toString();

    String date(dynamic t) {
      final d = DateTime.fromMillisecondsSinceEpoch(
          ((t as num?)?.toInt() ?? 0) * 1000);
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
    }

    String suspect(Map c) {
      final s = (c['suspect'] ?? '').toString();
      if (s.isEmpty) return 'по дампу не определить';
      return c['by_address'] == true
          ? '$s (адрес сбоя внутри него)'
          : '$s (только след в стеке, не доказательство)';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _buildSectionCard(
        title: 'Синие экраны',
        icon: Icons.report_problem_outlined,
        accent: accent,
        isDark: isDark,
        children: [
          if (error.isNotEmpty) _kvRow('Внимание', error, isDark),
          if (list.isEmpty && error.isEmpty)
            _kvRow('Дампы', 'Не найдены', isDark),
          for (final c in list)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: Text('${date(c['time'])}: ${c['meaning']}',
                  style: const TextStyle(fontSize: 13)),
              subtitle: Text('${c['code']} ${c['name']}',
                  style: const TextStyle(fontSize: 11.5)),
              children: [
                _kvRow('Вероятный виновник', suspect(c), isDark),
                _kvRow('Что проверить', '${c['advice']}', isDark),
                _kvRow('Модули в стеке',
                    (c['stack'] as List? ?? []).join(', '), isDark),
                _kvRow('Параметры',
                    (c['params'] as List? ?? []).join(', '), isDark),
                _kvRow('Файл', '${c['file']}', isDark),
              ],
            ),
        ],
      ),
    );
  }

  static Future<void> showDialogForPeer(
    BuildContext context, {
    required String peerId,
    String? title,
    SessionID? activeSessionId,
    bool canRefresh = false,
  }) async {
    // Always read latest saved snapshot from disk (important across multi-window isolates)
    getCached(peerId, forceReload: true);

    final isBlue = NskpcUiController.to.variant.value == NskpcUiVariant.blue;
    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return Obx(() {
          final _ = revision.value;
          final loading = loadingFor(peerId).value;
          final snap = getCached(peerId);
          final displayTitle = (title != null && title.trim().isNotEmpty)
              ? title.trim()
              : (snap?.hostname.isNotEmpty == true ? snap!.hostname : peerId);

          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
            contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            title: Row(
              children: [
                Icon(
                  snap?.isCritical == true
                      ? Icons.error_outline_rounded
                      : (snap?.hasWarning == true
                          ? Icons.warning_amber_rounded
                          : Icons.computer_rounded),
                  color: snap?.hasWarning == true
                      ? alertColor(snap!.alertLevel)
                      : accent,
                  size: 22,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'О системе: $displayTitle',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (snap != null)
                        Text(
                          activeSessionId != null
                              ? 'Обновлено: ${snap.formattedCollectedAt()}'
                              : 'Из истории подключений · ${snap.formattedCollectedAt()}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w400,
                            color: isDark ? Colors.white54 : Colors.black54,
                          ),
                        ),
                    ],
                  ),
                ),
                if (loading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: accent,
                    ),
                  ),
              ],
            ),
            content: SizedBox(
              width: 580,
              height: snap == null ? 140 : 460,
              child: snap == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 34,
                            color: isDark ? Colors.white38 : Colors.black38,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            loading
                                ? 'Сбор характеристик и данных SMART...'
                                : 'Данные о системе ещё не собраны.\nПодключитесь к этому ПК с новой версией NSKPC Доступ.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: isDark ? Colors.white70 : Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (snap.issues.isNotEmpty) ...[
                            _buildIssuesBanner(snap, isDark),
                            const SizedBox(height: 12),
                          ],
                          _buildSectionCard(
                            title: 'Оборудование и система',
                            icon: Icons.memory_rounded,
                            accent: accent,
                            isDark: isDark,
                            children: [
                              _kvRow('ОС',
                                  '${snap.osName}${snap.osArch.isNotEmpty ? ' (${snap.osArch})' : ''}', isDark),
                              if (snap.uptimeSec > 0)
                                _kvRow('Время работы', snap.formattedUptime(), isDark),
                              _kvRow('Тип корпуса', chassisLabel(snap.chassis), isDark),
                              if (snap.cpuName.isNotEmpty)
                                _kvRow(
                                  'Процессор',
                                  '${snap.cpuName}${snap.cpuCores > 0 ? ' (${snap.cpuCores} яд. / ${snap.cpuThreads} пот.)' : ''}',
                                  isDark,
                                ),
                              if (snap.ramTotalGb > 0)
                                _kvRow(
                                  'ОЗУ',
                                  '${snap.ramTotalGb.toStringAsFixed(1)} ГБ${snap.ramModules.isNotEmpty ? '\n${snap.ramModules.join(' · ')}' : ''}',
                                  isDark,
                                ),
                              if (snap.board.isNotEmpty)
                                _kvRow('Материнская плата', snap.board, isDark),
                              if (snap.bios.isNotEmpty)
                                _kvRow('BIOS', snap.bios, isDark),
                              if (snap.gpus.isNotEmpty)
                                _kvRow('Видеокарта', snap.gpus.join('\n'), isDark),
                            ],
                          ),
                          _buildBsodSection(snap, accent, isDark),
                          if (snap.volumes.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _buildSectionCard(
                              title: 'Логические диски',
                              icon: Icons.folder_copy_outlined,
                              accent: accent,
                              isDark: isDark,
                              children: snap.volumes
                                  .map((v) => _buildVolumeRow(v, isDark))
                                  .toList(),
                            ),
                          ],
                          if (snap.disks.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            _buildSectionCard(
                              title: 'Физические накопители и SMART',
                              icon: Icons.storage_rounded,
                              accent: accent,
                              isDark: isDark,
                              children: snap.disks
                                  .map((d) => _buildDiskRow(d, isDark))
                                  .toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
            actions: [
              if (snap != null)
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: snap.toPlainTextReport(peerId)),
                    );
                    showToast('Отчёт скопирован в буфер обмена');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Копировать отчёт'),
                ),
              if (canRefresh && activeSessionId != null)
                TextButton.icon(
                  onPressed: loading
                      ? null
                      : () => requestSysInfo(activeSessionId, peerId),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Обновить'),
                ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Закрыть'),
              ),
            ],
          );
        });
      },
    );
  }

  static Widget _buildIssuesBanner(NskpcSysInfoSnapshot snap, bool isDark) {
    final c = alertColor(snap.alertLevel);
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.withOpacity(isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withOpacity(0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                snap.isCritical
                    ? Icons.error_outline_rounded
                    : Icons.warning_amber_rounded,
                size: 18,
                color: c,
              ),
              const SizedBox(width: 6),
              Text(
                snap.isCritical
                    ? 'Обнаружены критические проблемы с дисками'
                    : 'Внимание: обнаружены предупреждения по дискам',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: c,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...snap.issues.map(
            (issue) => Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '• $issue',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white : const Color(0xFF1F2430),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required Color accent,
    required bool isDark,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withOpacity(0.04) : const Color(0xFFF6F8FC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? Colors.white12 : const Color(0xFFE0E7F1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF1B2433),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  static Widget _kvRow(String label, String value, bool isDark) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.white54 : const Color(0xFF627084),
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 12.2,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.white : const Color(0xFF1B2433),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildVolumeRow(NskpcVolumeInfo v, bool isDark) {
    final usedRatio = v.totalGb > 0 ? (v.usedGb / v.totalGb).clamp(0.0, 1.0) : 0.0;
    final barColor = v.alert == 'ok' ? NskpcColors.bluePrimary : alertColor(v.alert);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${v.drive}${v.label.isNotEmpty ? ' (${v.label})' : ''}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF1B2433),
                ),
              ),
              if (v.fs.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  v.fs,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.white54 : Colors.black45,
                  ),
                ),
              ],
              const Spacer(),
              Text(
                'Свободно ${v.freeGb.toStringAsFixed(1)} ГБ из ${v.totalGb.toStringAsFixed(1)} ГБ (${v.freePct.toStringAsFixed(0)}%)',
                style: TextStyle(
                  fontSize: 11.8,
                  fontWeight: v.alert == 'ok' ? FontWeight.w500 : FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: v.alert == 'ok'
                      ? (isDark ? Colors.white70 : const Color(0xFF475467))
                      : alertColor(v.alert),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: usedRatio,
              minHeight: 7,
              backgroundColor:
                  isDark ? Colors.white12 : const Color(0xFFDCE4F0),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildDiskRow(NskpcDiskInfo d, bool isDark) {
    final c = alertColor(d.alert);
    final IconData driveIcon;
    final Color badgeColor;
    if (d.isNvme) {
      driveIcon = Icons.bolt_rounded;
      badgeColor = const Color(0xFF6366F1);
    } else if (d.isSsd) {
      driveIcon = Icons.memory_rounded;
      badgeColor = const Color(0xFF0EA5E9);
    } else if (d.isHdd) {
      driveIcon = Icons.album_rounded;
      badgeColor = const Color(0xFF64748B);
    } else {
      driveIcon = Icons.storage_rounded;
      badgeColor = const Color(0xFF64748B);
    }
    final effectiveBadgeColor = d.alert == 'ok' ? badgeColor : c;

    final chips = <String>[
      if (d.busType.isNotEmpty &&
          !(d.isNvme && d.busType.toUpperCase() == 'NVME'))
        d.busType,
      if (d.sizeGb > 0) '${d.sizeGb.toStringAsFixed(0)} ГБ',
      if (d.health.isNotEmpty) 'SMART: ${d.health}',
      if (d.tempC != null) '${d.tempC} °C',
      if (d.wearPct != null) 'Износ: ${d.wearPct}%',
      if (d.readErrors > 0 || d.writeErrors > 0)
        'Ошибки R:${d.readErrors} / W:${d.writeErrors}',
      if (d.powerOnHours != null) 'Наработка: ${d.powerOnHours} ч.',
    ];

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: d.alert == 'ok'
            ? (isDark ? Colors.white.withOpacity(0.03) : Colors.white)
            : c.withOpacity(isDark ? 0.15 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: d.alert == 'ok'
              ? (isDark ? Colors.white10 : const Color(0xFFE3E9F2))
              : c.withOpacity(0.45),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: effectiveBadgeColor.withOpacity(isDark ? 0.20 : 0.11),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: effectiveBadgeColor.withOpacity(isDark ? 0.42 : 0.28),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  driveIcon,
                  size: 18,
                  color: effectiveBadgeColor,
                ),
                const SizedBox(height: 1),
                Text(
                  d.typeBadge,
                  style: TextStyle(
                    fontSize: 8.5,
                    height: 1.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    color: effectiveBadgeColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SelectableText(
                        d.displayName,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color:
                              isDark ? Colors.white : const Color(0xFF1B2433),
                        ),
                      ),
                    ),
                  ],
                ),
                if (d.serial.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  SelectableText(
                    'S/N: ${d.serial}',
                    style: TextStyle(
                      fontSize: 11,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color:
                          isDark ? Colors.white54 : const Color(0xFF627084),
                    ),
                  ),
                ],
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: chips
                        .map(
                          (text) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withOpacity(0.08)
                                  : const Color(0xFFEEF3FA),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              text,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF344054),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}