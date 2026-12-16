//! NSKPC-Remote: фирменное имя и адрес собственного сервера, зашиваемые при сборке.
//!
//! Значения берутся из переменных окружения компиляции (в CI это секреты репозитория):
//! NSKPC_RENDEZVOUS_SERVER, NSKPC_RELAY_SERVER, NSKPC_API_SERVER, NSKPC_RS_PUB_KEY.
//! Пустые значения не применяются, тогда клиент использует настройки по умолчанию.
use hbb_common::base64::{engine::general_purpose::STANDARD, Engine as _};
use hbb_common::config;

pub const APP_NAME: &str = "NSKPC-Remote";

/// Видимое название для ярлыков на рабочем столе и в меню «Пуск».
pub const SHORTCUT_NAME: &str = "NSKPC Доступ";

// Имя не "RustDesk" => is_custom_client() == true: отключены проверка и автообновление
// с серверов оригинального проекта, а установка идёт в каталог и службу NSKPC-Remote.
pub fn apply() {
    *config::APP_NAME.write().unwrap() = APP_NAME.to_owned();
    let baked = [
        ("custom-rendezvous-server", option_env!("NSKPC_RENDEZVOUS_SERVER")),
        ("relay-server", option_env!("NSKPC_RELAY_SERVER")),
        ("api-server", option_env!("NSKPC_API_SERVER")),
        ("key", option_env!("NSKPC_RS_PUB_KEY")),
    ];
    let mut settings = config::OVERWRITE_SETTINGS.write().unwrap();
    for (key, value) in baked {
        let value = value.unwrap_or_default().trim();
        if !value.is_empty() {
            settings.insert(key.to_owned(), value.to_owned());
        }
    }
}

/// Идентификатор ключа подписи обновлений (должен совпадать с nskpc/update_tools.py).
pub const UPDATE_KEY_ID: &str = "nskpc-ed25519-1";

/// Репозиторий GitHub (`владелец/имя`), откуда берутся обновления. Задаётся при сборке
/// переменной NSKPC_UPDATE_REPO (в CI это github.repository). Других источников нет.
pub fn update_repo() -> Option<(&'static str, &'static str)> {
    let repo = option_env!("NSKPC_UPDATE_REPO")?.trim();
    let (owner, name) = repo.split_once('/')?;
    let valid = |s: &str| {
        !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'))
    };
    if valid(owner) && valid(name) {
        Some((owner, name))
    } else {
        None
    }
}

/// Публичный ключ Ed25519 (base64, 32 байта), которым должны быть подписаны обновления.
pub fn update_public_key() -> Option<[u8; 32]> {
    let decoded = STANDARD.decode(option_env!("NSKPC_UPDATE_PUBKEY")?.trim()).ok()?;
    decoded.try_into().ok()
}

/// Обновления работают только если заданы и репозиторий, и ключ.
pub fn updates_enabled() -> bool {
    update_repo().is_some() && update_public_key().is_some()
}
