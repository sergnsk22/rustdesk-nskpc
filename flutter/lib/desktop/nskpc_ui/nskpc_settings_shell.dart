import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import 'nskpc_graphics.dart';
import 'nskpc_theme.dart';
import 'nskpc_ui_controller.dart';

class NskpcSettingsTabItem<T> {
  final T key;
  final String label;
  final IconData unselectedIcon;
  final IconData selectedIcon;

  const NskpcSettingsTabItem({
    required this.key,
    required this.label,
    required this.unselectedIcon,
    required this.selectedIcon,
  });
}

/// Единая оболочка экрана настроек NSKPC Доступ.
/// Автоматически подстраивает сайдбар, шапку, карточки и цвета элементов управления
/// под выбранный вариант интерфейса (Фиолетовый / Синий) на лету без сброса вкладки.
class NskpcSettingsShell<T> extends StatelessWidget {
  final List<NskpcSettingsTabItem<T>> tabs;
  final Rx<T> selectedTab;
  final ValueChanged<T> onSelectTab;
  final Widget pageView;
  final Widget Function(Widget child) blockWrapper;

  const NskpcSettingsShell({
    Key? key,
    required this.tabs,
    required this.selectedTab,
    required this.onSelectTab,
    required this.pageView,
    required this.blockWrapper,
  }) : super(key: key);

