import 'dart:async';

import 'dart:ui' show FontFeature;
import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/animated_rotation_widget.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/common/widgets/peer_tab_page.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/widgets/material_mod_popup_menu.dart'
    as mod_menu;
import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'nskpc_device_covers.dart';
import 'nskpc_sysinfo.dart';
import 'nskpc_graphics.dart';
import 'nskpc_home_shell.dart';
import 'nskpc_rdp.dart';
import 'nskpc_theme.dart';

enum _BlueNavSection {
  home,
  history,
  favorites,
  addressBook,
}

/// Вариант 2 — «Синий» (корпоративный стиль NSKPC).
class NskpcBlueLayout extends StatefulWidget {
  final NskpcHomeShellState shell;
  final Widget Function(BuildContext context) helpCardsBuilder;

  const NskpcBlueLayout({
    Key? key,
    required this.shell,
    required this.helpCardsBuilder,
  }) : super(key: key);

  @override
  State<NskpcBlueLayout> createState() => _NskpcBlueLayoutState();
}

class _NskpcBlueLayoutState extends State<NskpcBlueLayout> {
  _BlueNavSection _section = _BlueNavSection.home;
  Set<String> _favIds = {};
  Timer? _onlineTimer;
  int _onlineTick = 0;

  NskpcHomeShellState get shell => widget.shell;

