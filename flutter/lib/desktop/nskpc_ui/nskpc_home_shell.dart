import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/autocomplete.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/widgets/material_mod_popup_menu.dart'
    as mod_menu;
import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import 'nskpc_blue_layout.dart';
import 'nskpc_purple_layout.dart';
import 'nskpc_theme.dart';
import 'nskpc_ui_controller.dart';

/// Общий контейнер главного экрана NSKPC Доступ.
/// Держит всю логику подключения, WindowListener, автодополнение и статус службы,
/// а рендер делегирует выбранному варианту (Фиолетовый / Синий) без потери состояния.
class NskpcHomeShell extends StatefulWidget {
  final Widget Function(BuildContext context) helpCardsBuilder;

  const NskpcHomeShell({
    Key? key,
    required this.helpCardsBuilder,
  }) : super(key: key);

  @override
  State<NskpcHomeShell> createState() => NskpcHomeShellState();
}

class NskpcHomeShellState extends State<NskpcHomeShell> with WindowListener {
  static bool _legacyNoticeCheckedInSession = false;

  final IDTextEditingController idController = IDTextEditingController();
  final TextEditingController idEditingController = TextEditingController();
  final FocusNode idFocusNode = FocusNode();
  final RxBool idInputFocused = false.obs;
  final RxString appVersion = version.obs;
  final AllPeersLoader allPeersLoader = AllPeersLoader();

  Iterable<Peer> autocompleteOpts = const Iterable<Peer>.empty();
  bool isWindowMinimized = false;
  Timer? _statusTimer;

  late final RxBool svcStopped;

  @override
  void initState() {
    super.initState();
    svcStopped = Get.isRegistered<RxBool>(tag: 'stop-service')
        ? Get.find<RxBool>(tag: 'stop-service')
        : false.obs;

    allPeersLoader.init(setState);
    idFocusNode.addListener(_onFocusChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (idController.text.isEmpty) {
        final lastRemoteId = await bind.mainGetLastRemoteId();
        if (mounted && lastRemoteId != idController.id) {
          setState(() {
            idController.id = lastRemoteId;
          });
        }
      }
      if (appVersion.value.isEmpty) {
        try {
          final v = await bind.mainGetVersion();
          if (mounted && v.isNotEmpty) {
            appVersion.value = v;
          }
        } catch (_) {}
      }
      await _checkLegacyMigrationNotice();
    });

    if (Get.isRegistered<TextEditingController>()) {
      Get.delete<TextEditingController>();
    }
    if (Get.isRegistered<IDTextEditingController>()) {
      Get.delete<IDTextEditingController>();
    }
    Get.put<TextEditingController>(idEditingController);
    Get.put<IDTextEditingController>(idController);

    windowManager.addListener(this);