  void _goHome(BuildContext context) {
    if (isWeb) {
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
      return;
    }
    if (Get.isRegistered<DesktopTabController>()) {
      Get.find<DesktopTabController>().jumpToByKey(kTabLabelHomePage);
    }
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  ThemeData _buildSettingsTheme(BuildContext context, NskpcUiVariant variant) {
    final base = Theme.of(context);
    final isDark = base.brightness == Brightness.dark;
    final isBlue = variant == NskpcUiVariant.blue;
    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
    final borderColor = isDark
        ? Colors.white24
        : (isBlue ? NskpcColors.blueBorder : NskpcColors.purpleBorder);
    final textColor = isDark
        ? Colors.white
        : (isBlue ? NskpcColors.blueTextDark : NskpcColors.purpleTextDark);

    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        secondary: accent,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8.0),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: isDark ? const Color(0xFF24252B) : Colors.white,
          foregroundColor: textColor,
          side: BorderSide(color: borderColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8.0),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8.0),
          ),
        ),
      ),
      checkboxTheme: base.checkboxTheme.copyWith(
        fillColor: MaterialStateProperty.resolveWith<Color?>((states) {
          if (states.contains(MaterialState.disabled)) return null;
          if (states.contains(MaterialState.selected)) return accent;
          return null;
        }),
      ),
      radioTheme: base.radioTheme.copyWith(
        fillColor: MaterialStateProperty.resolveWith<Color?>((states) {
          if (states.contains(MaterialState.disabled)) return null;
          if (states.contains(MaterialState.selected)) return accent;
          return null;
        }),
      ),
      switchTheme: base.switchTheme.copyWith(
        thumbColor: MaterialStateProperty.resolveWith<Color?>((states) {
          if (states.contains(MaterialState.disabled)) return null;
          if (states.contains(MaterialState.selected)) return accent;
          return null;
        }),
        trackColor: MaterialStateProperty.resolveWith<Color?>((states) {
          if (states.contains(MaterialState.disabled)) return null;
          if (states.contains(MaterialState.selected)) {
            return accent.withOpacity(0.45);
          }
          return null;
        }),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = NskpcUiController.to;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final variant = ctrl.variant.value;
      final isBlue = variant == NskpcUiVariant.blue;
      final contentBg = isDark
          ? Theme.of(context).scaffoldBackgroundColor
          : (isBlue ? NskpcColors.blueWorkspaceBg : const Color(0xFFF6F7FB));

      // Структура Column([headerSlot, Expanded(Row([sidebar, Expanded(pageView)]))])
      // остаётся стабильной при смене темы, поэтому PageView не пересоздаётся
      // и активная вкладка настроек сохраняется.
      return Theme(
        data: _buildSettingsTheme(context, variant),
        child: Scaffold(
          backgroundColor: contentBg,
          body: blockWrapper(
            Column(
              children: [
                isBlue
                    ? _buildBlueTopHeader(context, isDark)
                    : const SizedBox.shrink(),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      isBlue
                          ? _buildBlueSidebar(context, isDark)
                          : _buildPurpleSidebar(context, isDark),
                      Expanded(
                        child: Container(
                          color: contentBg,
                          child: pageView,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildPurpleSidebar(BuildContext context, bool isDark) {
    return Container(
      width: 236,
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.22),
                        ),
                      ),
                      child: const Icon(
                        Icons.settings_outlined,
                        color: Colors.white,
                        size: 17,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            translate('Settings'),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            NskpcBrand.appTitle,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.62),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.white.withOpacity(0.12)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              children: tabs
                  .map((tab) => _buildPurpleNavItem(context, tab))
                  .toList(),
            ),
          ),
          Divider(height: 1, color: Colors.white.withOpacity(0.12)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Material(
              color: Colors.white.withOpacity(0.10),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                hoverColor: Colors.white.withOpacity(0.16),
                onTap: () => _goHome(context),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.arrow_back_rounded,
                        size: 16,
                        color: Colors.white.withOpacity(0.92),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'На главную',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.94),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _purpleFooterLink(
                    NskpcBrand.siteMainLabel, NskpcBrand.siteMainUrl),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Text(
                    '•',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.45),
                      fontSize: 11.5,
                    ),
                  ),
                ),
                _purpleFooterLink(
                    NskpcBrand.siteSupportLabel, NskpcBrand.siteSupportUrl),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _purpleFooterLink(String label, String url) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _openUrl(url),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.68),
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildPurpleNavItem(
      BuildContext context, NskpcSettingsTabItem<T> tab) {
    return Obx(() {
      final selected = tab.key == selectedTab.value;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: selected ? Colors.white.withOpacity(0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            hoverColor: Colors.white.withOpacity(selected ? 0.20 : 0.08),
            onTap: () => onSelectTab(tab.key),
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: selected
                    ? Border.all(
                        color: Colors.white.withOpacity(0.24),
                        width: 1,
                      )
                    : null,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 3,
                    height: selected ? 20 : 0,
                    margin: const EdgeInsets.only(right: 9),
                    decoration: BoxDecoration(
                      color: NskpcColors.purpleAccentLight,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Icon(
                    selected ? tab.selectedIcon : tab.unselectedIcon,
                    size: 19,
                    color: selected
                        ? Colors.white
                        : Colors.white.withOpacity(0.72),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      translate(tab.label),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected
                            ? Colors.white
                            : Colors.white.withOpacity(0.82),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildBlueTopHeader(BuildContext context, bool isDark) {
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
            onTap: () => _openUrl(NskpcBrand.siteSupportUrl),
          ),
          Container(
            width: 1,
            height: 22,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            color: isDark ? Colors.white12 : NskpcColors.blueBorder,
          ),
          Expanded(
            child: Text(
              '${translate('Settings')} · ${NskpcBrand.appTitle}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : NskpcColors.blueTextMuted,
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _goHome(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 17,
                    color: isDark ? Colors.white70 : NskpcColors.bluePrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'На главную',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : NskpcColors.bluePrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlueSidebar(BuildContext context, bool isDark) {
    return Container(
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
              children: tabs
                  .map((tab) => _buildBlueNavItem(context, tab, isDark))
                  .toList(),
            ),
          ),
          Divider(
            height: 1,
            color: isDark ? Colors.white12 : NskpcColors.blueBorder,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Text(
              NskpcBrand.basedOnRustDesk,
              style: TextStyle(
                fontSize: 11,
                color: isDark ? Colors.white54 : NskpcColors.blueTextMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlueNavItem(
      BuildContext context, NskpcSettingsTabItem<T> tab, bool isDark) {
    return Obx(() {
      final selected = tab.key == selectedTab.value;
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Material(
          color: selected ? NskpcColors.bluePrimary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            hoverColor: selected
                ? NskpcColors.bluePrimaryHover
                : (isDark ? Colors.white10 : const Color(0xFFE4ECF7)),
            onTap: () => onSelectTab(tab.key),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    selected ? tab.selectedIcon : tab.unselectedIcon,
                    size: 19,
                    color: selected
                        ? Colors.white
                        : (isDark ? Colors.white70 : NskpcColors.blueDark),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      translate(tab.label),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected
                            ? Colors.white
                            : (isDark
                                ? Colors.white
                                : NskpcColors.blueTextDark),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Карточка секции настроек в фирменном стиле NSKPC Доступ (Фиолетовый / Синий).
class NskpcSettingsCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final List<Widget>? titleSuffix;

  const NskpcSettingsCard({
    Key? key,
    required this.title,
    required this.children,
    this.titleSuffix,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final ctrl = NskpcUiController.to;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final isBlue = ctrl.variant.value == NskpcUiVariant.blue;
      final radius = isBlue ? 14.0 : 12.0;
      final borderColor = isDark
          ? Colors.white12
          : (isBlue ? NskpcColors.blueBorder : const Color(0xFFE2E6F0));
      final titleColor = isDark
          ? Colors.white
          : (isBlue ? NskpcColors.blueTextDark : NskpcColors.purpleTextDark);
      final cardBg = isDark ? const Color(0xFF1F222A) : Colors.white;
      final shadowColor = isBlue
          ? const Color(0xFF1A3A6E).withOpacity(0.06)
          : const Color(0xFF2E2656).withOpacity(0.06);

      return Row(
        children: [
          Flexible(
            child: SizedBox(
              width: 600,
              child: Container(
                margin: const EdgeInsets.only(left: 20, right: 20, top: 14),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: borderColor, width: 1),
                  boxShadow: isDark
                      ? null
                      : [
                          BoxShadow(
                            color: shadowColor,
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 13, 14, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              textAlign: TextAlign.start,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: titleColor,
                              ),
                            ),
                          ),
                          ...?titleSuffix,
                        ],
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    const SizedBox(height: 6),
                    ...children.map((e) => e.marginOnly(top: 4, right: 15)),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

/// Фирменный баннер с лицензией и копирайтом на вкладке «О программе».
class NskpcSettingsAboutBanner extends StatelessWidget {
  final String primaryText;
  final String sloganText;

  const NskpcSettingsAboutBanner({
    Key? key,
    required this.primaryText,
    required this.sloganText,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final ctrl = NskpcUiController.to;
    return Obx(() {
      final isBlue = ctrl.variant.value == NskpcUiVariant.blue;
      final gradientColors = isBlue
          ? const [Color(0xFF1D4E9E), NskpcColors.bluePrimary]
          : const [NskpcColors.purpleSidebarTop, NskpcColors.purplePrimary];

      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradientColors,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 14),
        child: SelectionArea(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      primaryText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    if (sloganText.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        sloganText,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
