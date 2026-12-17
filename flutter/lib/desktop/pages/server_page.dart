// original cm window in Sciter version.

import 'dart:async';
import 'dart:math';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/audio_input.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/cm_file_model.dart';
import 'package:flutter_hbb/utils/platform_channel.dart';
import 'package:get/get.dart';
import 'package:percent_indicator/linear_percent_indicator.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../common.dart';
import '../../common/widgets/chat_page.dart';
import '../../models/file_model.dart';
import '../../models/platform_model.dart';
import '../../models/server_model.dart';
import '../nskpc_ui/nskpc_theme.dart';
import '../nskpc_ui/nskpc_ui_controller.dart';

/// Set only by this window's own close control, and only once the user has confirmed. Any other
/// way the window can go - a session logout closing every window, the window manager, a native
/// title-bar button this app does not draw - leaves it false, which is the honest answer:
/// nothing in that close says who asked for it. It lives at file scope because the control that
/// sets it (`ConnectionManagerState`) and the handler that reads it (`_DesktopServerPageState`)
/// are different widgets.
bool _cmClosedByOperator = false;

class DesktopServerPage extends StatefulWidget {
  const DesktopServerPage({Key? key}) : super(key: key);

  @override
  State<DesktopServerPage> createState() => _DesktopServerPageState();
}

