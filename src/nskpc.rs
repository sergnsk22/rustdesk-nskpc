//! NSKPC-Remote: фирменное имя, адрес собственного сервера и перенос ID со старой версии.
//!
//! Значения берутся из переменных окружения компиляции (в CI это секреты репозитория):
//! NSKPC_RENDEZVOUS_SERVER, NSKPC_RELAY_SERVER, NSKPC_API_SERVER, NSKPC_RS_PUB_KEY.
//! Пустые значения не применяются, тогда клиент использует настройки по умолчанию.
use hbb_common::base64::{engine::general_purpose::STANDARD, Engine as _};
use hbb_common::config;
use std::{
    fs,
    path::{Component, Path, PathBuf},
    sync::Once,
};

pub const APP_NAME: &str = "NSKPC-Remote";

/// Видимое название для ярлыков на рабочем столе и в меню «Пуск».
pub const SHORTCUT_NAME: &str = "NSKPC Доступ";

/// Предыдущие имена клиента (по приоритету), откуда на первом запуске переносится ID и ключи.
const LEGACY_APP_NAMES: &[&str] = &["RustDesk", "NSKPC-Desk"];
const MIGRATION_MARKER_FILE: &str = "nskpc_migrated_from.txt";
const LEGACY_WARN_SHOWN_KEY: &str = "nskpc-legacy-warn-shown";

static MIGRATE_ONCE: Once = Once::new();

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
    drop(settings);

    apply_default_settings();
    MIGRATE_ONCE.call_once(migrate_legacy_identity_if_needed);
}

// Default settings (non-forced): applied unless the user changes them.
fn apply_default_settings() {
    const DISPLAY_DEFAULTS: [(&str, &str); 3] = [
        ("view_style", "adaptive"),
        ("follow_remote_cursor", "Y"),
        ("disable_audio", "Y"),
    ];
    {
        let mut display = config::DEFAULT_DISPLAY_SETTINGS.write().unwrap();
        for (key, value) in DISPLAY_DEFAULTS {
            display.entry(key.to_owned()).or_insert_with(|| value.to_owned());
        }
    }
    config::DEFAULT_SETTINGS
        .write()
        .unwrap()
        .entry("allow-remote-config-modification".to_owned())
        .or_insert_with(|| "Y".to_owned());
}

fn has_non_empty_toml_string(content: &str, key: &str) -> bool {
    for line in content.lines() {
        let line = line.trim();
        if let Some(rest) = line.strip_prefix(key) {
            let rest = rest.trim_start();
            if let Some(val) = rest.strip_prefix('=') {
                let val = val.trim();
                if let Some(inner) = val
                    .strip_prefix('\'')
                    .and_then(|s| s.strip_suffix('\''))
                    .or_else(|| val.strip_prefix('"').and_then(|s| s.strip_suffix('"')))
                {
                    if !inner.trim().is_empty() {
                        return true;
                    }
                }
            }
        }
    }
    false
}

fn has_legacy_id(content: &str) -> bool {
    has_non_empty_toml_string(content, "id") || has_non_empty_toml_string(content, "enc_id")
}

/// Строит путь к конфигу предыдущего клиента на основе текущего пути `Config::file()`.
/// Корректно работает и в пользовательском профиле, и в профиле службы Windows, а также на Linux/macOS.
fn derive_legacy_config_path(dst: &Path, current_app: &str, legacy_app: &str) -> Option<PathBuf> {
    let file_name = dst.file_name()?.to_str()?;
    let expected_file = format!("{current_app}.toml");
    if !file_name.eq_ignore_ascii_case(&expected_file) {
        return None;
    }

    let parent = dst.parent()?;
    let mut rebuilt = PathBuf::new();
    for comp in parent.components() {
        match comp {
            Component::Normal(seg) => {
                if let Some(s) = seg.to_str() {
                    if s.eq_ignore_ascii_case(current_app) {
                        if s == current_app.to_lowercase() {
                            rebuilt.push(legacy_app.to_lowercase());
                        } else {
                            rebuilt.push(legacy_app);
                        }
                        continue;
                    }
                }
                rebuilt.push(seg);
            }
            other => rebuilt.push(other.as_os_str()),
        }
    }
    rebuilt.push(format!("{legacy_app}.toml"));
    if rebuilt == dst {
        None
    } else {
        Some(rebuilt)
    }
}

fn legacy_config_candidates(dst: &Path) -> Vec<(&'static str, PathBuf)> {
    let mut out = Vec::new();
    for &legacy in LEGACY_APP_NAMES {
        if let Some(sibling) = derive_legacy_config_path(dst, APP_NAME, legacy) {
            out.push((legacy, sibling));
        }
        #[cfg(target_os = "windows")]
        {
            let win_root = std::env::var("SystemRoot").unwrap_or_else(|_| "C:\\Windows".to_owned());
            for base in [
                format!("{win_root}\\ServiceProfiles\\LocalService\\AppData\\Roaming"),
                format!("{win_root}\\System32\\config\\systemprofile\\AppData\\Roaming"),
            ] {
                let candidate = PathBuf::from(base)
                    .join(legacy)
                    .join("config")
                    .join(format!("{legacy}.toml"));
                if !out.iter().any(|(_, p)| p == &candidate) {
                    out.push((legacy, candidate));
                }
            }
        }
    }
    out
}

fn migration_marker_path() -> Option<PathBuf> {
    config::Config::file()
        .parent()
        .map(|p| p.join(MIGRATION_MARKER_FILE))
}

