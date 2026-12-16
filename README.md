# NSKPC-Desk

Клиент удалённой поддержки **NSKPC — Новосибирский компьютерный сервис** (https://nskpc.ru).
Основан на [RustDesk](https://github.com/rustdesk/rustdesk) (AGPL-3.0, см. `LICENCE`), работает только через сервер NSKPC.

## Первичная настройка (один раз)

1. Создайте ключи подписи обновлений: `pip install cryptography && python3 nskpc/update_tools.py genkey`
2. В репозитории: Settings → Secrets and variables → Actions → New repository secret:

| Секрет | Значение |
|---|---|
| `NSKPC_RENDEZVOUS_SERVER` | адрес вашего hbbs (обязателен) |
| `NSKPC_RS_PUB_KEY` | публичный ключ сервера, содержимое `id_ed25519.pub` (обязателен) |
| `NSKPC_RELAY_SERVER` | адрес hbbr, если отличается (по желанию) |
| `NSKPC_API_SERVER` | адрес API (по желанию) |
| `NSKPC_UPDATE_PUBKEY` | PUBLIC из шага 1 (обязателен) |
| `NSKPC_UPDATE_SIGNING_KEY` | PRIVATE из шага 1 (обязателен, никому не показывать) |

3. Сабмодуль: `git submodule update --init libs/hbb_common && git -C libs/hbb_common checkout 4aa4ed26519b15ede45ca3fa5b955c687b4cd3ae && git add libs/hbb_common`
4. Репозиторий и его Releases должны быть **публичными** (клиенты скачивают обновления без авторизации).

## Выпуск версии

```
python3 nskpc/bump_version.py 1.5.6
git commit -am "NSKPC-Desk 1.5.6" && git tag v1.5.6 && git push && git push --tags
```

Workflow `NSKPC-Desk Windows` соберёт `NSKPC-Desk-<версия>-x86_64.exe` (один файл, он же установщик) и `.msi`,
подпишет метаданные обновления и опубликует релиз. Тег **обязан** быть `vX.Y.Z` и равен версии в `Cargo.toml`.
Ручной запуск (Actions → Run workflow) с тегом `nightly` делает пробную неподписанную сборку: клиенты её не получают.

## Как работает автообновление

Клиент раз в сутки читает `api.github.com/repos/<этот репозиторий>/releases/latest`, скачивает `rustdesk-update.json`
и `.sig` из релиза, проверяет подпись **вашим** ключом и SHA-256 файла, затем обновляется. Ключ и серверы
оригинального RustDesk не используются. Если обновить не удалось (нет подписи, неверный тег), клиент просто не обновляется.

## Настройки по умолчанию

Заданы в `src/nskpc.rs` (функция `apply_default_settings`). Это умолчания, а не запрет: если пользователь сам
изменил параметр, его выбор сохраняется. Сейчас: адаптивный масштаб, следовать за удалённым курсором, звук выключен
(в сеансе есть отдельная кнопка звука на верхней панели), разрешено удалённое изменение конфигурации.

## Что изменено относительно upstream

Список файлов — `nskpc/nskpc-changes.patch` (`patch -p2` к чистому исходнику RustDesk). Новый код: `src/nskpc.rs`.
Обновление до новой версии RustDesk: распакуйте свежий upstream, примените патч, скопируйте `nskpc/`, `.github/workflows/nskpc-windows.yml`
и перегенерируйте значки (`python3 nskpc/gen_icons.py`).

## Важно

- Имя приложения `NSKPC-Desk` означает **отдельную папку настроек**: у клиента будет новый ID и пароль, а не ID прежнего RustDesk.
- Файлы не подписаны сертификатом Windows, SmartScreen может предупреждать.
- Клиенты со старым RustDesk (например, 1.2.7) сами в NSKPC-Desk не обновятся: первую установку нужно сделать вручную.