class _DesktopServerPageState extends State<DesktopServerPage>
    with WindowListener, AutomaticKeepAliveClientMixin {
  final tabController = gFFI.serverModel.tabController;

  _DesktopServerPageState() {
    gFFI.ffiModel.updateEventListener(gFFI.sessionId, "");
    Get.put<DesktopTabController>(tabController);
    tabController.onRemoved = (_, id) {
      onRemoveId(id);
    };
  }

  @override
  void initState() {
    windowManager.addListener(this);
    super.initState();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowClose() {
    // Other platforms keep the old behaviour exactly: the ambiguity this guards against is a
    // Linux session logout, which closes every window in the session.
    final byOperator = _cmClosedByOperator || !isLinux;
    Future.wait([gFFI.serverModel.closeAll(byOperator: byOperator), gFFI.close()]).then((_) {
      if (isMacOS) {
        RdPlatformChannel.instance.terminate();
      } else {
        windowManager.setPreventClose(false);
        windowManager.close();
      }
    });
    super.onWindowClose();
  }

  void onRemoveId(String id) {
    if (tabController.state.value.tabs.isEmpty) {
      windowManager.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: gFFI.serverModel),
        ChangeNotifierProvider.value(value: gFFI.chatModel),
      ],
      child: Consumer<ServerModel>(
        builder: (context, serverModel, child) {
          final body = Scaffold(
            backgroundColor: Theme.of(context).colorScheme.background,
            body: ConnectionManager(),
          );
          return isLinux
              ? buildVirtualWindowFrame(context, body)
              : workaroundWindowBorder(
                  context,
                  Container(
                    decoration: BoxDecoration(
                        border:
                            Border.all(color: MyTheme.color(context).border!)),
                    child: body,
                  ));
        },
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class ConnectionManager extends StatefulWidget {
  @override
  State<StatefulWidget> createState() => ConnectionManagerState();
}

class ConnectionManagerState extends State<ConnectionManager>
    with WidgetsBindingObserver {
  final RxBool _controlPageBlock = false.obs;
  final RxBool _sidePageBlock = false.obs;

  ConnectionManagerState() {
    gFFI.serverModel.tabController.onSelected = (client_id_str) {
      final client_id = int.tryParse(client_id_str);
      if (client_id != null) {
        final client =
            gFFI.serverModel.clients.firstWhereOrNull((e) => e.id == client_id);
        if (client != null) {
          gFFI.chatModel.changeCurrentKey(MessageKey(client.peerId, client.id));
          if (client.unreadChatMessageCount.value > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              client.unreadChatMessageCount.value = 0;
              gFFI.chatModel.showChatPage(MessageKey(client.peerId, client.id));
            });
          }
          windowManager.setTitle(getWindowNameWithId(client.peerId));
          gFFI.cmFileModel.updateCurrentClientId(client.id);
        }
      }
    };
    gFFI.chatModel.isConnManager = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      if (!allowRemoteCMModification()) {
        shouldBeBlocked(_controlPageBlock, null);
        shouldBeBlocked(_sidePageBlock, null);
      }
    }
  }

  @override
  void initState() {
    gFFI.serverModel.updateClientState();
    WidgetsBinding.instance.addObserver(this);
    super.initState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final serverModel = Provider.of<ServerModel>(context);
    pointerHandler(PointerEvent e) {
      if (serverModel.cmHiddenTimer != null) {
        serverModel.cmHiddenTimer!.cancel();
        serverModel.cmHiddenTimer = null;
        debugPrint("CM hidden timer has been canceled");
      }
    }

    return serverModel.clients.isEmpty
        ? Column(
            children: [
              buildTitleBar(),
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      loadIcon(46),
                      const SizedBox(height: 12),
                      Text(
                        NskpcBrand.appTitle,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white
                              : const Color(0xFF1B2433),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Ожидание подключения...',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white60
                              : const Color(0xFF627084),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: _nskpcCmAccent(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          )
        : Listener(
            onPointerDown: pointerHandler,
            onPointerMove: pointerHandler,
            child: DesktopTab(
              showTitle: false,
              showMaximize: false,
              showMinimize: true,
              showClose: true,
              onWindowCloseButton: handleWindowCloseButton,
              controller: serverModel.tabController,
              selectedBorderColor: _nskpcCmAccent(),
              maxLabelWidth: 100,
              tail: null, //buildScrollJumper(),
              tabBuilder: (key, icon, label, themeConf) {
                final client = serverModel.clients
                    .firstWhereOrNull((client) => client.id.toString() == key);
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Tooltip(
                        message: key,
                        waitDuration: Duration(seconds: 1),
                        child: label),
                    unreadMessageCountBuilder(client?.unreadChatMessageCount)
                        .marginOnly(left: 4),
                  ],
                );
              },
              pageViewBuilder: (pageView) => LayoutBuilder(
                builder: (context, constrains) {
                  var borderWidth = 0.0;
                  if (constrains.maxWidth >
                      kConnectionManagerWindowSizeClosedChat.width) {
                    borderWidth = kConnectionManagerWindowSizeOpenChat.width -
                        constrains.maxWidth;
                  } else {
                    borderWidth = kConnectionManagerWindowSizeClosedChat.width -
                        constrains.maxWidth;
                  }
                  if (borderWidth < 0 || borderWidth > 50) {
                    borderWidth = 0;
                  }
                  final realClosedWidth =
                      kConnectionManagerWindowSizeClosedChat.width -
                          borderWidth;
                  final realChatPageWidth =
                      constrains.maxWidth - realClosedWidth;
                  final row = Row(children: [
                    if (constrains.maxWidth >
                        kConnectionManagerWindowSizeClosedChat.width)
                      Consumer<ChatModel>(
                          builder: (_, model, child) => SizedBox(
                                width: realChatPageWidth,
                                child: allowRemoteCMModification()
                                    ? buildSidePage()
                                    : buildRemoteBlock(
                                        child: buildSidePage(),
                                        block: _sidePageBlock,
                                        mask: true),
                              )),
                    SizedBox(
                        width: realClosedWidth,
                        child: SizedBox(
                            width: realClosedWidth,
                            child: allowRemoteCMModification()
                                ? pageView
                                : buildRemoteBlock(
                                    child: _buildKeyEventBlock(pageView),
                                    block: _controlPageBlock,
                                    mask: false,
                                  ))),
                  ]);
                  return Container(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: row,
                  );
                },
              ),
            ),
          );
  }

  Widget buildSidePage() {
    final selected = gFFI.serverModel.tabController.state.value.selected;
    if (selected < 0 || selected >= gFFI.serverModel.clients.length) {
      return Offstage();
    }
    final clientType = gFFI.serverModel.clients[selected].type_();
    if (clientType == ClientType.file) {
      return _FileTransferLogPage();
    } else {
      return ChatPage(type: ChatPageType.desktopCM);
    }
  }

  Widget _buildKeyEventBlock(Widget child) {
    return ExcludeFocus(child: child, excluding: true);
  }

  Widget buildTitleBar() {
    return SizedBox(
      height: kDesktopRemoteTabBarHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const _AppIcon(),
          Expanded(
            child: GestureDetector(
              onPanStart: (d) {
                windowManager.startDragging();
              },
              child: Container(
                color: Theme.of(context).colorScheme.background,
              ),
            ),
          ),
          const SizedBox(
            width: 4.0,
          ),
          const _CloseButton()
        ],
      ),
    );
  }

  Widget buildScrollJumper() {
    final offstage = gFFI.serverModel.clients.length < 2;
    final sc = gFFI.serverModel.tabController.state.value.scrollController;
    return Offstage(
        offstage: offstage,
        child: Row(
          children: [
            ActionIcon(
                icon: Icons.arrow_left, iconSize: 22, onTap: sc.backward),
            ActionIcon(
                icon: Icons.arrow_right, iconSize: 22, onTap: sc.forward),
          ],
        ));
  }

  Future<bool> handleWindowCloseButton() async {
    var tabController = gFFI.serverModel.tabController;
    final connLength = tabController.length;
    if (connLength <= 1) {
      _cmClosedByOperator = true;
      windowManager.close();
      return true;
    } else {
      final bool res;
      if (!option2bool(kOptionEnableConfirmClosingTabs,
          bind.mainGetLocalOption(key: kOptionEnableConfirmClosingTabs))) {
        res = true;
      } else {
        res = await closeConfirmDialog();
      }
      if (res) {
        // After the dialog, never before it: an external close while it is open must not
        // inherit an intent the user had not expressed yet.
        _cmClosedByOperator = true;
        windowManager.close();
      }
      return res;
    }
  }
}

