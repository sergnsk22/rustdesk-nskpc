//! NSKPC: быстрое подключение по RDP через туннель NSKPC-Remote.
//!
//! Схема работы (Windows):
//! 1. Ярлык на рабочем столе запускает `NSKPC-Remote.exe --rdp <peer_id> --rdp-port <порт>`.
//! 2. Туннель (существующий `port_forward::listen`) поднимается на уникальном адресе
//!    `127.0.0.2 ..= 127.0.0.254` и свободном порту, а не на `127.0.0.1`: так сохранённые
//!    Windows учётные данные `TERMSRV/<адрес>` разных рабочих столов не затирают друг друга.
//! 3. Логин и пароль берутся из зашифрованного (DPAPI) хранилища программы и записываются
//!    прямо через WinAPI `CredWriteW` (`CRED_PERSIST_SESSION`). `cmdkey.exe` не используется,
//!    поэтому пароль не попадает в командную строку процессов.
//! 4. Запускается `mstsc.exe /v:<адрес>:<порт>`. Когда он закрывается, запись удаляется через
//!    `CredDeleteW`, затем закрывается туннель.
//!
//! Другие ОС: платформенный слой оставлен заглушкой (см. `mod imp` для не-Windows).

use std::{
    collections::{HashMap, HashSet},
    net::Ipv4Addr,
    sync::{
        atomic::AtomicUsize,
        Arc, Mutex, OnceLock,
    },
};

/// Параметр пира, где хранится логин и пароль, защищённые DPAPI (hex).
const OPT_CRED: &str = "nskpc_rdp_cred";

// ---------------------------------------------------------------------------
// Аренда уникального loopback-адреса на время сеанса
// ---------------------------------------------------------------------------

static USED_OCTETS: Mutex<Option<HashSet<u8>>> = Mutex::new(None);

/// Занятый на время сеанса адрес `127.0.0.x`. Освобождается при уничтожении.
pub struct Lease {
    octet: u8,
    clients: Arc<AtomicUsize>,
}

impl Lease {
    /// Подбирает свободный адрес из `127.0.0.2 ..= 127.0.0.254`. Занятыми считаются адреса,
    /// которые уже арендованы в этом процессе или у которых уже есть запись `TERMSRV/<адрес>`
    /// (другой процесс программы, остатки аварийного завершения).
    pub fn reserve() -> Option<Lease> {
        #[cfg(windows)]
        {
            let mut guard = USED_OCTETS.lock().unwrap_or_else(|e| e.into_inner());
            let used = guard.get_or_insert_with(HashSet::new);
            let start = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.subsec_nanos())
                .unwrap_or(0)
                % 253;
            for i in 0..253u32 {
                let octet = (2 + (start + i) % 253) as u8;
                if used.contains(&octet) {
                    continue;
                }
                let ip = Ipv4Addr::new(127, 0, 0, octet);
                if imp::credential_exists(&format!("TERMSRV/{}", ip)) {
                    continue;
                }
                used.insert(octet);
                return Some(Lease {
                    octet,
                    clients: Arc::new(AtomicUsize::new(0)),
                });
            }
            None
        }
        #[cfg(not(windows))]
        {
            // TODO(macOS): адреса 127.0.0.2+ на lo0 нужно добавлять отдельно (`ifconfig lo0 alias`),
            // поэтому на не-Windows пока используется только 127.0.0.1.
            Some(Lease {
                octet: 1,
                clients: Arc::new(AtomicUsize::new(0)),
            })
        }
    }

    pub fn ip(&self) -> Ipv4Addr {
        Ipv4Addr::new(127, 0, 0, self.octet)
    }

    /// Счётчик запущенных RDP-клиентов этого туннеля: туннель закрывается, когда закрылся последний.
    pub fn clients(&self) -> Arc<AtomicUsize> {
        self.clients.clone()
    }
}

impl Drop for Lease {
    fn drop(&mut self) {
        let mut guard = USED_OCTETS.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(used) = guard.as_mut() {
            used.remove(&self.octet);
        }
    }
}

// ---------------------------------------------------------------------------
// Хранилище учётных данных RDP (DPAPI, привязка к пользователю Windows)
// ---------------------------------------------------------------------------

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    if s.len() % 2 != 0 {
        return None;
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok())
        .collect()
}

