import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/animated_rotation_widget.dart';
import 'package:flutter_hbb/common/widgets/peer_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'nskpc_graphics.dart';
import 'nskpc_home_shell.dart';
import 'nskpc_theme.dart';

/// Вариант 1 — «Фиолетовый» (классическая компоновка NSKPC Доступ).
class NskpcPurpleLayout extends StatelessWidget {
  final NskpcHomeShellState shell;
  final Widget Function(BuildContext context) helpCardsBuilder;

  const NskpcPurpleLayout({
    Key? key,
    required this.shell,
    required this.helpCardsBuilder,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSidebar(context),
        Expanded(
          child: Container(
            color:
                isDark ? Theme.of(context).scaffoldBackgroundColor : Colors.white,
            child: _buildWorkspace(context),
          ),
        ),
      ],
    );
  }

  Widget _buildSidebar(BuildContext context) {
    final isOutgoingOnly = bind.isOutgoingOnly();
    return ChangeNotifierProvider.value(
      value: gFFI.serverModel,
      child: Container(
        width: 266,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              NskpcColors.purpleSidebarTop,
              NskpcColors.purpleSidebarBottom,
            ],
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NskpcPurpleBrandHeader(
                      onTap: () => shell.openUrl(NskpcBrand.siteSupportUrl),
                    ),
                    const SizedBox(height: 18),
                    if (!isOutgoingOnly) buildPresetPasswordWarning(),
                    if (!isOutgoingOnly) _buildYourDesktopCard(context),
                    if (isOutgoingOnly)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(12),
                          border:
                              Border.all(color: Colors.white.withOpacity(0.16)),
                        ),
                        child: Text(
                          translate('outgoing_only_desk_tip'),
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.85),
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    helpCardsBuilder(context),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _sidebarLink(
                      NskpcBrand.siteMainLabel, NskpcBrand.siteMainUrl),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '•',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.45),
                        fontSize: 12,
                      ),
                    ),
                  ),
                  _sidebarLink(
                      NskpcBrand.siteSupportLabel, NskpcBrand.siteSupportUrl),
                ],
              ),
            ),
            Divider(height: 1, color: Colors.white.withOpacity(0.12)),
            if (!isOutgoingOnly) _buildSidebarStatus(context),
          ],
        ),
      ),
    );
  }

  Widget _sidebarLink(String label, String url) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => shell.openUrl(url),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.72),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildYourDesktopCard(BuildContext context) {
    return Consumer<ServerModel>(
      builder: (context, model, _) {
        final showOneTime = model.approveMode != 'click' &&
            model.verificationMethod != kUsePermanentPassword;
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withOpacity(0.18), width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.desktop_windows_outlined,
                      color: Colors.white, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      translate('Your Desktop'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!bind.isDisableSettings())
                    Tooltip(
                      message: translate('Settings'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: DesktopTabPage.onAddSetting,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.more_vert,
                            size: 18,
                            color: Colors.white.withOpacity(0.75),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                translate('desk_tip'),
                style: TextStyle(
                  color: Colors.white.withOpacity(0.72),
                  fontSize: 11.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                translate('ID'),
                style: TextStyle(
                  color: Colors.white.withOpacity(0.60),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onDoubleTap: () => shell.copyText(model.serverId.text),
                      child: SelectableText(
                        model.serverId.text,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                  _cardIconButton(
                    icon: Icons.copy_rounded,
                    tooltip: translate('Copy'),
                    onTap: () => shell.copyText(model.serverId.text),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child:
                    Divider(height: 1, color: Colors.white.withOpacity(0.14)),
              ),
              Row(
                children: [
                  Icon(Icons.vpn_key_outlined,
                      size: 14, color: Colors.white.withOpacity(0.65)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: AutoSizeText(
                      translate('One-time Password'),
                      maxLines: 1,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.68),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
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
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  ),
                  if (showOneTime)
                    _cardIconButton(
                      icon: Icons.copy_rounded,
                      tooltip: translate('Copy'),
                      onTap: () => shell.copyText(model.serverPasswd.text),
                    ),
                  if (showOneTime)
                    AnimatedRotationWidget(
                      onPressed: () => bind.mainUpdateTemporaryPassword(),
                      child: Tooltip(
                        message: translate('Refresh Password'),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.refresh_rounded,
                            color: Colors.white.withOpacity(0.82),
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  if (!bind.isDisableSettings())
                    _cardIconButton(
                      icon: Icons.edit_outlined,
                      tooltip: translate('Change Password'),
                      onTap: () => DesktopSettingPage.switch2page(
                        SettingsTabKey.safety,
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

  Widget _cardIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 17, color: Colors.white.withOpacity(0.82)),
        ),
      ),
    );
  }

  Widget _buildSidebarStatus(BuildContext context) {
    return Obx(() {
      final dotColor = shell.statusColor();
      final text = shell.statusLabel(verboseReady: false);
      final isStopped = shell.svcStopped.value;
      return Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withOpacity(0.92),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (isStopped) ...[
              const SizedBox(width: 8),
              InkWell(
                onTap: () async => await start_service(true),
                child: Text(
                  translate('Start service'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    });
  }

  Widget _buildWorkspace(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Новое соединение',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : NskpcColors.purpleTextDark,
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message:
                    'Введите ID удалённого компьютера и нажмите «Подключиться»',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => shell.showHelpDialog(context),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 17,
                    color: isDark ? Colors.white54 : NskpcColors.purpleTextMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildConnectRow(context),
          const SizedBox(height: 18),
          const Expanded(
            child: PeerTabPage(
              activeTabColor: NskpcColors.purplePrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectRow(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inputWidth = (constraints.maxWidth - 188).clamp(200.0, 520.0);
        return Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 44,
                child: RawAutocomplete<Peer>(
                  optionsBuilder: (val) => shell.buildAutocompleteOptions(val),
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
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? Colors.white
                                : NskpcColors.purpleTextDark,
                          ),
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: isDark
                                ? const Color(0xFF24252B)
                                : Colors.white,
                            prefixIcon: Icon(
                              Icons.desktop_windows_outlined,
                              size: 20,
                              color: isDark
                                  ? Colors.white54
                                  : NskpcColors.purpleTextMuted,
                            ),
                            hintText: shell.idInputFocused.value
                                ? null
                                : translate('Enter Remote ID'),
                            hintStyle: TextStyle(
                              fontSize: 14.5,
                              color: isDark
                                  ? Colors.white38
                                  : NskpcColors.purpleTextMuted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(
                                color: isDark
                                    ? Colors.white24
                                    : NskpcColors.purpleBorder,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                color: NskpcColors.purplePrimary,
                                width: 1.5,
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
                    maxWidth: inputWidth,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            _buildPurpleSplitConnectButton(context),
          ],
        );
      },
    );
  }

  Widget _buildPurpleSplitConnectButton(BuildContext context) {
    Offset tapOffset = Offset.zero;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: NskpcColors.purplePrimary,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: NskpcColors.purplePrimary.withOpacity(0.26),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(8),
                bottomLeft: Radius.circular(8),
              ),
              hoverColor: NskpcColors.purplePrimaryHover,
              onTap: () => shell.onConnect(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Center(
                  child: Text(
                    translate('Connect'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 24,
            color: Colors.white.withOpacity(0.24),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
              hoverColor: NskpcColors.purplePrimaryHover,
              onTapDown: (d) => tapOffset = d.globalPosition,
              onTap: () => shell.showConnectModeMenu(context, tapOffset),
              child: const SizedBox(
                width: 36,
                height: 44,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