bool _nskpcCmIsBlue() {
  try {
    return NskpcUiController.to.variant.value == NskpcUiVariant.blue;
  } catch (_) {
    return false;
  }
}

Color _nskpcCmAccent() =>
    _nskpcCmIsBlue() ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;

Widget buildConnectionCard(Client client) {
  return Consumer<ServerModel>(
    builder: (context, value, child) => Obx(() {
      final _ = NskpcUiController.to.variant.value;
      final isCompact = client.type_() == ClientType.file ||
          client.type_() == ClientType.portForward ||
          client.type_() == ClientType.terminal ||
          client.disconnected;
      return Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        key: ValueKey(client.id),
        children: [
          _CmHeader(client: client),
          if (!isCompact) ...[
            const SizedBox(height: 10),
            _PrivilegeBoard(client: client),
          ],
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: _CmControlPanel(client: client),
            ),
          ),
        ],
      ).paddingSymmetric(vertical: 6.0, horizontal: 12.0);
    }),
  );
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 6.0),
      child: loadIcon(24),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () {
        windowManager.close();
      },
      icon: const Icon(
        IconFont.close,
        size: 16,
      ),
      splashColor: Colors.transparent,
      hoverColor: Colors.transparent,
    );
  }
}

class _CmHeader extends StatefulWidget {
  final Client client;

  const _CmHeader({Key? key, required this.client}) : super(key: key);

  @override
  State<_CmHeader> createState() => _CmHeaderState();
}