/// Сохраняет логин и пароль пира в зашифрованном виде.
pub fn save_cred(peer_id: &str, user: &str, password: &str) -> Result<(), String> {
    let plain = format!("{}\u{1}{}", user, password).into_bytes();
    let blob = imp::protect(&plain)?;
    crate::ui_interface::set_peer_option(peer_id.to_owned(), OPT_CRED.to_owned(), hex(&blob));
    Ok(())
}

pub fn load_cred(peer_id: &str) -> Option<(String, String)> {
    let stored = crate::ui_interface::get_peer_option(peer_id.to_owned(), OPT_CRED.to_owned());
    if stored.is_empty() {
        return None;
    }
    let plain = imp::unprotect(&unhex(&stored)?).ok()?;
    let text = String::from_utf8(plain).ok()?;
    let (user, password) = text.split_once('\u{1}')?;
    Some((user.to_owned(), password.to_owned()))
}

/// Логин сохранённой записи (пароль наружу не отдаётся).
pub fn saved_user(peer_id: &str) -> Option<String> {
    load_cred(peer_id).map(|(user, _)| user)
}

pub fn forget_cred(peer_id: &str) {
    crate::ui_interface::set_peer_option(peer_id.to_owned(), OPT_CRED.to_owned(), String::new());
}

static ONCE: OnceLock<Mutex<HashMap<String, (String, String)>>> = OnceLock::new();

/// Учётные данные для одного подключения, без записи на диск («Сохранить» не отмечено).
pub fn set_once(peer_id: &str, user: String, password: String) {
    let map = ONCE.get_or_init(|| Mutex::new(HashMap::new()));
    map.lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(peer_id.to_owned(), (user, password));
}

fn take_once(peer_id: &str) -> Option<(String, String)> {
    ONCE.get()?
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(peer_id)
}

/// Откуда брать логин и пароль: разовый ввод, сохранённая запись, старый диалог «RDP»
/// (переменные окружения). Пустая пара: `mstsc` спросит сам.
pub fn take_credentials(peer_id: &str) -> (String, String) {
    if let Some(c) = take_once(peer_id) {
        return c;
    }
    if let Some(c) = load_cred(peer_id) {
        return c;
    }
    (
        std::env::var("rdp_username").unwrap_or_default(),
        std::env::var("rdp_password").unwrap_or_default(),
    )
}

// ---------------------------------------------------------------------------
// Публичный платформенный интерфейс
// ---------------------------------------------------------------------------

/// Записывает учётные данные, запускает RDP-клиент и следит за его жизнью.
/// `on_idle` вызывается, когда закрылся последний клиент туннеля.
pub fn launch(
    ip: Ipv4Addr,
    port: u16,
    user: &str,
    password: &str,
    title: &str,
    clients: Arc<AtomicUsize>,
    on_idle: Box<dyn FnOnce() + Send + 'static>,
) -> Result<(), String> {
    imp::launch(ip, port, user, password, title, clients, on_idle)
}

/// Создаёт на рабочем столе ярлык `--rdp <peer_id> --rdp-port <port>` со значком NSKPC RDP.
pub fn create_shortcut(display_name: &str, peer_id: &str, port: u16) -> Result<(), String> {
    imp::create_shortcut(display_name, peer_id, port)
}

/// Включён ли RDP на этом компьютере и на каком порту. `None`: узнать не удалось или ОС не Windows.
pub fn local_rdp_status() -> Option<(bool, u16)> {
    imp::local_rdp_status()
}

// ---------------------------------------------------------------------------
// Windows
// ---------------------------------------------------------------------------

#[cfg(windows)]
mod imp {
    use std::{
        ffi::c_void,
        net::Ipv4Addr,
        os::windows::{ffi::OsStrExt, process::CommandExt},
        process::Command,
        ptr,
        sync::{
            atomic::{AtomicUsize, Ordering},
            Arc,
        },
        time::Duration,
    };

    const CRED_TYPE_GENERIC: u32 = 1;
    /// Запись живёт до выхода пользователя из Windows: после сбоя программы она не остаётся навсегда.
    const CRED_PERSIST_SESSION: u32 = 1;
    const CRYPTPROTECT_UI_FORBIDDEN: u32 = 1;
    const SYNCHRONIZE: u32 = 0x0010_0000;
    const INFINITE: u32 = 0xFFFF_FFFF;
    const RRF_RT_REG_DWORD: u32 = 0x0000_0010;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const ENTROPY: &[u8] = b"NSKPC-RDP-v1";
    /// Значок ярлыка. Перегенерация: `python res/make_rdp_ico.py`.
    const ICON: &[u8] = include_bytes!("../res/rdp_nskpc.ico");

