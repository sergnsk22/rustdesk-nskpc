//! NSKPC: список процессов и их завершение по запросу мастера.

use hbb_common::sysinfo::{Pid, System};
use std::{sync::Mutex, time::Instant};

pub const KEY_PROCS_REQ: &str = "nskpc:procs_req";
pub const KEY_PROCS_RESP: &str = "nskpc:procs";
pub const KEY_KILL_PREFIX: &str = "nskpc:kill:"; // nskpc:kill:<pid>:<имя>
pub const KEY_KILL_RESP: &str = "nskpc:kill";

static STATE: Mutex<Option<(System, Instant)>> = Mutex::new(None);

/// Завершение этих процессов роняет Windows или сеанс.
const PROTECTED: &[&str] = &[
    "system", "registry", "smss.exe", "csrss.exe", "wininit.exe", "winlogon.exe",
    "services.exe", "lsass.exe", "svchost.exe", "dwm.exe", "fontdrvhost.exe",
];

fn protected(pid: u32, name: &str) -> bool {
    let own = std::env::current_exe()
        .ok()
        .and_then(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase()));
    let name = name.to_lowercase();
    pid <= 4 || PROTECTED.contains(&name.as_str()) || own.as_deref() == Some(name.as_str())
}

pub fn collect_processes_json() -> String {
    let mut lock = STATE.lock().unwrap_or_else(|e| e.into_inner());
    let (sys, last) = lock.get_or_insert_with(|| {
        let mut s = System::new();
        s.refresh_processes();
        std::thread::sleep(std::time::Duration::from_millis(300));
        (s, Instant::now() - std::time::Duration::from_millis(300))
    });
    sys.refresh_processes();
    let secs = last.elapsed().as_secs_f64().max(0.3);
    *last = Instant::now();
    let cores = std::thread::available_parallelism().map_or(1, |n| n.get()) as f32;

    // (pid, имя, ЦП %, память МБ, ввод-вывод КБ/с, защищён)
    let all: Vec<(u32, String, f32, u64, u64, bool)> = sys
        .processes()
        .iter()
        .map(|(pid, p)| {
            let io = p.disk_usage();
            let pid = pid.as_u32();
            (
                pid,
                p.name().to_owned(),
                (p.cpu_usage() / cores * 10.0).round() / 10.0,
                p.memory() / 1024 / 1024,
                ((io.read_bytes + io.written_bytes) as f64 / secs / 1024.0) as u64,
                protected(pid, p.name()),
            )
        })
        .collect();

    // По 15 самых тяжёлых по каждому показателю.
    let mut keep = std::collections::BTreeSet::new();
    let mut idx: Vec<usize> = (0..all.len()).collect();
    idx.sort_by(|&a, &b| all[b].2.total_cmp(&all[a].2));
    keep.extend(idx.iter().take(15).copied());
    idx.sort_by(|&a, &b| all[b].3.cmp(&all[a].3));
    keep.extend(idx.iter().take(15).copied());
    idx.sort_by(|&a, &b| all[b].4.cmp(&all[a].4));
    keep.extend(idx.iter().take(15).copied());

    let list: Vec<_> = keep.iter().map(|&i| &all[i]).collect();
    serde_json::json!(list).to_string()
}

/// Возвращает текст результата для мастера.
pub fn kill(request: &str) -> String {
    let Some((pid, name)) = request
        .strip_prefix(KEY_KILL_PREFIX)
        .and_then(|r| r.split_once(':'))
        .and_then(|(p, n)| Some((p.parse::<u32>().ok()?, n)))
    else {
        return "Неверный запрос".to_owned();
    };
    if protected(pid, name) {
        return format!("{name}: системный процесс, завершать нельзя");
    }
    let mut sys = System::new();
    sys.refresh_processes();
    match sys.process(Pid::from_u32(pid)) {
        // Имя сверяется, потому что PID мог достаться другому процессу.
        Some(p) if p.name() == name => {
            let ok = p.kill();
            hbb_common::log::info!("nskpc: kill {name} ({pid}) by remote operator: {ok}");
            if ok {
                format!("{name} завершён")
            } else {
                format!("{name}: не удалось завершить (нет прав)")
            }
        }
        _ => format!("{name} уже не запущен"),
    }
}