  @override
  void initState() {
    super.initState();
    _refreshQuickAccessData();
    // Список недавних загружается асинхронно, поэтому статусы опрашиваем
    // по таймеру: часто в первые секунды, затем раз в 6 секунд.
    _onlineTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _onlineTick++;
      if (_section != _BlueNavSection.home) return;
      if (_onlineTick > 3 && _onlineTick % 6 != 0) return;
      final ids = gFFI.recentPeersModel.peers.map((e) => e.id).toList();
      if (ids.isNotEmpty) bind.queryOnlines(ids: ids);
    });
  }

  @override
  void dispose() {
    _onlineTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshQuickAccessData() async {
    try {
      bind.mainLoadRecentPeers();
      final favs = await bind.mainGetFav();
      if (mounted) {
        setState(() {
          _favIds = favs.toSet();
        });
      }
      final ids = gFFI.recentPeersModel.peers.map((e) => e.id).toList();
      if (ids.isNotEmpty) {
        bind.queryOnlines(ids: ids);
      }
    } catch (_) {}
  }

  Future<void> _toggleFav(String peerId) async {
    final favs = List<String>.from(await bind.mainGetFav());
    if (favs.contains(peerId)) {
      favs.remove(peerId);
    } else {
      favs.add(peerId);
    }
    await bind.mainStoreFav(favs: favs);
    await bind.mainLoadFavPeers();
    if (mounted) {
      setState(() {
        _favIds = favs.toSet();
      });
    }
    showToast(translate('Successful'));
  }

  void _selectSection(_BlueNavSection next) {
    setState(() {
      _section = next;
    });
    if (next == _BlueNavSection.home) {
      _refreshQuickAccessData();
      return;
    }
    int targetTab = PeerTabIndex.recent.index;
    if (next == _BlueNavSection.favorites) {
      targetTab = PeerTabIndex.fav.index;
    } else if (next == _BlueNavSection.addressBook) {
      targetTab = gFFI.peerTabModel.isEnabled[PeerTabIndex.ab.index]
          ? PeerTabIndex.ab.index
          : PeerTabIndex.lan.index;
    }
    gFFI.peerTabModel.setCurrentTab(targetTab);
    if (targetTab == PeerTabIndex.ab.index) {
      gFFI.abModel.pullAb(force: null, quiet: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        _buildTopHeader(context, isDark),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSidebar(context, isDark),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: _section == _BlueNavSection.home
                          ? _buildHomeWorkspace(context, isDark)
                          : _buildTabSectionWorkspace(context, isDark),
                    ),
                    _buildBottomStatusBar(context, isDark),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopHeader(BuildContext context, bool isDark) {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2128) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? Colors.white12 : NskpcColors.blueBorder,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          NskpcBlueBrandLogo(
            onTap: () => shell.openUrl(NskpcBrand.siteMainUrl),
          ),
          Container(
            width: 1,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            color: isDark ? Colors.white12 : NskpcColors.blueBorder,
          ),
          Expanded(
            child: Text(
              NskpcBrand.businessSlogan,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                color: isDark ? Colors.white70 : NskpcColors.blueTextMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (!bind.isDisableSettings())
            _headerActionButton(
              icon: Icons.settings_outlined,
              label: translate('Settings'),
              isDark: isDark,
              onTap: DesktopTabPage.onAddSetting,
            ),
          const SizedBox(width: 6),
          _headerActionButton(
            icon: Icons.help_outline_rounded,
            label: 'Помощь',
            isDark: isDark,
            onTap: () => shell.showHelpDialog(context),
          ),
        ],
      ),
    );
  }

  Widget _headerActionButton({
    required IconData icon,
    required String label,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: isDark ? Colors.white70 : NskpcColors.blueDark,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : NskpcColors.blueTextDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, bool isDark) {
    final isOutgoingOnly = bind.isOutgoingOnly();
    final abEnabled = gFFI.peerTabModel.isEnabled[PeerTabIndex.ab.index];

    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Container(
        width: 222,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF20232B) : NskpcColors.blueSidebarBg,
          border: Border(
            right: BorderSide(
              color: isDark ? Colors.white12 : NskpcColors.blueBorder,
              width: 1,
            ),
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _navItem(
                      icon: Icons.home_rounded,
                      label: 'Главная',
                      active: _section == _BlueNavSection.home,
                      isDark: isDark,
                      onTap: () => _selectSection(_BlueNavSection.home),
                    ),
                    const SizedBox(height: 4),
                    _navItem(
                      icon: Icons.history_rounded,
                      label: 'История',
                      active: _section == _BlueNavSection.history,
                      isDark: isDark,
                      onTap: () => _selectSection(_BlueNavSection.history),
                    ),
                    const SizedBox(height: 4),
                    _navItem(
                      icon: Icons.star_border_rounded,
                      label: 'Избранное',
                      active: _section == _BlueNavSection.favorites,
                      isDark: isDark,
                      onTap: () => _selectSection(_BlueNavSection.favorites),
                    ),
                    const SizedBox(height: 4),
                    _navItem(
                      icon: abEnabled
                          ? Icons.menu_book_outlined
                          : Icons.lan_outlined,
                      label: abEnabled ? 'Адресная книга' : 'Локальная сеть',
                      active: _section == _BlueNavSection.addressBook,
                      isDark: isDark,
                      onTap: () => _selectSection(_BlueNavSection.addressBook),
                    ),
                    const SizedBox(height: 8),
                    widget.helpCardsBuilder(context),
                    const SizedBox(height: 8),
                    if (!isOutgoingOnly) buildPresetPasswordWarning(),
                    if (!isOutgoingOnly) _buildCompactDeskCard(context, isDark),
                  ],
                ),
              ),
            ),
            Divider(
              height: 1,
              color: isDark ? Colors.white12 : NskpcColors.blueBorder,
            ),
            InkWell(
              onTap: () => shell.showAboutNskpcDialog(context),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: isDark ? Colors.white70 : NskpcColors.blueDark,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'О программе',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.white
                                  : NskpcColors.blueTextDark,
                            ),
                          ),
                          Text(
                            NskpcBrand.basedOnRustDesk,
                            style: TextStyle(
                              fontSize: 10.5,
                              color: isDark
                                  ? Colors.white54
                                  : NskpcColors.blueTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItem({
    required IconData icon,
    required String label,
    required bool active,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Material(
      color: active ? NskpcColors.bluePrimary : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: active
            ? NskpcColors.bluePrimaryHover
            : (isDark ? Colors.white10 : const Color(0xFFE4ECF7)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                icon,
                size: 19,
                color: active
                    ? Colors.white
                    : (isDark ? Colors.white70 : NskpcColors.blueDark),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active
                        ? Colors.white
                        : (isDark ? Colors.white : NskpcColors.blueTextDark),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactDeskCard(BuildContext context, bool isDark) {
    return Consumer<ServerModel>(
      builder: (context, model, _) {
        final showOneTime = model.approveMode != 'click' &&
            model.verificationMethod != kUsePermanentPassword;
        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF282D38) : NskpcColors.blueCardTint,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark
                  ? Colors.white12
                  : NskpcColors.bluePrimary.withOpacity(0.14),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                translate('Your Desktop'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? Colors.white60 : NskpcColors.blueTextMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onDoubleTap: () => shell.copyText(model.serverId.text),
                      child: SelectableText(
                        model.serverId.text,
                        style: TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : NskpcColors.blueDark,
                        ),
                      ),
                    ),
                  ),
                  Tooltip(
                    message: translate('Copy'),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => shell.copyText(model.serverId.text),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.copy_rounded,
                          size: 16,
                          color: isDark
                              ? Colors.white70
                              : NskpcColors.bluePrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AutoSizeText(
                translate('One-time Password'),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark ? Colors.white60 : NskpcColors.blueTextMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onDoubleTap: () {
                        if (showOneTime) {
                          shell.copyText(model.serverPasswd.text);
                        }
                      },
                      child: SelectableText(
                        model.serverPasswd.text,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : NskpcColors.blueDark,
                        ),
                      ),
                    ),
                  ),
                  if (showOneTime)
                    Tooltip(
                      message: translate('Copy'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => shell.copyText(model.serverPasswd.text),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.copy_rounded,
                            size: 16,
                            color: isDark
                                ? Colors.white70
                                : NskpcColors.bluePrimary,
                          ),
                        ),
                      ),
                    ),
                  if (showOneTime)
                    AnimatedRotationWidget(
                      onPressed: () => bind.mainUpdateTemporaryPassword(),
                      child: Tooltip(
                        message: translate('Refresh Password'),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.refresh_rounded,
                            size: 17,
                            color: isDark
                                ? Colors.white70
                                : NskpcColors.bluePrimary,
                          ),
                        ),
                      ),
                    ),
                  if (!bind.isDisableSettings())
                    Tooltip(
                      message: translate('Change Password'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => DesktopSettingPage.switch2page(
                          SettingsTabKey.safety,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.edit_outlined,
                            size: 16,
                            color: isDark
                                ? Colors.white60
                                : NskpcColors.blueTextMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHomeWorkspace(BuildContext context, bool isDark) {
    return Container(
      color: isDark
          ? Theme.of(context).scaffoldBackgroundColor
          : NskpcColors.blueWorkspaceBg,
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1F222A) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? Colors.white12 : NskpcColors.blueBorder,
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF1A3A6E).withOpacity(0.05),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: _buildBlueConnectInput(context, isDark),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 205,
                  child: _buildBlueConnectButton(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _buildQuickAccessCard(context, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildBlueConnectInput(BuildContext context, bool isDark) {
    return SizedBox(
      height: 46,
      child: RawAutocomplete<Peer>(
        optionsBuilder: (val) =>
            shell.buildAutocompleteOptions(val, allowEmptyAll: true),
        focusNode: shell.idFocusNode,
        textEditingController: shell.idEditingController,
        fieldViewBuilder: (
          BuildContext context,
          TextEditingController fieldTextEditingController,
          FocusNode fieldFocusNode,
          VoidCallback onFieldSubmitted,
        ) {
          updateTextAndPreserveSelection(
            fieldTextEditingController,
            shell.idController.text,
          );
          return Obx(() => TextField(
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.visiblePassword,
                focusNode: fieldFocusNode,
                controller: fieldTextEditingController,
                inputFormatters: [IDTextInputFormatter()],
                onChanged: (v) => shell.idController.id = v,
                onSubmitted: (_) => shell.onConnect(),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.white : NskpcColors.blueTextDark,
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: isDark ? const Color(0xFF242731) : Colors.white,
                  prefixIcon: Icon(
                    Icons.desktop_windows_outlined,
                    size: 20,
                    color: isDark ? Colors.white60 : NskpcColors.blueDark,
                  ),
                  suffixIcon: Tooltip(
                    message: 'Показать список компьютеров',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        if (!fieldFocusNode.hasFocus) {
                          fieldFocusNode.requestFocus();
                        }
                        shell.allPeersLoader.getAllPeers();
                      },
                      child: Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 24,
                        color: isDark ? Colors.white60 : NskpcColors.blueDark,
                      ),
                    ),
                  ),
                  hintText: shell.idInputFocused.value
                      ? null
                      : 'ID или имя компьютера',
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: isDark ? Colors.white38 : NskpcColors.blueTextMuted,
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: isDark
                          ? Colors.white24
                          : const Color(0xFFCAD6E8),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(
                      color: NskpcColors.bluePrimary,
                      width: 1.6,
                    ),
                  ),
                ),
              ).workaroundFreezeLinuxMint());
        },
        onSelected: (option) {
          shell.idController.id = option.id;
          FocusScope.of(context).unfocus();
        },
        optionsViewBuilder: (context, onSelected, options) =>
            shell.buildAutocompleteOptionsView(
          context,
          onSelected,
          options,
          maxWidth: 420,
        ),
      ),
    );
  }

  Widget _buildBlueConnectButton(BuildContext context) {
    Offset tapOffset = Offset.zero;
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: NskpcColors.bluePrimary,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [
          BoxShadow(
            color: NskpcColors.bluePrimary.withOpacity(0.28),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(10),
                  bottomLeft: Radius.circular(10),
                ),
                hoverColor: NskpcColors.bluePrimaryHover,
                onTap: () => shell.onConnect(),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.login_rounded,
                        color: Colors.white, size: 19),
                    const SizedBox(width: 8),
                    Text(
                      translate('Connect'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 24,
            color: Colors.white.withOpacity(0.24),
          ),
          Tooltip(
            message: 'Режимы подключения (файлы, терминал, туннель)',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(10),
                  bottomRight: Radius.circular(10),
                ),
                hoverColor: NskpcColors.bluePrimaryHover,
                onTapDown: (d) => tapOffset = d.globalPosition,
                onTap: () => shell.showConnectModeMenu(context, tapOffset),
                child: const SizedBox(
                  width: 42,
                  height: 46,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickAccessCard(BuildContext context, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F222A) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? Colors.white12 : NskpcColors.blueBorder,
        ),
        boxShadow: isDark
            ? null
            : [
                BoxShadow(
                  color: const Color(0xFF1A3A6E).withOpacity(0.06),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 16, 12),
            child: Row(
              children: [
                Text(
                  'Быстрый доступ',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : NskpcColors.blueTextDark,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _selectSection(_BlueNavSection.history),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Показать все',
                          style: TextStyle(
                            color: NskpcColors.bluePrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: NskpcColors.bluePrimary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: isDark ? Colors.white12 : NskpcColors.blueBorder,
          ),
          Expanded(
            child: ChangeNotifierProvider<Peers>.value(
              value: gFFI.recentPeersModel,
              child: Consumer<Peers>(
                builder: (context, peersModel, _) {
                  final list = peersModel.peers;
                  if (list.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'Нет недавних подключений. Введите ID выше, чтобы начать сеанс.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark
                                ? Colors.white54
                                : NskpcColors.blueTextMuted,
                          ),
                        ),
                      ),
                    );
                  }
                  final visible = list.take(12).toList();
                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => Divider(
                      height: 1,
                      indent: 18,
                      endIndent: 18,
                      color: isDark
                          ? Colors.white10
                          : NskpcColors.blueBorder.withOpacity(0.75),
                    ),
                    itemBuilder: (context, index) =>
                        _buildQuickPeerRow(context, visible[index], isDark),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickPeerRow(BuildContext context, Peer peer, bool isDark) {
    final isFav = _favIds.contains(peer.id);
    final displayName = peer.alias.isNotEmpty
        ? peer.alias
        : (peer.hostname.isNotEmpty ? peer.hostname : formatID(peer.id));
    final hostSubtitle = peer.username.isNotEmpty && peer.hostname.isNotEmpty
        ? '${peer.username}@${peer.hostname}'
        : (peer.platform.isNotEmpty ? peer.platform : '');
    Offset menuOffset = Offset.zero;

    return Obx(() {
      final _ = NskpcDeviceCovers.revision.value;
      final __ = NskpcSysInfoStore.revision.value;
      final cover = NskpcDeviceCovers.resolve(peer);
      final sysSnap = NskpcSysInfoStore.getCached(peer.id);
      return InkWell(
        onDoubleTap: () => connectInPeerTab(context, peer, PeerTabIndex.recent),
        onSecondaryTapDown: (d) =>
            _showQuickPeerContextMenu(context, peer, d.globalPosition),
        onTap: () {
          shell.idController.id = peer.id;
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            children: [
              Tooltip(
                message: translate(peer.online ? 'Online' : 'Offline'),
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: peer.online
                        ? NskpcColors.statusReady
                        : NskpcColors.statusConnecting,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Tooltip(
                message: cover.label,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withOpacity(0.08)
                        : NskpcColors.blueCardTint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    cover.icon,
                    size: 18,
                    color: isDark ? Colors.white70 : NskpcColors.bluePrimary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : NskpcColors.blueTextDark,
                      ),
                    ),
                    if (hostSubtitle.isNotEmpty && hostSubtitle != displayName)
                      Text(
                        hostSubtitle,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark
                              ? Colors.white54
                              : NskpcColors.blueTextMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (sysSnap != null && sysSnap.hasWarning) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: sysSnap.issues.join('\n'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => NskpcSysInfoStore.showDialogForPeer(
                      context,
                      peerId: peer.id,
                      title: displayName,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        sysSnap.isCritical
                            ? Icons.error_outline_rounded
                            : Icons.warning_amber_rounded,
                        size: 18,
                        color: NskpcSysInfoStore.alertColor(sysSnap.alertLevel),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withOpacity(0.07)
                      : const Color(0xFFF1F5FB),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark ? Colors.white12 : NskpcColors.blueBorder,
                  ),
                ),
                child: Text(
                  formatID(peer.id),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isDark ? Colors.white70 : NskpcColors.blueDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            Tooltip(
              message: translate(
                  isFav ? 'Remove from Favorites' : 'Add to Favorites'),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _toggleFav(peer.id),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    isFav ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 19,
                    color: isFav
                        ? const Color(0xFFF5A623)
                        : (isDark ? Colors.white54 : NskpcColors.blueTextMuted),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Tooltip(
              message: translate('More'),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTapDown: (d) => menuOffset = d.globalPosition,
                onTap: () =>
                    _showQuickPeerContextMenu(context, peer, menuOffset),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: isDark ? Colors.white54 : NskpcColors.blueTextMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    });
  }

  Future<void> _showQuickPeerContextMenu(
    BuildContext context,
    Peer peer,
    Offset globalPos,
  ) async {
    final isFav = _favIds.contains(peer.id);
    final entries = <MenuEntryBase<String>>[
      MenuEntryButton<String>(
        childBuilder: (style) => Text(translate('Connect'), style: style),
        proc: () => connectInPeerTab(context, peer, PeerTabIndex.recent),
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      MenuEntryButton<String>(
        childBuilder: (style) => Text(translate('Transfer file'), style: style),
        proc: () => connectInPeerTab(context, peer, PeerTabIndex.recent,
            isFileTransfer: true),
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      if (!isViewCameraMenuHidden())
        MenuEntryButton<String>(
          childBuilder: (style) => Text(translate('View camera'), style: style),
          proc: () => connectInPeerTab(context, peer, PeerTabIndex.recent,
              isViewCamera: true),
          padding: kDesktopMenuPadding,
          dismissOnClicked: true,
        ),
      if (!isTerminalMenuHidden())
        MenuEntryButton<String>(
          childBuilder: (style) =>
              Text('${translate('Terminal')} (beta)', style: style),
          proc: () => connectInPeerTab(context, peer, PeerTabIndex.recent,
              isTerminal: true),
          padding: kDesktopMenuPadding,
          dismissOnClicked: true,
        ),
      if (isDesktop &&
          peer.platform != kPeerPlatformAndroid &&
          !isTcpTunnelingMenuHidden())
        MenuEntryButton<String>(
          childBuilder: (style) =>
              Text(translate('TCP tunneling'), style: style),
          proc: () => connectInPeerTab(context, peer, PeerTabIndex.recent,
              isTcpTunneling: true),
          padding: kDesktopMenuPadding,
          dismissOnClicked: true,
        ),
      if (isWindows &&
          peer.platform == kPeerPlatformWindows &&
          !isTcpTunnelingMenuHidden() &&
          NskpcRdp.isEnabled(peer.id))
        MenuEntrySubMenu<String>(
          text: 'Удаленный рабочий стол',
          dismissParentOnCanceled: true,
          arrowScale: 1.0,
          padding: kDesktopMenuPadding,
          entries: [
            MenuEntryButton<String>(
              childBuilder: (style) => Text('Подключиться', style: style),
              proc: () => NskpcRdp.connect(
                  peer,
                  () => connectInPeerTab(context, peer, PeerTabIndex.recent,
                      isRDP: true)),
              padding: kDesktopMenuPadding,
              dismissOnClicked: true,
            ),
            MenuEntryButton<String>(
              childBuilder: (style) => Text('Создать ярлык для подключения на рабочий стол', style: style),
              proc: () => NskpcRdp.showShortcutDialog(peer),
              padding: kDesktopMenuPadding,
              dismissOnClicked: true,
            ),
            MenuEntryButton<String>(
              childBuilder: (style) => Text('Изменить учетные данные RDP', style: style),
              proc: () => NskpcRdp.showCredentialsDialog(peer),
              padding: kDesktopMenuPadding,
              dismissOnClicked: true,
            ),
          ],
        ),
      MenuEntrySwitch<String>(
        switchType: SwitchType.scheckbox,
        text: translate('Always connect via relay'),
        getter: () async => option2bool(
            kOptionForceAlwaysRelay,
            await bind.mainGetPeerOption(
                id: peer.id, key: kOptionForceAlwaysRelay)),
        setter: (bool v) async {
          await bind.mainSetPeerOption(
              id: peer.id,
              key: kOptionForceAlwaysRelay,
              value: bool2option(kOptionForceAlwaysRelay, v));
          showToast(translate('Successful'));
        },
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      MenuEntryDivider<String>(),
      if (isWindows)
        MenuEntryButton<String>(
          childBuilder: (style) =>
              Text(translate('Create desktop shortcut'), style: style),
          proc: () {
            bind.mainCreateShortcut(id: peer.id);
            showToast(translate('Successful'));
          },
          padding: kDesktopMenuPadding,
          dismissOnClicked: true,
        ),
      MenuEntryButton<String>(
        childBuilder: (style) => Text('Характеристики системы', style: style),
        proc: () => NskpcSysInfoStore.showDialogForPeer(
          context,
          peerId: peer.id,
          title: peer.alias.isNotEmpty
              ? peer.alias
              : (peer.hostname.isNotEmpty ? peer.hostname : formatID(peer.id)),
        ),
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      MenuEntryButton<String>(
        childBuilder: (style) =>
            Text('Тип устройства / обложка', style: style),
        proc: () => NskpcDeviceCovers.showPickerDialog(context, peer),
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      MenuEntryButton<String>(
        childBuilder: (style) => Text(translate('Rename'), style: style),
        proc: () async {
          final oldName =
              await bind.mainGetPeerOption(id: peer.id, key: 'alias');
          renameDialog(
            oldName: oldName,
            onSubmit: (String newName) async {
              if (newName != oldName) {
                await bind.mainSetPeerAlias(id: peer.id, alias: newName);
                showToast(translate('Successful'));
                bind.mainLoadRecentPeers();
              }
            },
          );
        },
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      MenuEntryButton<String>(
        childBuilder: (style) => Text(
          translate(isFav ? 'Remove from Favorites' : 'Add to Favorites'),
          style: style,
        ),
        proc: () => _toggleFav(peer.id),
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
      MenuEntryDivider<String>(),
      MenuEntryButton<String>(
        childBuilder: (style) => Text(
          translate('Delete'),
          style: style?.copyWith(color: Colors.red),
        ),
        proc: () {
          deleteConfirmDialog(
            () async {
              await bind.mainRemovePeer(id: peer.id);
              bind.mainLoadRecentPeers();
              showToast(translate('Successful'));
            },
            '${translate('Delete')} "${peer.alias.isEmpty ? formatID(peer.id) : peer.alias}"?',
          );
        },
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
    ];

    final items = entries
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
      position: RelativeRect.fromLTRB(
          globalPos.dx, globalPos.dy, globalPos.dx, globalPos.dy),
      items: items,
      elevation: 8,
    );
  }

  /// Разделы «История», «Избранное», «Адресная книга» используют полноценный PeerTabPage.
  Widget _buildTabSectionWorkspace(BuildContext context, bool isDark) {
    final title = switch (_section) {
      _BlueNavSection.history => 'История подключений',
      _BlueNavSection.favorites => 'Избранное',
      _BlueNavSection.addressBook =>
        gFFI.peerTabModel.isEnabled[PeerTabIndex.ab.index]
            ? 'Адресная книга'
            : 'Локальная сеть',
      _BlueNavSection.home => 'Главная',
    };
    return Container(
      color: isDark
          ? Theme.of(context).scaffoldBackgroundColor
          : NskpcColors.blueWorkspaceBg,
      padding: const EdgeInsets.fromLTRB(22, 18, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : NskpcColors.blueTextDark,
            ),
          ),
          const SizedBox(height: 12),
          const Expanded(
            child: PeerTabPage(
              activeTabColor: NskpcColors.bluePrimary,
              showTabBar: false,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomStatusBar(BuildContext context, bool isDark) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F2128) : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.white12 : NskpcColors.blueBorder,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          if (!bind.isOutgoingOnly())
            Obx(() {
              final dotColor = shell.statusColor();
              final text = shell.statusLabel(verboseReady: true);
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.white : NskpcColors.blueTextDark,
                    ),
                  ),
                  if (shell.svcStopped.value) ...[
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: () async => await start_service(true),
                      child: Text(
                        translate('Start service'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: NskpcColors.bluePrimary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            }),
          const Spacer(),
          Obx(() {
            final ver = shell.dynamicVersionText;
            if (ver.isEmpty) return const SizedBox.shrink();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  ver,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white54 : NskpcColors.blueTextMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                _statusSeparator(isDark),
              ],
            );
          }),
          _bottomLink(NskpcBrand.siteMainLabel, NskpcBrand.siteMainUrl),
        ],
      ),
    );
  }

  Widget _statusSeparator(bool isDark) {
    return Container(
      width: 1,
      height: 12,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: isDark ? Colors.white24 : NskpcColors.blueBorder,
    );
  }

  Widget _bottomLink(String label, String url) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => shell.openUrl(url),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: NskpcColors.bluePrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