    #[repr(C)]
    struct FileTime {
        low: u32,
        high: u32,
    }

    #[repr(C)]
    #[allow(non_snake_case)]
    struct CREDENTIALW {
        Flags: u32,
        Type: u32,
        TargetName: *mut u16,
        Comment: *mut u16,
        LastWritten: FileTime,
        CredentialBlobSize: u32,
        CredentialBlob: *mut u8,
        Persist: u32,
        AttributeCount: u32,
        Attributes: *mut c_void,
        TargetAlias: *mut u16,
        UserName: *mut u16,
    }

    #[repr(C)]
    struct DataBlob {
        cb_data: u32,
        pb_data: *mut u8,
    }

    #[link(name = "advapi32")]
    extern "system" {
        fn CredWriteW(credential: *const CREDENTIALW, flags: u32) -> i32;
        fn CredDeleteW(target_name: *const u16, typ: u32, flags: u32) -> i32;
        fn CredReadW(
            target_name: *const u16,
            typ: u32,
            flags: u32,
            credential: *mut *mut CREDENTIALW,
        ) -> i32;
        fn CredFree(buffer: *mut c_void);
        fn RegGetValueW(
            hkey: isize,
            sub_key: *const u16,
            value: *const u16,
            flags: u32,
            typ: *mut u32,
            data: *mut c_void,
            size: *mut u32,
        ) -> i32;
    }

    #[link(name = "crypt32")]
    extern "system" {
        fn CryptProtectData(
            data_in: *const DataBlob,
            description: *const u16,
            entropy: *const DataBlob,
            reserved: *mut c_void,
            prompt: *mut c_void,
            flags: u32,
            data_out: *mut DataBlob,
        ) -> i32;
        fn CryptUnprotectData(
            data_in: *const DataBlob,
            description: *mut *mut u16,
            entropy: *const DataBlob,
            reserved: *mut c_void,
            prompt: *mut c_void,
            flags: u32,
            data_out: *mut DataBlob,
        ) -> i32;
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn LocalFree(mem: *mut c_void) -> *mut c_void;
        fn OpenProcess(access: u32, inherit: i32, pid: u32) -> *mut c_void;
        fn WaitForSingleObject(handle: *mut c_void, millis: u32) -> u32;
        fn CloseHandle(handle: *mut c_void) -> i32;
        fn GetLastError() -> u32;
    }

    fn wide(s: &str) -> Vec<u16> {
        std::ffi::OsStr::new(s)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect()
    }

    pub fn credential_exists(target: &str) -> bool {
        let target = wide(target);
        let mut cred: *mut CREDENTIALW = ptr::null_mut();
        unsafe {
            if CredReadW(target.as_ptr(), CRED_TYPE_GENERIC, 0, &mut cred) != 0 {
                CredFree(cred as *mut c_void);
                true
            } else {
                false
            }
        }
    }

    fn credential_write(target: &str, user: &str, password: &str) -> Result<(), String> {
        let target_w = wide(target);
        let user_w = wide(user);
        let mut pass_w: Vec<u16> = password.encode_utf16().collect();
        let cred = CREDENTIALW {
            Flags: 0,
            Type: CRED_TYPE_GENERIC,
            TargetName: target_w.as_ptr() as *mut u16,
            Comment: ptr::null_mut(),
            LastWritten: FileTime { low: 0, high: 0 },
            CredentialBlobSize: (pass_w.len() * 2) as u32,
            CredentialBlob: pass_w.as_mut_ptr() as *mut u8,
            Persist: CRED_PERSIST_SESSION,
            AttributeCount: 0,
            Attributes: ptr::null_mut(),
            TargetAlias: ptr::null_mut(),
            UserName: user_w.as_ptr() as *mut u16,
        };
        let ok = unsafe { CredWriteW(&cred, 0) } != 0;
        let err = unsafe { GetLastError() };
        // Не оставляем пароль в памяти дольше необходимого.
        for c in pass_w.iter_mut() {
            *c = 0;
        }
        if ok {
            Ok(())
        } else {
            Err(format!("CredWriteW: код {}", err))
        }
    }

