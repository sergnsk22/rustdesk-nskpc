import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../common.dart';
import '../../models/peer_model.dart';
import '../../models/platform_model.dart';

/// Быстрое подключение по RDP через туннель NSKPC-Remote.
///
/// Статус RDP (включён ли «Удалённый рабочий стол» и на каком порту) хост передаёт в
/// `platform_additions` при обычном подключении; здесь он сохраняется в параметрах пира
/// (`nskpc_rdp_port`: порт или `0`, если RDP выключен). Пока статус неизвестен, пункт
/// меню не показывается.
class NskpcRdp {
  static const String _optPort = 'nskpc_rdp_port';

  /// Сохраняет статус, пришедший от хоста (`platform_additions['nskpc_rdp']`).
  static void saveStatus(String peerId, dynamic status) {
    try {
      if (status is! Map) return;
      final enabled = status['enabled'] == true;
      final rawPort = status['port'];
      final port = rawPort is num ? rawPort.toInt() : 3389;
      final value = enabled ? port.toString() : '0';
      if (bind.mainGetPeerOptionSync(id: peerId, key: _optPort) != value) {
        bind.mainSetPeerOption(id: peerId, key: _optPort, value: value);
      }
    } catch (_) {}
  }

  static int port(String peerId) =>
      int.tryParse(bind.mainGetPeerOptionSync(id: peerId, key: _optPort)) ?? 0;

  static bool isEnabled(String peerId) => port(peerId) > 0;

  static String _peerTitle(Peer peer) => peer.alias.isNotEmpty
      ? peer.alias
      : (peer.hostname.isNotEmpty ? peer.hostname : peer.id);

  /// «Подключиться»: есть сохранённые данные, запускаем сразу, иначе спрашиваем.
  static void connect(Peer peer, VoidCallback launch) {
    if (bind.mainNskpcRdpHasCred(id: peer.id)) {
      launch();
      return;
    }
    _credentialsDialog(
      title: 'Подключение по RDP: ${_peerTitle(peer)}',
      okText: 'Подключиться',
      initialUser: '',
      note: 'Логин и пароль Windows на удалённом компьютере. '
          'Если оставить пустыми, их спросит сам клиент RDP.',
      onOk: (user, password, save) {
        if (user.isNotEmpty || password.isNotEmpty) {
          if (save) {
            final err = bind.mainNskpcRdpSaveCred(
                id: peer.id, user: user, password: password);
            if (err.isNotEmpty) {
              showToast(err);
              return;
            }
          } else {
            bind.mainNskpcRdpSetOnce(
                id: peer.id, user: user, password: password);
          }
        }
        launch();
      },
    );
  }

  /// «Изменить учётные данные RDP».
  static void showCredentialsDialog(Peer peer) {
    final hasSaved = bind.mainNskpcRdpHasCred(id: peer.id);
    _credentialsDialog(
      title: 'Учётные данные RDP: ${_peerTitle(peer)}',
      okText: 'Сохранить',
      initialUser: hasSaved ? bind.mainNskpcRdpSavedUser(id: peer.id) : '',
      note: hasSaved
          ? 'Сохранены логин и пароль. Введите новый пароль, чтобы заменить их.'
          : 'Данные хранятся в программе в зашифрованном виде (Windows DPAPI).',
      showSave: false,
      onForget: hasSaved
          ? () {
              bind.mainNskpcRdpForgetCred(id: peer.id);
              showToast('Учётные данные удалены');
            }
          : null,
      onOk: (user, password, _) {
        if (user.isEmpty && password.isEmpty) {
          showToast('Введите логин и пароль');
          return;
        }
        final err = bind.mainNskpcRdpSaveCred(
            id: peer.id, user: user, password: password);
        showToast(err.isEmpty ? 'Сохранено' : err);
      },
    );
  }