class _CmHeaderState extends State<_CmHeader>
    with AutomaticKeepAliveClientMixin {
  Client get client => widget.client;

  final _time = 0.obs;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (client.authorized && !client.disconnected) {
        _time.value = _time.value + 1;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      gFFI.serverModel.tabController.onSelected?.call(client.id.toString());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _sessionTypeLabel() {
    if (client.type_() == ClientType.terminal) return 'Терминал';
    if (client.type_() == ClientType.file) return 'Передача файлов';
    if (client.type_() == ClientType.camera) return 'Просмотр камеры';
    if (client.portForward.isNotEmpty) {
      return 'Туннель: ${client.portForward}';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isBlue = _nskpcCmIsBlue();
    final List<Color> gradColors;
    if (client.disconnected) {
      gradColors = const [Color(0xFF525C6E), Color(0xFF39414F)];
    } else if (isBlue) {
      gradColors = const [Color(0xFF2870E0), Color(0xFF154699)];
    } else {
      gradColors = const [Color(0xFF5C4E9E), Color(0xFF312761)];
    }

    final Color statusDot;
    final String statusText;
    if (client.authorized) {
      if (client.disconnected) {
        statusDot = Colors.white54;
        statusText = 'Сеанс завершён';
      } else {
        statusDot = const Color(0xFF4ADE80);
        statusText = 'Подключено';
      }
    } else {
      statusDot = const Color(0xFFFBBF24);
      statusText = 'Запрос удалённого доступа';
    }

    final typeLabel = _sessionTypeLabel();
    final formattedId = _cmFormatId(client.peerId);
    final showSideBtn = client.authorized &&
        (client.type_() == ClientType.remote ||
            client.type_() == ClientType.file ||
            client.type_() == ClientType.camera);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14.0),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradColors,
        ),
        boxShadow: [
          BoxShadow(
            color: gradColors.last.withOpacity(0.28),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _buildClientAvatar(),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      client.name.isNotEmpty ? client.name : 'Удалённый оператор',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16.5,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'ID $formattedId',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (typeLabel.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              typeLabel,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (showSideBtn)
                Tooltip(
                  message: client.type_() == ClientType.file
                      ? 'Журнал передачи файлов'
                      : 'Чат',
                  child: Material(
                    color: Colors.white.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => checkClickTime(client.id, () {
                        if (client.type_() == ClientType.file) {
                          gFFI.chatModel.toggleCMFilePage();
                        } else {
                          gFFI.chatModel.toggleCMChatPage(
                              MessageKey(client.peerId, client.id));
                        }
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: SvgPicture.asset(
                          client.type_() == ClientType.file
                              ? 'assets/file_transfer.svg'
                              : 'assets/chat2.svg',
                          width: 20,
                          height: 20,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.18),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (client.authorized)
                  Obx(
                    () => Text(
                      formatDurationToTime(Duration(seconds: _time.value)),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;

  Widget _buildClientAvatar() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withOpacity(0.28),
          width: 1.4,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12.6),
        child: buildAvatarWidget(
              avatar: client.avatar,
              size: 50,
              borderRadius: 12,
              fallback: _buildInitialAvatar(),
            ) ??
            _buildInitialAvatar(),
      ),
    );
  }

  Widget _buildInitialAvatar() {
    return Container(
      width: 50,
      height: 50,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: str2color(client.name),
      ),
      child: Text(
        client.name.isNotEmpty ? client.name[0].toUpperCase() : '?',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: Colors.white,
          fontSize: 26,
        ),
      ),
    );
  }
}

class _PermItem {
  final String label;
  final String tooltip;
  final IconData icon;
  final bool enabled;
  final void Function(bool) onChanged;

  const _PermItem({
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.enabled,
    required this.onChanged,
  });
}

class _PrivilegeBoard extends StatefulWidget {
  final Client client;

  const _PrivilegeBoard({Key? key, required this.client}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _PrivilegeBoardState();
}

class _PrivilegeBoardState extends State<_PrivilegeBoard> {
  late final client = widget.client;

  Widget _buildPermTile(
    _PermItem item, {
    required bool canModify,
    required bool isDark,
    required Color accent,
  }) {
    final bg = item.enabled
        ? accent.withOpacity(isDark ? 0.24 : 0.12)
        : (isDark ? Colors.white.withOpacity(0.04) : const Color(0xFFF3F5F9));
    final border = item.enabled
        ? accent.withOpacity(canModify ? 0.65 : 0.35)
        : (isDark ? Colors.white12 : const Color(0xFFE0E5EE));
    final iconColor = item.enabled
        ? (isDark ? Colors.white : accent)
        : (isDark ? Colors.white38 : const Color(0xFF8C97A8));
    final textColor = item.enabled
        ? (isDark ? Colors.white : const Color(0xFF1B2433))
        : (isDark ? Colors.white54 : const Color(0xFF6B778A));

    return Tooltip(
      message: '${item.tooltip}: ${item.enabled ? "ВКЛ" : "ВЫКЛ"}',
      waitDuration: const Duration(milliseconds: 250),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: canModify
              ? () => checkClickTime(
                    widget.client.id,
                    () => item.onChanged(!item.enabled),
                  )
              : null,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border, width: item.enabled ? 1.2 : 1.0),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  right: 1,
                  child: Icon(
                    item.enabled
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 13,
                    color: item.enabled
                        ? accent
                        : (isDark ? Colors.white24 : const Color(0xFFC5CDDB)),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 4),
                      Icon(item.icon, size: 20, color: iconColor),
                      const SizedBox(height: 5),
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.2,
                          height: 1.1,
                          fontWeight:
                              item.enabled ? FontWeight.w600 : FontWeight.w500,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _nskpcCmAccent();
    final canModifyPermission =
        bind.mainGetBuildinOption(key: kOptionEnablePermChangeInAcceptWindow) !=
            'N';

    final items = <_PermItem>[
      if (client.type_() == ClientType.camera) ...[
        _PermItem(
          label: 'Звук',
          tooltip: translate('Enable audio'),
          icon: Icons.volume_up_rounded,
          enabled: client.audio,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'audio', enabled: enabled);
            setState(() => client.audio = enabled);
          },
        ),
        _PermItem(
          label: 'Запись',
          tooltip: translate('Enable recording session'),
          icon: Icons.videocam_rounded,
          enabled: client.recording,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'recording', enabled: enabled);
            setState(() => client.recording = enabled);
          },
        ),
      ] else ...[
        _PermItem(
          label: 'Управление',
          tooltip: translate('Enable keyboard/mouse'),
          icon: Icons.keyboard_rounded,
          enabled: client.keyboard,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'keyboard', enabled: enabled);
            setState(() => client.keyboard = enabled);
          },
        ),
        _PermItem(
          label: 'Буфер',
          tooltip: translate('Enable clipboard'),
          icon: Icons.content_paste_rounded,
          enabled: client.clipboard,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'clipboard', enabled: enabled);
            setState(() => client.clipboard = enabled);
          },
        ),
        _PermItem(
          label: 'Звук',
          tooltip: translate('Enable audio'),
          icon: Icons.volume_up_rounded,
          enabled: client.audio,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'audio', enabled: enabled);
            setState(() => client.audio = enabled);
          },
        ),
        _PermItem(
          label: 'Файлы',
          tooltip: translate('Enable file copy and paste'),
          icon: Icons.folder_copy_rounded,
          enabled: client.file,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'file', enabled: enabled);
            setState(() => client.file = enabled);
          },
        ),
        _PermItem(
          label: 'Перезагрузка',
          tooltip: translate('Enable remote restart'),
          icon: Icons.restart_alt_rounded,
          enabled: client.restart,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'restart', enabled: enabled);
            setState(() => client.restart = enabled);
          },
        ),
        _PermItem(
          label: 'Запись',
          tooltip: translate('Enable recording session'),
          icon: Icons.videocam_rounded,
          enabled: client.recording,
          onChanged: (enabled) {
            bind.cmSwitchPermission(
                connId: client.id, name: 'recording', enabled: enabled);
            setState(() => client.recording = enabled);
          },
        ),
        if (isWindows)
          _PermItem(
            label: 'Блок ввода',
            tooltip: translate('Enable blocking user input'),
            icon: Icons.block_rounded,
            enabled: client.blockInput,
            onChanged: (enabled) {
              bind.cmSwitchPermission(
                  connId: client.id, name: 'block_input', enabled: enabled);
              setState(() => client.blockInput = enabled);
            },
          ),
        if (bind.mainSupportedPrivacyModeImpls() != '[]')
          _PermItem(
            label: 'Приватность',
            tooltip: translate('Enable privacy mode'),
            icon: Icons.visibility_off_rounded,
            enabled: client.privacyMode,
            onChanged: (enabled) {
              bind.cmSwitchPermission(
                  connId: client.id, name: 'privacy_mode', enabled: enabled);
              setState(() => client.privacyMode = enabled);
            },
          ),
      ],
    ];

    final enabledCount = items.where((e) => e.enabled).length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13.0),
        color: isDark ? Colors.white.withOpacity(0.04) : Colors.white,
        border: Border.all(
          color: isDark ? Colors.white12 : const Color(0xFFE1E7F0),
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(
                'Разрешения',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF1B2433),
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withOpacity(isDark ? 0.22 : 0.11),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$enabledCount / ${items.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isDark ? Colors.white : accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 7,
            crossAxisSpacing: 7,
            childAspectRatio: 1.05,
            children: items
                .map((item) => _buildPermTile(
                      item,
                      canModify: canModifyPermission,
                      isDark: isDark,
                      accent: accent,
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }
}

const double buttonBottomMargin = 6;

class _CmControlPanel extends StatelessWidget {
  final Client client;

  const _CmControlPanel({Key? key, required this.client}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return client.authorized
        ? client.disconnected
            ? buildDisconnected(context)
            : buildAuthorized(context)
        : buildUnAuthorized(context);
  }

  Widget buildAuthorized(BuildContext context) {
    final bool canElevate = bind.cmCanElevate();
    final model = Provider.of<ServerModel>(context);
    final accent = _nskpcCmAccent();
    final showElevation = canElevate &&
        model.showElevation &&
        client.type_() == ClientType.remote;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Offstage(
          offstage: !client.inVoiceCall,
          child: Row(
            children: [
              Expanded(
                child: buildButton(
                  context,
                  color: accent,
                  onClick: null,
                  onTapDown: (details) async {
                    final devicesInfo =
                        await AudioInput.getDevicesInfo(true, true);
                    List<String> devices =
                        devicesInfo['devices'] as List<String>;
                    if (devices.isEmpty) {
                      msgBox(
                        gFFI.sessionId,
                        'custom-nocancel-info',
                        'Prompt',
                        'no_audio_input_device_tip',
                        '',
                        gFFI.dialogManager,
                      );
                      return;
                    }

                    String currentDevice = devicesInfo['current'] as String;
                    final x = details.globalPosition.dx;
                    final y = details.globalPosition.dy;
                    final position = RelativeRect.fromLTRB(x, y, x, y);
                    showMenu(
                      context: context,
                      position: position,
                      items: devices
                          .map((d) => PopupMenuItem<String>(
                                value: d,
                                height: 18,
                                padding: EdgeInsets.zero,
                                onTap: () =>
                                    AudioInput.setDevice(d, true, true),
                                child: IgnorePointer(
                                  child: RadioMenuButton(
                                    value: d,
                                    groupValue: currentDevice,
                                    onChanged: (v) {
                                      if (v != null) {
                                        AudioInput.setDevice(v, true, true);
                                      }
                                    },
                                    child: Container(
                                      constraints: BoxConstraints(
                                        maxWidth:
                                            kConnectionManagerWindowSizeClosedChat
                                                    .width -
                                                80,
                                      ),
                                      child: Text(
                                        d,
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                      ),
                                    ),
                                  ),
                                ),
                              ))
                          .toList(),
                    );
                  },
                  icon: const Icon(
                    Icons.call_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  text: 'Audio input',
                  textColor: Colors.white,
                ),
              ),
              Expanded(
                child: buildButton(
                  context,
                  color: NskpcColors.statusError,
                  onClick: () => closeVoiceCall(),
                  icon: const Icon(
                    Icons.call_end_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  text: 'Stop voice call',
                  textColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        Offstage(
          offstage: !client.incomingVoiceCall,
          child: Row(
            children: [
              Expanded(
                child: buildButton(
                  context,
                  color: accent,
                  onClick: () => handleVoiceCall(true),
                  icon: const Icon(
                    Icons.call_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  text: 'Принять',
                  textColor: Colors.white,
                ),
              ),
              Expanded(
                child: buildButton(
                  context,
                  color: NskpcColors.statusError,
                  onClick: () => handleVoiceCall(false),
                  icon: const Icon(
                    Icons.phone_disabled_rounded,
                    color: Colors.white,
                    size: 15,
                  ),
                  text: 'Отклонить',
                  textColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
        Offstage(
          offstage: !client.fromSwitch,
          child: buildButton(
            context,
            color: NskpcColors.purplePrimary,
            onClick: () => handleSwitchBack(context),
            icon: const Icon(Icons.reply_rounded, color: Colors.white, size: 16),
            text: 'Switch Sides',
            textColor: Colors.white,
          ),
        ),
        Offstage(
          offstage: !showElevation,
          child: buildButton(
            context,
            color: accent,
            onClick: () {
              handleElevate(context);
              windowManager.minimize();
            },
            icon: const Icon(
              Icons.admin_panel_settings_rounded,
              color: Colors.white,
              size: 16,
            ),
            text: 'Повысить права',
            textColor: Colors.white,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: buildButton(
                context,
                color: NskpcColors.statusError,
                onClick: handleDisconnect,
                text: 'Отключить',
                icon: const Icon(
                  Icons.link_off_rounded,
                  color: Colors.white,
                  size: 16,
                ),
                textColor: Colors.white,
              ),
            ),
          ],
        ),
      ],
    ).marginOnly(bottom: buttonBottomMargin);
  }

  Widget buildDisconnected(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Expanded(
          child: buildButton(
            context,
            color: _nskpcCmAccent(),
            onClick: handleClose,
            text: 'Закрыть',
            textColor: Colors.white,
          ),
        ),
      ],
    ).marginOnly(bottom: buttonBottomMargin);
  }

  Widget buildUnAuthorized(BuildContext context) {
    final bool canElevate = bind.cmCanElevate();
    final model = Provider.of<ServerModel>(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _nskpcCmAccent();
    final showElevation = canElevate &&
        model.showElevation &&
        client.type_() == ClientType.remote &&
        bind.mainGetBuildinOption(
                key: kOptionHideElevateButtonInAcceptWindow) !=
            'Y';
    final showAccept = model.approveMode != 'password';
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Offstage(
          offstage: !showElevation || !showAccept,
          child: buildButton(
            context,
            color: const Color(0xFF1F9D67),
            onClick: () {
              handleAccept(context);
              handleElevate(context);
              windowManager.minimize();
            },
            text: 'Принять с правами адм.',
            icon: const Icon(
              Icons.admin_panel_settings_rounded,
              color: Colors.white,
              size: 16,
            ),
            textColor: Colors.white,
            tooltip: 'accept_and_elevate_btn_tooltip',
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (showAccept)
              Expanded(
                child: buildButton(
                  context,
                  color: accent,
                  onClick: () {
                    handleAccept(context);
                    windowManager.minimize();
                  },
                  icon: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                  text: 'Принять',
                  textColor: Colors.white,
                ),
              ),
            Expanded(
              child: buildButton(
                context,
                color: isDark
                    ? Colors.white.withOpacity(0.06)
                    : const Color(0xFFF3F5F9),
                border: Border.all(
                  color: isDark ? Colors.white24 : const Color(0xFFD0D7E2),
                ),
                onClick: handleDisconnect,
                text: 'Отмена',
                textColor: isDark ? Colors.white : const Color(0xFF344054),
              ),
            ),
          ],
        ),
      ],
    ).marginOnly(bottom: buttonBottomMargin);
  }

  Widget buildButton(
    BuildContext context, {
    required Color? color,
    GestureTapCallback? onClick,
    Widget? icon,
    BoxBorder? border,
    required String text,
    required Color? textColor,
    String? tooltip,
    GestureTapDownCallback? onTapDown,
  }) {
    assert(!(onClick == null && onTapDown == null));
    final borderRadius = BorderRadius.circular(10.0);
    final btn = Material(
      color: color ?? Colors.transparent,
      borderRadius: borderRadius,
      child: InkWell(
        borderRadius: borderRadius,
        onTap: () {
          if (onClick == null) return;
          checkClickTime(client.id, onClick);
        },
        onTapDown: (details) {
          if (onTapDown == null) return;
          checkClickTime(client.id, () {
            onTapDown.call(details);
          });
        },
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: border,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                icon,
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  translate(text),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return (tooltip != null
            ? Tooltip(
                message: translate(tooltip),
                child: btn,
              )
            : btn)
        .marginAll(4);
  }

  void handleDisconnect() {
    bind.cmCloseConnection(connId: client.id);
  }

  void handleAccept(BuildContext context) {
    final model = Provider.of<ServerModel>(context, listen: false);
    model.sendLoginResponse(client, true);
  }

  void handleElevate(BuildContext context) {
    final model = Provider.of<ServerModel>(context, listen: false);
    model.setShowElevation(false);
    bind.cmElevatePortable(connId: client.id);
  }

  void handleClose() async {
    await bind.cmRemoveDisconnectedConnection(connId: client.id);
    if (await bind.cmGetClientsLength() == 0) {
      windowManager.close();
    }
  }

  void handleSwitchBack(BuildContext context) {
    bind.cmSwitchBack(connId: client.id);
  }

  void handleVoiceCall(bool accept) {
    bind.cmHandleIncomingVoiceCall(id: client.id, accept: accept);
  }

  void closeVoiceCall() {
    bind.cmCloseVoiceCall(id: client.id);
  }
}

void checkClickTime(int id, Function() callback) async {
  if (allowRemoteCMModification()) {
    callback();
    return;
  }
  var clickCallbackTime = DateTime.now().millisecondsSinceEpoch;
  await bind.cmCheckClickTime(connId: id);
  Timer(const Duration(milliseconds: 120), () async {
    var d = clickCallbackTime - await bind.cmGetClickTime();
    if (d > 120) callback();
  });
}

bool allowRemoteCMModification() {
  return option2bool(kOptionAllowRemoteCmModification,
      bind.mainGetLocalOption(key: kOptionAllowRemoteCmModification));
}

class _FileTransferLogPage extends StatefulWidget {
  _FileTransferLogPage({Key? key}) : super(key: key);

  @override
  State<_FileTransferLogPage> createState() => __FileTransferLogPageState();
}

class __FileTransferLogPageState extends State<_FileTransferLogPage> {
  @override
  Widget build(BuildContext context) {
    return statusList();
  }

  Widget generateCard(Widget child) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.all(
          Radius.circular(15.0),
        ),
      ),
      child: child,
    );
  }

  iconLabel(CmFileLog item) {
    switch (item.action) {
      case CmFileAction.none:
        return Container();
      case CmFileAction.localToRemote:
      case CmFileAction.remoteToLocal:
        return Column(
          children: [
            Transform.rotate(
              angle: item.action == CmFileAction.remoteToLocal ? 0 : pi,
              child: SvgPicture.asset(
                "assets/arrow.svg",
                colorFilter: svgColor(Theme.of(context).tabBarTheme.labelColor),
              ),
            ),
            Text(item.action == CmFileAction.remoteToLocal
                ? translate('Send')
                : translate('Receive'))
          ],
        );
      case CmFileAction.remove:
        return Column(
          children: [
            Icon(
              Icons.delete,
              color: Theme.of(context).tabBarTheme.labelColor,
            ),
            Text(translate('Delete'))
          ],
        );
      case CmFileAction.createDir:
        return Column(
          children: [
            Icon(
              Icons.create_new_folder,
              color: Theme.of(context).tabBarTheme.labelColor,
            ),
            Text(translate('Create Folder'))
          ],
        );
      case CmFileAction.rename:
        return Column(
          children: [
            Icon(
              Icons.drive_file_move_outlined,
              color: Theme.of(context).tabBarTheme.labelColor,
            ),
            Text(translate('Rename'))
          ],
        );
    }
  }

  Widget statusList() {
    return PreferredSize(
      preferredSize: const Size(200, double.infinity),
      child: Container(
          padding: const EdgeInsets.all(12.0),
          child: Obx(
            () {
              final jobTable = gFFI.cmFileModel.currentJobTable;
              statusListView(List<CmFileLog> jobs) => ListView.builder(
                    controller: ScrollController(),
                    itemBuilder: (BuildContext context, int index) {
                      final item = jobs[index];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: generateCard(
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 50,
                                    child: iconLabel(item),
                                  ).paddingOnly(left: 15),
                                  const SizedBox(
                                    width: 16.0,
                                  ),
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.fileName,
                                        ).paddingSymmetric(vertical: 10),
                                        if (item.totalSize > 0)
                                          Text(
                                            '${translate("Total")} ${readableFileSize(item.totalSize.toDouble())}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: MyTheme.darkGray,
                                            ),
                                          ),
                                        if (item.totalSize > 0)
                                          Offstage(
                                            offstage: item.state !=
                                                JobState.inProgress,
                                            child: Text(
                                              '${translate("Speed")} ${readableFileSize(item.speed)}/s',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: MyTheme.darkGray,
                                              ),
                                            ),
                                          ),
                                        Offstage(
                                          offstage: !(item.isTransfer() &&
                                              item.state !=
                                                  JobState.inProgress),
                                          child: Text(
                                            translate(
                                              item.display(),
                                            ),
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: MyTheme.darkGray,
                                            ),
                                          ),
                                        ),
                                        if (item.totalSize > 0)
                                          Offstage(
                                            offstage: item.state !=
                                                JobState.inProgress,
                                            child: LinearPercentIndicator(
                                              padding:
                                                  EdgeInsets.only(right: 15),
                                              animateFromLastPercent: true,
                                              center: Text(
                                                '${(item.finishedSize / item.totalSize * 100).toStringAsFixed(0)}%',
                                              ),
                                              barRadius: Radius.circular(15),
                                              percent: item.finishedSize /
                                                  item.totalSize,
                                              progressColor: MyTheme.accent,
                                              backgroundColor:
                                                  Theme.of(context).hoverColor,
                                              lineHeight:
                                                  kDesktopFileTransferRowHeight,
                                            ).paddingSymmetric(vertical: 15),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [],
                                  ),
                                ],
                              ),
                            ],
                          ).paddingSymmetric(vertical: 10),
                        ),
                      );
                    },
                    itemCount: jobTable.length,
                  );

              return jobTable.isEmpty
                  ? generateCard(
                      Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SvgPicture.asset(
                              "assets/transfer.svg",
                              colorFilter: svgColor(
                                  Theme.of(context).tabBarTheme.labelColor),
                              height: 40,
                            ).paddingOnly(bottom: 10),
                            Text(
                              translate("No transfers in progress"),
                              textAlign: TextAlign.center,
                              textScaler: TextScaler.linear(1.20),
                              style: TextStyle(
                                  color:
                                      Theme.of(context).tabBarTheme.labelColor),
                            ),
                          ],
                        ),
                      ),
                    )
                  : statusListView(jobTable);
            },
          )),
    );
  }
}


/// Форматирует ID как "123 456 789" (группы по 3 цифры с конца).
/// Локальная копия formatID, чтобы файл не зависел от импорта id_formatter.dart.
String _cmFormatId(String id) {
  final raw = id.replaceAll(' ', '');
  if (raw.isEmpty || int.tryParse(raw) == null) return id;
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) buf.write(' ');
    buf.write(raw[i]);
  }
  return buf.toString();
}