    fn credential_delete(target: &str) {
        let target = wide(target);
        unsafe {
            CredDeleteW(target.as_ptr(), CRED_TYPE_GENERIC, 0);
        }
    }

    pub fn protect(plain: &[u8]) -> Result<Vec<u8>, String> {
        unsafe {
            let input = DataBlob {
                cb_data: plain.len() as u32,
                pb_data: plain.as_ptr() as *mut u8,
            };
            let entropy = DataBlob {
                cb_data: ENTROPY.len() as u32,
                pb_data: ENTROPY.as_ptr() as *mut u8,
            };
            let mut out = DataBlob {
                cb_data: 0,
                pb_data: ptr::null_mut(),
            };
            if CryptProtectData(
                &input,
                ptr::null(),
                &entropy,
                ptr::null_mut(),
                ptr::null_mut(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            ) == 0
            {
                return Err(format!("CryptProtectData: код {}", GetLastError()));
            }
            let bytes = std::slice::from_raw_parts(out.pb_data, out.cb_data as usize).to_vec();
            LocalFree(out.pb_data as *mut c_void);
            Ok(bytes)
        }
    }

    pub fn unprotect(blob: &[u8]) -> Result<Vec<u8>, String> {
        unsafe {
            let input = DataBlob {
                cb_data: blob.len() as u32,
                pb_data: blob.as_ptr() as *mut u8,
            };
            let entropy = DataBlob {
                cb_data: ENTROPY.len() as u32,
                pb_data: ENTROPY.as_ptr() as *mut u8,
            };
            let mut out = DataBlob {
                cb_data: 0,
                pb_data: ptr::null_mut(),
            };
            if CryptUnprotectData(
                &input,
                ptr::null_mut(),
                &entropy,
                ptr::null_mut(),
                ptr::null_mut(),
                CRYPTPROTECT_UI_FORBIDDEN,
                &mut out,
            ) == 0
            {
                return Err(format!("CryptUnprotectData: код {}", GetLastError()));
            }
            let bytes = std::slice::from_raw_parts(out.pb_data, out.cb_data as usize).to_vec();
            LocalFree(out.pb_data as *mut c_void);
            Ok(bytes)
        }
    }

    fn wait_for_process(pid: u32) {
        unsafe {
            let handle = OpenProcess(SYNCHRONIZE, 0, pid);
            if handle.is_null() {
                return;
            }
            WaitForSingleObject(handle, INFINITE);
            CloseHandle(handle);
        }
    }

    /// Removes temporary 127.0.0.x:port addresses from the mstsc history. Other entries stay.
    const CLEAN_HISTORY: &str = r"
$root = 'HKCU:\Software\Microsoft\Terminal Server Client'
$own = '^127\.0\.0\.\d+:\d+$'
$def = Join-Path $root 'Default'
if (Test-Path $def) {
    $key = Get-Item $def
    $names = @($key.GetValueNames() | Where-Object { $_ -match '^MRU\d+$' } | Sort-Object { [int]$_.Substring(3) })
    $keep = @($names | ForEach-Object { $key.GetValue($_) } | Where-Object { $_ -notmatch $own })
    if ($keep.Count -lt $names.Count) {
        $names | ForEach-Object { Remove-ItemProperty -Path $def -Name $_ }
        for ($i = 0; $i -lt $keep.Count; $i++) {
            New-ItemProperty -Path $def -Name ('MRU' + $i) -Value $keep[$i] -PropertyType String | Out-Null
        }
    }
}
Get-ChildItem (Join-Path $root 'Servers') -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -match '^127\.0\.0\.\d+(:\d+)?$' } |
    Remove-Item -Recurse -Force
";

    fn clean_history() {
        let res = Command::new("powershell")
            .args(["-NoProfile", "-NonInteractive", "-Command", CLEAN_HISTORY])
            .creation_flags(CREATE_NO_WINDOW)
            .status();
        if let Err(err) = res {
            hbb_common::log::warn!("failed to clean the RDP history: {}", err);
        }
    }