  /// «Создать ярлык для подключения на рабочий стол».
  static void showShortcutDialog(Peer peer) {
    final detected = port(peer.id);
    final nameC = TextEditingController(text: _peerTitle(peer));
    final portC = TextEditingController(text: (detected > 0 ? detected : 3389).toString());
    final userC = TextEditingController(
        text: bind.mainNskpcRdpHasCred(id: peer.id)
            ? bind.mainNskpcRdpSavedUser(id: peer.id)
            : '');
    final passC = TextEditingController();
    final secure = true.obs;
    final save = true.obs;

    gFFI.dialogManager.show((setState, close, context) {
      void submit() {
        final name = nameC.text.trim();
        final p = int.tryParse(portC.text.trim()) ?? 0;
        if (name.isEmpty) {
          showToast('Введите имя ярлыка');
          return;
        }
        if (p <= 0 || p > 65535) {
          showToast('Неверный порт');
          return;
        }
        final user = userC.text.trim();
        final password = passC.text;
        if (save.value && (user.isNotEmpty || password.isNotEmpty)) {
          final err = bind.mainNskpcRdpSaveCred(
              id: peer.id, user: user, password: password);
          if (err.isNotEmpty) {
            showToast(err);
            return;
          }
        }
        bind.mainSetPeerOption(id: peer.id, key: 'rdp_port', value: p.toString());
        final err = bind.mainNskpcRdpCreateShortcut(
            id: peer.id, name: name, port: p);
        close();
        showToast(err.isEmpty ? 'Ярлык создан на рабочем столе' : err);
      }

      return CustomAlertDialog(
        title: const Text('Ярлык для подключения по RDP'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameC,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Имя ярлыка'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: portC,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'Порт RDP на удалённом ПК', hintText: '3389'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: userC,
                decoration:
                    const InputDecoration(labelText: 'Логин (необязательно)'),
              ),
              const SizedBox(height: 8),
              Obx(() => TextField(
                    controller: passC,
                    obscureText: secure.value,
                    decoration: InputDecoration(
                      labelText: 'Пароль (необязательно)',
                      suffixIcon: IconButton(
                        onPressed: () => secure.value = !secure.value,
                        icon: Icon(secure.value
                            ? Icons.visibility_off
                            : Icons.visibility),
                      ),
                    ),
                  )),
              Obx(() => CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: save.value,
                    onChanged: (v) => save.value = v ?? false,
                    title: const Text('Сохранить учётные данные в программе',
                        style: TextStyle(fontSize: 13)),
                  )),
              const Text(
                'Логин и пароль в ярлык не записываются: они хранятся в '
                'программе в зашифрованном виде. Без галочки данные не сохраняются.',
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          dialogButton('Отмена', onPressed: close, isOutline: true),
          dialogButton('Создать', onPressed: submit),
        ],
        onSubmit: submit,
        onCancel: close,
      );
    });
  }

  static void _credentialsDialog({
    required String title,
    required String okText,
    required String initialUser,
    required void Function(String user, String password, bool save) onOk,
    String? note,
    bool showSave = true,
    VoidCallback? onForget,
  }) {
    final userC = TextEditingController(text: initialUser);
    final passC = TextEditingController();
    final secure = true.obs;
    final save = true.obs;

    gFFI.dialogManager.show((setState, close, context) {
      void submit() {
        final user = userC.text.trim();
        final password = passC.text;
        close();
        onOk(user, password, save.value);
      }

      return CustomAlertDialog(
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(note, style: const TextStyle(fontSize: 12)),
                ),
              TextField(
                controller: userC,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Логин'),
              ),
              const SizedBox(height: 8),
              Obx(() => TextField(
                    controller: passC,
                    obscureText: secure.value,
                    decoration: InputDecoration(
                      labelText: 'Пароль',
                      suffixIcon: IconButton(
                        onPressed: () => secure.value = !secure.value,
                        icon: Icon(secure.value
                            ? Icons.visibility_off
                            : Icons.visibility),
                      ),
                    ),
                  )),
              if (showSave)
                Obx(() => CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: save.value,
                      onChanged: (v) => save.value = v ?? false,
                      title: const Text('Сохранить учётные данные в программе',
                          style: TextStyle(fontSize: 13)),
                    )),
            ],
          ),
        ),
        actions: [
          dialogButton('Отмена', onPressed: close, isOutline: true),
          if (onForget != null)
            dialogButton('Удалить', onPressed: () {
              close();
              onForget();
            }, isOutline: true),
          dialogButton(okText, onPressed: submit),
        ],
        onSubmit: submit,
        onCancel: close,
      );
    });
  }
}