    _statusTimer = periodic_immediate(const Duration(seconds: 1), () async {
      await _updateConnectStatus();
    });
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    windowManager.removeListener(this);
    allPeersLoader.clear();
    idFocusNode.removeListener(_onFocusChanged);
    idFocusNode.dispose();
    idEditingController.dispose();
    idController.dispose();
    if (Get.isRegistered<IDTextEditingController>()) {
      Get.delete<IDTextEditingController>();
    }
    if (Get.isRegistered<TextEditingController>()) {
      Get.delete<TextEditingController>();
    }
    super.dispose();
  }

  Future<void> _updateConnectStatus() async {
    try {
      final status =
          jsonDecode(await bind.mainGetConnectStatus()) as Map<String, dynamic>;
      final statusNum = status['status_num'] as int;
      if (statusNum == 0) {
        stateGlobal.svcStatus.value = SvcStatus.connecting;
      } else if (statusNum == -1) {
        stateGlobal.svcStatus.value = SvcStatus.notReady;
      } else if (statusNum == 1) {
        stateGlobal.svcStatus.value = SvcStatus.ready;
      } else {
        stateGlobal.svcStatus.value = SvcStatus.notReady;
      }
      try {
        stateGlobal.videoConnCount.value = status['video_conn_count'] as int;
      } catch (_) {}
    } catch (_) {}
  }

  void _onFocusChanged() {
    idInputFocused.value = idFocusNode.hasFocus;
    if (idFocusNode.hasFocus) {
      if (allPeersLoader.needLoad) {
        allPeersLoader.getAllPeers();
      }
      final textLength = idEditingController.value.text.length;
      idEditingController.selection =
          TextSelection(baseOffset: 0, extentOffset: textLength);
    }
  }

  @override
  void onWindowEvent(String eventName) {
    super.onWindowEvent(eventName);
    if (eventName == 'minimize') {
      isWindowMinimized = true;
    } else if (eventName == 'maximize' || eventName == 'restore') {
      if (isWindowMinimized && isWindows) {
        Get.forceAppUpdate();
      }
      isWindowMinimized = false;
    }
  }

  @override
  void onWindowEnterFullScreen() {
    stateGlobal.resizeEdgeSize.value = 0;
  }

  @override
  void onWindowLeaveFullScreen() {
    stateGlobal.resizeEdgeSize.value = stateGlobal.isMaximized.isTrue
        ? kMaximizeEdgeSize
        : windowResizeEdgeSize;
  }

  @override
  void onWindowClose() {
    super.onWindowClose();
    bind.mainOnMainWindowClose();
  }

  void onConnect({
    bool isFileTransfer = false,
    bool isViewCamera = false,
    bool isTerminal = false,
    bool isTcpTunneling = false,
  }) {
    final id = idController.id;
    connect(
      context,
      id,
      isFileTransfer: isFileTransfer,
      isViewCamera: isViewCamera,
      isTerminal: isTerminal,
      isTcpTunneling: isTcpTunneling,
    );
  }

  void copyText(String text) {
    if (text.trim().isEmpty || text.trim() == '-') return;
    Clipboard.setData(ClipboardData(text: text));
    showToast(translate('Copied'));
  }

  Future<void> openUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String get dynamicVersionText {
    final v = appVersion.value.isNotEmpty ? appVersion.value : version;
    if (v.isNotEmpty) {
      return v.startsWith('v') ? v : 'v$v';
    }
    return '';
  }

  Color statusColor() {
    if (svcStopped.value ||
        stateGlobal.svcStatus.value == SvcStatus.connecting) {
      return NskpcColors.statusConnecting;
    }
    if (stateGlobal.svcStatus.value == SvcStatus.ready) {
      return NskpcColors.statusReady;
    }
    return NskpcColors.statusError;
  }

  String statusLabel({bool verboseReady = false}) {
    if (svcStopped.value) {
      return translate('Service is not running');
    }
    if (stateGlobal.svcStatus.value == SvcStatus.connecting) {
      return translate('connecting_status');
    }
    if (stateGlobal.svcStatus.value == SvcStatus.notReady) {
      return translate('not_ready_status');
    }
    return verboseReady ? 'Готов к подключению' : translate('Ready');
  }

  Iterable<Peer> buildAutocompleteOptions(TextEditingValue textEditingValue,
      {bool allowEmptyAll = false}) {
    if (textEditingValue.text.isEmpty && !allowEmptyAll) {
      autocompleteOpts = const Iterable<Peer>.empty();
      return autocompleteOpts;
    }
    if (allPeersLoader.peers.isEmpty && !allPeersLoader.isPeersLoaded) {
      allPeersLoader.getAllPeers();
      autocompleteOpts = [
        Peer(
          id: '',
          username: '',
          hostname: '',
          alias: '',
          platform: '',
          tags: [],
          hash: '',
          password: '',
          forceAlwaysRelay: false,
          rdpPort: '',
          rdpUsername: '',
          loginName: '',
          device_group_name: '',
          note: '',
        ),
      ];
      return autocompleteOpts;
    }

    if (textEditingValue.text.isEmpty && allowEmptyAll) {
      autocompleteOpts = allPeersLoader.peers.take(8).toList();
      allPeersLoader.queryOnlines(autocompleteOpts);
      return autocompleteOpts;
    }

    String textWithoutSpaces = textEditingValue.text.replaceAll(' ', '');
    String queryText = int.tryParse(textWithoutSpaces) != null
        ? textWithoutSpaces
        : textEditingValue.text;
    final textToFind = queryText.toLowerCase();
    autocompleteOpts = allPeersLoader.peers
        .where((peer) =>
            peer.id.toLowerCase().contains(textToFind) ||
            peer.username.toLowerCase().contains(textToFind) ||
            peer.hostname.toLowerCase().contains(textToFind) ||
            peer.alias.toLowerCase().contains(textToFind))
        .toList();
    allPeersLoader.queryOnlines(autocompleteOpts);
    return autocompleteOpts;
  }

  Widget buildAutocompleteOptionsView(
    BuildContext context,
    AutocompleteOnSelected<Peer> onSelected,
    Iterable<Peer> options, {
    double maxWidth = 360,
  }) {
    options = autocompleteOpts;
    double maxHeight = options.length * 52.0;
    if (options.length == 1) maxHeight = 56;
    maxHeight = maxHeight.clamp(56.0, 220.0);

    return Align(
      alignment: Alignment.topLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Material(
            elevation: 4,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: maxHeight,
                maxWidth: maxWidth,
              ),
              child: allPeersLoader.peers.isEmpty &&
                      !allPeersLoader.isPeersLoaded
                  ? const SizedBox(
                      height: 72,
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      shrinkWrap: true,
                      children: options
                          .map((peer) => AutocompletePeerTile(
                                onSelect: () => onSelected(peer),
                                peer: peer,
                              ))
                          .toList(),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  MenuEntrySubMenu<String> _requestApprovalMenu(BuildContext context) {
    MenuEntryButton<String> action(
      String title, {
      bool isFileTransfer = false,
      bool isViewCamera = false,
      bool isTerminal = false,
      bool isTcpTunneling = false,
    }) =>
        MenuEntryButton<String>(
          childBuilder: (style) => Text(translate(title), style: style),
          proc: () => connect(
            context,
            idController.id,
            loginMethod: 'request-approval',
            isFileTransfer: isFileTransfer,
            isViewCamera: isViewCamera,
            isTerminal: isTerminal,
            isTcpTunneling: isTcpTunneling,
          ),
          padding: EdgeInsets.symmetric(horizontal: kDesktopMenuPadding.left),
          dismissOnClicked: true,
        );

    return MenuEntrySubMenu<String>(
      text: translate('Request approval'),
      dismissParentOnCanceled: true,
      padding: EdgeInsets.symmetric(horizontal: kDesktopMenuPadding.left),
      arrowScale: MenuConfig.iconScale,
      entries: [
        action('Connect'),
        action('Transfer file', isFileTransfer: true),
        if (!isViewCameraMenuHidden())
          action('View camera', isViewCamera: true),
        if (!isTerminalMenuHidden())
          action('${translate('Terminal')} (beta)', isTerminal: true),
        if (isDesktop && !isTcpTunnelingMenuHidden())
          action('TCP tunneling', isTcpTunneling: true),
      ],
    );
  }

  /// Выпадающее меню режимов подключения (передача файлов, камера, терминал, туннель и т.д.).
  Future<void> showConnectModeMenu(
      BuildContext context, Offset globalPos) async {
    final x = globalPos.dx;
    final y = globalPos.dy;
    final items = [
      ('Transfer file', () => onConnect(isFileTransfer: true)),
      if (!isViewCameraMenuHidden())
        ('View camera', () => onConnect(isViewCamera: true)),
      if (!isTerminalMenuHidden())
        ('${translate('Terminal')} (beta)', () => onConnect(isTerminal: true)),
      if (isDesktop && !isTcpTunnelingMenuHidden())
        ('TCP tunneling', () => onConnect(isTcpTunneling: true)),
    ]
        .map<MenuEntryBase<String>>(
          (e) => MenuEntryButton<String>(
            childBuilder: (TextStyle? style) => Text(
              translate(e.$1),
              style: style,
            ),
            proc: () => e.$2(),
            padding:
                EdgeInsets.symmetric(horizontal: kDesktopMenuPadding.left),
            dismissOnClicked: true,
          ),
        )
        .followedBy([
          MenuEntryDivider<String>(),
          _requestApprovalMenu(context),
        ])
        .map((e) => e.build(
              context,
              const MenuConfig(
                commonColor: CustomPopupMenuTheme.commonColor,
                height: CustomPopupMenuTheme.height,
                dividerHeight: CustomPopupMenuTheme.dividerHeight,
              ),
            ))
        .expand((i) => i)
        .toList();

    await mod_menu.showMenu(
      context: context,
      position: RelativeRect.fromLTRB(x, y, x, y),
      items: items,
      elevation: 8,
    );
  }

  Future<void> _checkLegacyMigrationNotice() async {
    if (_legacyNoticeCheckedInSession) return;
    _legacyNoticeCheckedInSession = true;
    try {
      final legacyApp =
          (await bind.mainGetCommon(key: 'nskpc-legacy-migrated')).trim();
      if (legacyApp.isEmpty || !mounted) return;
      await bind.mainSetCommon(key: 'nskpc-clear-legacy-migrated', value: '');
      if (!mounted) return;
      _showLegacyMigrationDialog(legacyApp);
    } catch (_) {}
  }

  void _showLegacyMigrationDialog(String legacyApp) {
    final isBlue = NskpcUiController.to.variant.value == NskpcUiVariant.blue;
    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded,
                color: NskpcColors.statusConnecting, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Обнаружена предыдущая версия',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'На этом компьютере обнаружена старая версия ($legacyApp). Ваш прежний ID автоматически перенесён в ${NskpcBrand.appTitle}.',
                style: const TextStyle(fontSize: 13.5, height: 1.45),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NskpcColors.statusConnecting.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: NskpcColors.statusConnecting.withOpacity(0.35),
                  ),
                ),
                child: const Text(
                  'Не запускайте старую и новую версии одновременно — из-за одинакового ID между ними возникнет конфликт подключений. Остановите или удалите старую версию.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
            ),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  /// Диалог «О программе» с атрибуцией AGPL-3.0 / «Основано на RustDesk».
  void showAboutNskpcDialog(BuildContext context) {
    final ver = dynamicVersionText;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final isDark = theme.brightness == Brightness.dark;
        final mutedColor =
            isDark ? Colors.white.withOpacity(0.65) : const Color(0xFF5A6577);
        final cardBg =
            isDark ? Colors.white.withOpacity(0.05) : const Color(0xFFF4F7FB);
        final cardBorder =
            isDark ? Colors.white.withOpacity(0.08) : const Color(0xFFE3EAF3);

        return Dialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/icon.png',
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: NskpcColors.bluePrimary.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.desktop_windows_rounded,
                              color: NskpcColors.bluePrimary,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    NskpcBrand.appTitle,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (ver.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: NskpcColors.bluePrimary
                                          .withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      ver,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: NskpcColors.bluePrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              NskpcBrand.businessSlogan,
                              style: TextStyle(fontSize: 12.5, color: mutedColor),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    NskpcBrand.companySubtitle,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                      color: mutedColor,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '${NskpcBrand.basedOnRustDesk}, Copyright \u00A9 Purslane Tech Pte. Ltd.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          NskpcBrand.licenseNotice,
                          style: TextStyle(fontSize: 11.5, color: mutedColor),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      InkWell(
                        onTap: () => openUrl(NskpcBrand.siteMainUrl),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: NskpcColors.bluePrimary.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.language_rounded,
                                  size: 15, color: NskpcColors.bluePrimary),
                              SizedBox(width: 6),
                              Text(
                                NskpcBrand.siteMainLabel,
                                style: TextStyle(
                                  color: NskpcColors.bluePrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                              ),
                              SizedBox(width: 4),
                              Icon(Icons.open_in_new_rounded,
                                  size: 13, color: NskpcColors.bluePrimary),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (!bind.isDisableSettings()) ...[
                        TextButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            DesktopTabPage.onAddSetting();
                          },
                          child: Text(translate('Settings')),
                        ),
                        const SizedBox(width: 6),
                      ],
                      ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: NskpcColors.bluePrimary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 10),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Text(translate('OK')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Диалог «Помощь» (контакты поддержки и быстрый переход на сайт).
  void showHelpDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(
          children: [
            Icon(Icons.help_outline_rounded,
                color: NskpcColors.bluePrimary, size: 22),
            SizedBox(width: 8),
            Text(
              'Помощь и поддержка',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: const SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Чтобы специалист подключился к вашему компьютеру, сообщите ему ваш ID и одноразовый пароль из левой панели.',
                style: TextStyle(fontSize: 13, height: 1.4),
              ),
              SizedBox(height: 12),
              Text(
                'Техническая поддержка NSKPC:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => openUrl(NskpcBrand.siteMainUrl),
            child: const Text('Открыть nskpc.ru'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: NskpcColors.bluePrimary,
              foregroundColor: Colors.white,
            ),
            child: Text(translate('Close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final uiCtrl = NskpcUiController.to;
    return Obx(() {
      if (uiCtrl.variant.value == NskpcUiVariant.blue) {
        return NskpcBlueLayout(
          shell: this,
          helpCardsBuilder: widget.helpCardsBuilder,
        );
      }
      return NskpcPurpleLayout(
        shell: this,
        helpCardsBuilder: widget.helpCardsBuilder,
      );
    });
  }
}