    pub fn launch(
        ip: Ipv4Addr,
        port: u16,
        user: &str,
        password: &str,
        title: &str,
        clients: Arc<AtomicUsize>,
        on_idle: Box<dyn FnOnce() + Send + 'static>,
    ) -> Result<(), String> {
        let target = format!("TERMSRV/{}", ip);
        if !user.is_empty() || !password.is_empty() {
            credential_write(&target, user, password)?;
        }
        // Как и раньше, /v вместо сгенерированного .rdp: mstsc сохраняет настройки пользователя
        // из Default.rdp и не показывает предупреждений о неподписанном файле.
        let child = match Command::new("mstsc")
            .arg(format!("/v:{}:{}", ip, port))
            .spawn()
        {
            Ok(child) => child,
            Err(err) => {
                if clients.load(Ordering::SeqCst) == 0 {
                    credential_delete(&target);
                }
                return Err(format!("не удалось запустить mstsc: {}", err));
            }
        };
        clients.fetch_add(1, Ordering::SeqCst);
        let pid = child.id();
        crate::platform::set_rdp_window_title(child, title.to_owned());
        std::thread::spawn(move || {
            wait_for_process(pid);
            if clients.fetch_sub(1, Ordering::SeqCst) == 1 {
                credential_delete(&target);
                clean_history();
                // Короткая пауза, чтобы последние данные ушли по туннелю.
                std::thread::sleep(Duration::from_secs(3));
                on_idle();
            }
        });
        Ok(())
    }

    fn read_dword(sub_key: &str, value: &str) -> Option<u32> {
        let sub_key = wide(sub_key);
        let value = wide(value);
        let mut data: u32 = 0;
        let mut size: u32 = 4;
        let mut typ: u32 = 0;
        // HKEY_LOCAL_MACHINE с расширением знака, как в winapi.
        let hklm = 0x8000_0002u32 as i32 as isize;
        let rc = unsafe {
            RegGetValueW(
                hklm,
                sub_key.as_ptr(),
                value.as_ptr(),
                RRF_RT_REG_DWORD,
                &mut typ,
                &mut data as *mut u32 as *mut c_void,
                &mut size,
            )
        };
        if rc == 0 {
            Some(data)
        } else {
            None
        }
    }

    pub fn local_rdp_status() -> Option<(bool, u16)> {
        let deny = read_dword(
            r"System\CurrentControlSet\Control\Terminal Server",
            "fDenyTSConnections",
        )?;
        let port = read_dword(
            r"System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp",
            "PortNumber",
        )
        .filter(|p| *p > 0 && *p <= 65535)
        .unwrap_or(3389) as u16;
        Some((deny == 0, port))
    }

    fn base64(bytes: &[u8]) -> String {
        const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        let mut out = String::with_capacity((bytes.len() + 2) / 3 * 4);
        for chunk in bytes.chunks(3) {
            let b = [
                chunk[0],
                *chunk.get(1).unwrap_or(&0),
                *chunk.get(2).unwrap_or(&0),
            ];
            let n = ((b[0] as u32) << 16) | ((b[1] as u32) << 8) | b[2] as u32;
            out.push(T[(n >> 18) as usize & 63] as char);
            out.push(T[(n >> 12) as usize & 63] as char);
            out.push(if chunk.len() > 1 {
                T[(n >> 6) as usize & 63] as char
            } else {
                '='
            });
            out.push(if chunk.len() > 2 {
                T[n as usize & 63] as char
            } else {
                '='
            });
        }
        out
    }

    fn sanitize_file_name(name: &str) -> String {
        let cleaned: String = name
            .chars()
            .map(|c| {
                if "\\/:*?\"<>|".contains(c) || c.is_control() {
                    '_'
                } else {
                    c
                }
            })
            .collect();
        let cleaned = cleaned.trim().trim_end_matches('.').trim().to_owned();
        if cleaned.is_empty() {
            "NSKPC RDP".to_owned()
        } else {
            cleaned
        }
    }

    fn ensure_icon() -> Result<String, String> {
        let path = hbb_common::config::Config::path("rdp_nskpc.ico");
        let up_to_date = std::fs::metadata(&path)
            .map(|m| m.len() == ICON.len() as u64)
            .unwrap_or(false);
        if !up_to_date {
            std::fs::write(&path, ICON).map_err(|e| format!("значок: {}", e))?;
        }
        Ok(path.to_string_lossy().to_string())
    }

