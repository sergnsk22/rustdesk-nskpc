//! NSKPC: скорость сети по адаптерам для графика в окне монитора.
//!
//! Запрос `nskpc:net_req` от клиента, ответ `nskpc:net`: JSON-массив
//! `[[имя адаптера, принято байт/с, отправлено байт/с], ...]`.
//! Старые версии хоста этот запрос не знают и молча игнорируют.

use hbb_common::sysinfo::Networks;
use std::{
    sync::Mutex,
    time::{Duration, Instant},
};

pub const KEY_NET_REQ: &str = "nskpc:net_req";
pub const KEY_NET_RESP: &str = "nskpc:net";

struct State {
    nets: Networks,
    last: Instant,
    cache: Vec<(String, u64, u64)>,
}

static STATE: Mutex<Option<State>> = Mutex::new(None);

fn skip(name: &str) -> bool {
    let n = name.to_lowercase();
    n.contains("loopback") || n.contains("isatap") || n.contains("teredo") || n.contains("pseudo")
}

/// Скорость считается между последовательными вызовами. Несколько
/// одновременных клиентов делят одно состояние: если с прошлого вызова прошло
/// меньше 0.8 с, отдаётся предыдущий результат.
pub fn collect_net_json() -> String {
    let mut lock = STATE.lock().unwrap_or_else(|e| e.into_inner());
    if lock.is_none() {
        let nets = Networks::new_with_refreshed_list();
        std::thread::sleep(Duration::from_millis(300));
        *lock = Some(State {
            nets,
            last: Instant::now() - Duration::from_millis(300),
            cache: Vec::new(),
        });
    }
    let state = match lock.as_mut() {
        Some(s) => s,
        None => return "[]".to_owned(),
    };
    let elapsed = state.last.elapsed().as_secs_f64();
    if elapsed >= 0.8 || state.cache.is_empty() {
        state.nets.refresh();
        let secs = elapsed.max(0.3);
        state.last = Instant::now();
        let mut list: Vec<(String, u64, u64)> = state
            .nets
            .iter()
            .filter(|(name, _)| !skip(name))
            .map(|(name, d)| {
                (
                    name.clone(),
                    (d.received() as f64 / secs) as u64,
                    (d.transmitted() as f64 / secs) as u64,
                )
            })
            .collect();
        list.sort_by(|a, b| a.0.cmp(&b.0));
        state.cache = list;
    }
    serde_json::json!(state.cache).to_string()
}
