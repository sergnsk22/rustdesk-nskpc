warning: in the working copy of 'flutter/lib/common.dart', LF will be replaced by CRLF the next time Git touches it
warning: in the working copy of 'flutter/lib/desktop/pages/desktop_setting_page.dart', LF will be replaced by CRLF the next time Git touches it
[1mdiff --git a/flutter/lib/common.dart b/flutter/lib/common.dart[m
[1mindex 5063a8174..ba16e638a 100644[m
[1m--- a/flutter/lib/common.dart[m
[1m+++ b/flutter/lib/common.dart[m
[36m@@ -1472,22 +1472,22 @@[m [mWidget msgboxIcon(String type) {[m
 [m
 String? _nskpcConnectionErrorHint(String rawText, String translatedText) {[m
   final combined = '${rawText.toLowerCase()} ${translatedText.toLowerCase()}';[m
[31m-  if (combined.contains('offline') || combined.contains('РЅРµ РІ СЃРµС‚Рё')) {[m
[31m-    return 'РџСЂРѕРІРµСЂСЊС‚Рµ, РІРєР»СЋС‡С‘РЅ Р»Рё СѓРґР°Р»С‘РЅРЅС‹Р№ РџРљ, РµСЃС‚СЊ Р»Рё РёРЅС‚РµСЂРЅРµС‚ Рё Р·Р°РїСѓС‰РµРЅР° Р»Рё СЃР»СѓР¶Р±Р° NSKPC Р”РѕСЃС‚СѓРї.';[m
[32m+[m[32m  if (combined.contains('offline') || combined.contains('не в сети')) {[m
[32m+[m[32m    return 'Проверьте, включён ли удалённый ПК, есть ли интернет и запущена ли служба NSKPC Доступ.';[m
   }[m
[31m-  if (combined.contains('does not exist') || combined.contains('РЅРµ СЃСѓС‰РµСЃС‚РІСѓРµС‚')) {[m
[31m-    return 'РџСЂРѕРІРµСЂСЊС‚Рµ РїСЂР°РІРёР»СЊРЅРѕСЃС‚СЊ РІРІРµРґС‘РЅРЅРѕРіРѕ ID СѓСЃС‚СЂРѕР№СЃС‚РІР°.';[m
[32m+[m[32m  if (combined.contains('does not exist') || combined.contains('не существует')) {[m
[32m+[m[32m    return 'Проверьте правильность введённого ID устройства.';[m
   }[m
   if (combined.contains('deadline') ||[m
       combined.contains('timed out') ||[m
[31m-      combined.contains('С‚Р°Р№Рј-Р°СѓС‚') ||[m
[31m-      combined.contains('РІСЂРµРјСЏ РѕР¶РёРґР°РЅРёСЏ')) {[m
[31m-    return 'РЎРµСЂРІРµСЂ РёР»Рё СѓРґР°Р»С‘РЅРЅС‹Р№ РџРљ РЅРµ РѕС‚РІРµС‚РёР»Рё РІРѕРІСЂРµРјСЏ. РџСЂРѕРІРµСЂСЊС‚Рµ СЃРµС‚СЊ Рё РЅР°СЃС‚СЂРѕР№РєРё Р±СЂР°РЅРґРјР°СѓСЌСЂР°.';[m
[32m+[m[32m      combined.contains('тайм-аут') ||[m
[32m+[m[32m      combined.contains('время ожидания')) {[m
[32m+[m[32m    return 'Сервер или удалённый ПК не ответили вовремя. Проверьте сеть и настройки брандмауэра.';[m
   }[m
   if (combined.contains('refused') ||[m
       combined.contains('rejected') ||[m
[31m-      combined.contains('РѕС‚РєР»РѕРЅРµРЅ')) {[m
[31m-    return 'РџРѕРґРєР»СЋС‡РµРЅРёРµ РѕС‚РєР»РѕРЅРµРЅРѕ СѓРґР°Р»С‘РЅРЅРѕР№ СЃС‚РѕСЂРѕРЅРѕР№ РёР»Рё РѕРіСЂР°РЅРёС‡РµРЅРѕ РЅР°СЃС‚СЂРѕР№РєР°РјРё РґРѕСЃС‚СѓРїР°.';[m
[32m+[m[32m      combined.contains('отклонен')) {[m
[32m+[m[32m    return 'Подключение отклонено удалённой стороной или ограничено настройками доступа.';[m
   }[m
   return null;[m
 }[m
[36m@@ -1526,7 +1526,7 @@[m [mclass _NskpcCopyErrorButtonState extends State<_NskpcCopyErrorButton> {[m
         ? const Color(0xFF16A34A)[m
         : (isDark ? Colors.white60 : const Color(0xFF64748B));[m
     return Tooltip([m
[31m-      message: _copied ? 'РЎРєРѕРїРёСЂРѕРІР°РЅРѕ' : 'РљРѕРїРёСЂРѕРІР°С‚СЊ С‚РµРєСЃС‚ РѕС€РёР±РєРё',[m
[32m+[m[32m      message: _copied ? 'Скопировано' : 'Копировать текст ошибки',[m
       child: InkWell([m
         onTap: _copy,[m
         borderRadius: BorderRadius.circular(6),[m
[1mdiff --git a/flutter/lib/desktop/pages/desktop_setting_page.dart b/flutter/lib/desktop/pages/desktop_setting_page.dart[m
[1mindex 21f5a5752..160a37dab 100644[m
[1m--- a/flutter/lib/desktop/pages/desktop_setting_page.dart[m
[1m+++ b/flutter/lib/desktop/pages/desktop_setting_page.dart[m
[36m@@ -613,7 +613,7 @@[m [mclass _GeneralState extends State<_General> {[m
       if (!isWeb)[m
         Tooltip([m
           message:[m
[31m-              'Р•СЃР»Рё ID РЅРµ РЅР°Р№РґРµРЅ РЅР° СЃРµСЂРІРµСЂРµ NSKPC РёР»Рё РЅРµС‚ РїРѕРґРєР»СЋС‡РµРЅРёСЏ, Р°РІС‚РѕРјР°С‚РёС‡РµСЃРєРё РїСЂРѕР±РѕРІР°С‚СЊ РїСѓР±Р»РёС‡РЅС‹Р№ СЃРµСЂРІРµСЂ RustDesk (РґР»СЏ РєР»РёРµРЅС‚РѕРІ СЃ РєР»Р°СЃСЃРёС‡РµСЃРєРёРј RustDesk).',[m
[32m+[m[32m              'Если ID не найден на сервере NSKPC или нет подключения, автоматически пробовать публичный сервер RustDesk (для клиентов с классическим RustDesk).',[m
           child: InkWell([m
             borderRadius: BorderRadius.circular(8),[m
             onTap: () async {[m
[36m@@ -645,7 +645,7 @@[m [mclass _GeneralState extends State<_General> {[m
                   const SizedBox(width: 4),[m
                   Expanded([m
                     child: Text([m
[31m-                      'РџСЂРѕР±РѕРІР°С‚СЊ РїСѓР±Р»РёС‡РЅС‹Р№ RustDesk, РµСЃР»Рё РЅРµС‚ РїРѕРґРєР»СЋС‡РµРЅРёСЏ С‡РµСЂРµР· СЃРµСЂРІРµСЂ NSKPC',[m
[32m+[m[32m                      'Пробовать публичный RustDesk, если нет подключения через сервер NSKPC',[m
                       style: TextStyle(fontSize: _kContentFontSize),[m
                     ),[m
                   ),[m