    pub fn create_shortcut(display_name: &str, peer_id: &str, port: u16) -> Result<(), String> {
        if peer_id.is_empty()
            || !peer_id
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || "@._-".contains(c))
        {
            return Err("недопустимый ID устройства".to_owned());
        }
        let exe = std::env::current_exe().map_err(|e| e.to_string())?;
        let dir = exe
            .parent()
            .map(|p| p.to_string_lossy().to_string())
            .unwrap_or_default();
        let icon = ensure_icon()?;
        let args = if port > 0 {
            format!("--rdp {} --rdp-port {}", peer_id, port)
        } else {
            format!("--rdp {}", peer_id)
        };
        // Одинарные кавычки внутри строк PowerShell удваиваются.
        let q = |s: &str| s.replace('\'', "''");
        let script = format!(
            "$ErrorActionPreference='Stop'; \
             $desk=[Environment]::GetFolderPath('Desktop'); \
             $lnk=Join-Path $desk ('{name}' + '.lnk'); \
             $s=(New-Object -ComObject WScript.Shell).CreateShortcut($lnk); \
             $s.TargetPath='{exe}'; \
             $s.Arguments='{args}'; \
             $s.WorkingDirectory='{dir}'; \
             $s.IconLocation='{icon},0'; \
             $s.Description='NSKPC Доступ: удалённый рабочий стол (RDP)'; \
             $s.Save()",
            name = q(&sanitize_file_name(display_name)),
            exe = q(&exe.to_string_lossy()),
            args = q(&args),
            dir = q(&dir),
            icon = q(&icon),
        );
        let mut utf16 = Vec::with_capacity(script.len() * 2);
        for unit in script.encode_utf16() {
            utf16.extend_from_slice(&unit.to_le_bytes());
        }
        let out = Command::new("powershell")
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-WindowStyle",
                "Hidden",
                "-ExecutionPolicy",
                "Bypass",
                "-EncodedCommand",
                &base64(&utf16),
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .map_err(|e| format!("powershell: {}", e))?;
        if out.status.success() {
            Ok(())
        } else {
            Err(String::from_utf8_lossy(&out.stderr).trim().to_owned())
        }
    }
}

// ---------------------------------------------------------------------------
// Остальные ОС: заглушки
// ---------------------------------------------------------------------------

#[cfg(not(windows))]
mod imp {
    use std::{
        net::Ipv4Addr,
        sync::{atomic::AtomicUsize, Arc},
    };

    const NOT_IMPLEMENTED: &str = "not implemented yet";

    pub fn credential_exists(_target: &str) -> bool {
        false
    }

    pub fn protect(_plain: &[u8]) -> Result<Vec<u8>, String> {
        // TODO(Linux): libsecret / хранилище ключей; TODO(macOS): Keychain.
        Err(NOT_IMPLEMENTED.to_owned())
    }

    pub fn unprotect(_blob: &[u8]) -> Result<Vec<u8>, String> {
        Err(NOT_IMPLEMENTED.to_owned())
    }

    pub fn launch(
        _ip: Ipv4Addr,
        _port: u16,
        _user: &str,
        _password: &str,
        _title: &str,
        _clients: Arc<AtomicUsize>,
        _on_idle: Box<dyn FnOnce() + Send + 'static>,
    ) -> Result<(), String> {
        // TODO(Linux): запуск `xfreerdp /v:127.0.0.x:порт /u:логин /from-stdin` (пароль через stdin,
        //   не в командной строке) или `remmina`; по закрытию процесса закрыть туннель.
        // TODO(macOS): открыть схему `rdp://` через `open` (Windows App / Microsoft Remote Desktop),
        //   закрыть туннель по таймауту отсутствия TCP-соединений.
        // TODO(Android): Foreground Service с уведомлением, Intent `rdp://full%20address=s:127.0.0.1:<порт>
        //   &username=s:<логин>`, пароль в буфер обмена с флагом EXTRA_IS_SENSITIVE.
        Err(NOT_IMPLEMENTED.to_owned())
    }

    pub fn create_shortcut(_display_name: &str, _peer_id: &str, _port: u16) -> Result<(), String> {
        // TODO(Linux): `.desktop`-ярлык с Exec=<exe> --rdp <id> --rdp-port <порт>.
        // TODO(macOS): `.webloc` со схемой nskpc-rdp://<peer_id>.
        // TODO(Android): Pinned Shortcut.
        Err(NOT_IMPLEMENTED.to_owned())
    }

    pub fn local_rdp_status() -> Option<(bool, u16)> {
        None
    }
}