/// Однократно при первом запуске (когда `NSKPC-Remote.toml` ещё нет) переносит ID и ключи
/// из предыдущей версии (`RustDesk` или `NSKPC-Desk`).
const DATA_MIGRATION_MARKER_FILE: &str = "nskpc_data_migrated.txt";

fn copy_dir_missing_files(src_dir: &Path, dst_dir: &Path) {
    let Ok(entries) = fs::read_dir(src_dir) else {
        return;
    };
    if fs::create_dir_all(dst_dir).is_err() {
        return;
    }
    for entry in entries.flatten() {
        let src_path = entry.path();
        let dst_path = dst_dir.join(entry.file_name());
        if src_path.is_dir() {
            copy_dir_missing_files(&src_path, &dst_path);
        } else if src_path.is_file() && !dst_path.exists() {
            let _ = fs::copy(&src_path, &dst_path);
        }
    }
}

fn migrate_legacy_data_if_needed(dst: &Path) {
    let Some(dst_dir) = dst.parent() else {
        return;
    };
    let marker = dst_dir.join(DATA_MIGRATION_MARKER_FILE);
    if marker.exists() {
        return;
    }

    for (legacy, src) in legacy_config_candidates(dst) {
        let Some(src_dir) = src.parent() else {
            continue;
        };
        if !src_dir.is_dir() {
            continue;
        }
        let has_peers = src_dir.join("peers").is_dir();
        let has_cfg2 = src_dir.join(format!("{legacy}2.toml")).is_file();
        let has_local = src_dir.join(format!("{legacy}_local.toml")).is_file();
        if !has_peers && !has_cfg2 && !has_local {
            continue;
        }
        if fs::create_dir_all(dst_dir).is_err() {
            return;
        }
        if has_peers {
            copy_dir_missing_files(&src_dir.join("peers"), &dst_dir.join("peers"));
        }
        for suffix in ["2.toml", "_local.toml", "_ab.toml", "_group.toml"] {
            let src_file = src_dir.join(format!("{legacy}{suffix}"));
            let dst_file = dst_dir.join(format!("{APP_NAME}{suffix}"));
            if src_file.is_file() && !dst_file.metadata().map(|m| m.len() > 0).unwrap_or(false) {
                let _ = fs::copy(&src_file, &dst_file);
            }
        }
        let _ = fs::write(&marker, legacy);
        return;
    }
}

fn migrate_legacy_identity_if_needed() {
    let dst = config::Config::file();
    if !dst.metadata().map(|m| m.len() > 0).unwrap_or(false) {
        for (legacy, src) in legacy_config_candidates(&dst) {
            let Ok(content) = fs::read_to_string(&src) else {
                continue;
            };
            if !has_legacy_id(&content) {
                continue;
            }
            if let Some(parent) = dst.parent() {
                if fs::create_dir_all(parent).is_err() {
                    break;
                }
                if fs::copy(&src, &dst).is_ok() {
                    let _ = fs::write(parent.join(MIGRATION_MARKER_FILE), legacy);
                    break;
                }
            }
        }
    }
    migrate_legacy_data_if_needed(&dst);
}

#[cfg(target_os = "windows")]
fn detect_legacy_windows_service() -> Option<&'static str> {
    use winreg::{enums::HKEY_LOCAL_MACHINE, RegKey};
    let hklm = RegKey::predef(HKEY_LOCAL_MACHINE);
    for &legacy in LEGACY_APP_NAMES {
        let key = format!("SYSTEM\\CurrentControlSet\\Services\\{legacy}");
        if hklm.open_subkey(&key).is_ok() {
            return Some(legacy);
        }
    }
    None
}

/// Возвращает название предыдущего клиента (`RustDesk` / `NSKPC-Desk`), если при первом запуске
/// был перенесён ID и одноразовое предупреждение ещё не показывалось.
pub fn pending_legacy_migration_notice() -> String {
    if config::LocalConfig::get_option(LEGACY_WARN_SHOWN_KEY) == "Y" {
        return String::new();
    }
    if let Some(marker) = migration_marker_path() {
        if let Ok(raw) = fs::read_to_string(&marker) {
            let legacy = raw.trim();
            if !legacy.is_empty() {
                return legacy.to_owned();
            }
        }
    }
    // Запасная проверка на случай тихой MSI-установки, когда служба перенесла ID в системном профиле,
    // а пользовательского RustDesk.toml в %APPDATA% ранее не было.
    #[cfg(target_os = "windows")]
    if crate::platform::windows::is_installed() {
        if let Some(legacy) = detect_legacy_windows_service() {
            return legacy.to_owned();
        }
    }
    String::new()
}

/// Фиксирует показ предупреждения, чтобы оно больше никогда не появлялось, и удаляет маркер.
pub fn clear_legacy_migration_notice() {
    config::LocalConfig::set_option(LEGACY_WARN_SHOWN_KEY.to_owned(), "Y".to_owned());
    if let Some(marker) = migration_marker_path() {
        let _ = fs::remove_file(marker);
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

/// nskpc-coord URL. Empty means the feature is completely off.
pub fn coord_server() -> Option<String> {
    let local = hbb_common::config::LocalConfig::get_option("nskpc-coord-server");
    let local = local.trim();
    if !local.is_empty() {
        return Some(local.to_owned());
    }
    option_env!("NSKPC_COORD_SERVER")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}
