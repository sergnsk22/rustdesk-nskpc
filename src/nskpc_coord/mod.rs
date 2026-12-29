//! Прямые подключения через nskpc-coord с фоллбэком на hbbs.
mod agent;
mod handshake;
mod protocol;
mod upnp;

pub use agent::{start_callee_agent, warm_up};

use hbb_common::{
    bail,
    config::LocalConfig,
    log,
    tokio::{
        self,
        time::{sleep, Duration},
    },
    ResultType, Stream,
};
use std::future::Future;

const HEAD_START: Duration = Duration::from_millis(700);
/// Сколько готовое relay-соединение ждёт прямой канал при приоритете прямых.
const RELAY_HOLD: Duration = Duration::from_secs(6);

/// Прямое соединение с уже проверенным и включённым шифрованием RustDesk.
/// Любая ошибка означает "идём через hbbs": открытого текста здесь нет.
pub async fn try_connect_hybrid(peer: &str) -> ResultType<(Stream, Vec<u8>)> {
    let session = match agent::request_session(peer).await {
        // Первая попытка Reverse Direct иногда не доходит: один повтор с новым портом.
        Err(e) if e.to_string().starts_with("no valid incoming connection") => {
            log::info!("nskpc-coord: {e}, retrying once");
            agent::request_session(peer).await?
        }
        other => other?,
    };
    let (tcp, peer_pk, mapping) = session.into_parts();
    tcp.set_nodelay(true).ok();
    let local = tcp.local_addr()?;
    let mut conn = Stream::from(tcp, local);
    // Ключ запоминается при первом подключении: подменённый координатором не пройдёт.
    let option = format!("nskpc-pk-{peer}");
    let pinned = LocalConfig::get_option(&option);
    let offered = crate::encode64(peer_pk);
    if !pinned.is_empty() && pinned != offered {
        bail!("peer key changed, direct path refused");
    }
    crate::client::Client::secure_connection_with_pk(peer, &peer_pk, &mut conn).await?;
    if pinned.is_empty() {
        LocalConfig::set_option(option, offered);
    }
    agent::pin_mapping(mapping);
    log::info!("nskpc-coord: direct connection to {peer} established");
    Ok((conn, peer_pk.to_vec()))
}

/// Happy Eyeballs: hbbs стартует через 700 мс или сразу после отказа координатора.
/// Побеждает первый успех; если не вышло у обоих, возвращается ошибка hbbs.
/// Исключение: при `prefer_direct` relay от hbbs придерживается до RELAY_HOLD.
pub async fn race<T>(
    hybrid: impl Future<Output = ResultType<T>> + Unpin,
    hbbs: impl Future<Output = ResultType<T>> + Unpin,
    prefer_direct: bool,
    is_relay: impl Fn(&T) -> bool,
) -> ResultType<T> {
    let (mut hybrid, mut hbbs) = (hybrid, hbbs);
    tokio::select! {
        result = &mut hybrid => return match result {
            Ok(value) => Ok(value),
            Err(e) => {
                log::info!("nskpc-coord: {e}");
                hbbs.await
            }
        },
        _ = sleep(HEAD_START) => {}
    }
    tokio::select! {
        result = &mut hybrid => match result {
            Ok(value) => Ok(value),
            Err(e) => {
                log::info!("nskpc-coord: {e}");
                hbbs.await
            }
        },
        result = &mut hbbs => match result {
            Ok(relay) if prefer_direct && is_relay(&relay) => {
                log::info!("nskpc-coord: relay ready, waiting for direct channel");
                tokio::select! {
                    direct = &mut hybrid => match direct {
                        Ok(value) => Ok(value),
                        Err(e) => {
                            log::info!("nskpc-coord: {e}");
                            Ok(relay)
                        }
                    },
                    _ = sleep(RELAY_HOLD) => {
                        log::info!("nskpc-coord: direct channel timed out, using relay");
                        Ok(relay)
                    }
                }
            }
            Ok(value) => Ok(value),
            Err(e) => hybrid.await.map_err(|_| e),
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use hbb_common::{bail, tokio::time::Instant};

    async fn after(ms: u64, ok: bool, name: &'static str) -> ResultType<&'static str> {
        sleep(Duration::from_millis(ms)).await;
        if !ok {
            bail!(name);
        }
        Ok(name)
    }

    async fn run(h: (u64, bool), s: (u64, bool), prefer: bool) -> (Result<&'static str, String>, u64) {
        let start = Instant::now();
        let result = race(
            Box::pin(after(h.0, h.1, "coord")),
            Box::pin(after(s.0, s.1, "hbbs")),
            prefer,
            |v| *v == "hbbs",
        )
        .await
        .map_err(|e| e.to_string());
        (result, start.elapsed().as_millis() as u64)
    }

    #[tokio::test(start_paused = true)]
    async fn happy_eyeballs_timing() {
        let near = |got: u64, want: u64| assert!(got.abs_diff(want) <= 5, "{got} != {want}");
        let (r, t) = run((0, false), (100, true), false).await;
        assert_eq!(r, Ok("hbbs"));
        near(t, 100);
        let (r, t) = run((300, true), (10, true), false).await;
        assert_eq!(r, Ok("coord"));
        near(t, 300);
        let (r, t) = run((5000, true), (100, true), false).await;
        assert_eq!(r, Ok("hbbs"));
        near(t, 800);
        let (r, t) = run((2000, true), (100, false), false).await;
        assert_eq!(r, Ok("coord"));
        near(t, 2000);
        let (r, _) = run((900, false), (900, false), false).await;
        assert_eq!(r, Err("hbbs".to_owned()));
        // Приоритет прямых: relay ждёт прямой канал, но не дольше RELAY_HOLD.
        let (r, t) = run((3000, true), (100, true), true).await;
        assert_eq!(r, Ok("coord"));
        near(t, 3000);
        let (r, t) = run((2000, false), (100, true), true).await;
        assert_eq!(r, Ok("hbbs"));
        near(t, 2000);
        let (r, t) = run((60000, true), (100, true), true).await;
        assert_eq!(r, Ok("hbbs"));
        near(t, 6800);
    }
}
