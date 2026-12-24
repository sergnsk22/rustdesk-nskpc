//! Прямые подключения через nskpc-coord с фоллбэком на hbbs.
mod agent;
mod handshake;
mod protocol;
mod upnp;

pub use agent::start_callee_agent;

use hbb_common::{
    log,
    tokio::{
        self,
        time::{sleep, Duration},
    },
    ResultType, Stream,
};
use std::future::Future;

const HEAD_START: Duration = Duration::from_millis(700);

/// Прямое соединение с уже проверенным и включённым шифрованием RustDesk.
/// Любая ошибка означает "идём через hbbs": открытого текста здесь нет.
pub async fn try_connect_hybrid(peer: &str) -> ResultType<(Stream, Vec<u8>)> {
    let (tcp, peer_pk, mapping) = agent::request_session(peer).await?.into_parts();
    tcp.set_nodelay(true).ok();
    let local = tcp.local_addr()?;
    let mut conn = Stream::from(tcp, local);
    crate::client::Client::secure_connection_with_pk(peer, &peer_pk, &mut conn).await?;
    agent::pin_mapping(mapping);
    log::info!("nskpc-coord: direct connection to {peer} established");
    Ok((conn, peer_pk.to_vec()))
}

/// Happy Eyeballs: hbbs стартует через 700 мс или сразу после отказа координатора.
/// Побеждает первый успех; если не вышло у обоих, возвращается ошибка hbbs.
pub async fn race<T>(
    hybrid: impl Future<Output = ResultType<T>> + Unpin,
    hbbs: impl Future<Output = ResultType<T>> + Unpin,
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

    async fn run(h: (u64, bool), s: (u64, bool)) -> (Result<&'static str, String>, u64) {
        let start = Instant::now();
        let result = race(
            Box::pin(after(h.0, h.1, "coord")),
            Box::pin(after(s.0, s.1, "hbbs")),
        )
        .await
        .map_err(|e| e.to_string());
        (result, start.elapsed().as_millis() as u64)
    }

    #[tokio::test(start_paused = true)]
    async fn happy_eyeballs_timing() {
        let near = |got: u64, want: u64| assert!(got.abs_diff(want) <= 5, "{got} != {want}");
        let (r, t) = run((0, false), (100, true)).await;
        assert_eq!(r, Ok("hbbs"));
        near(t, 100);
        let (r, t) = run((300, true), (10, true)).await;
        assert_eq!(r, Ok("coord"));
        near(t, 300);
        let (r, t) = run((5000, true), (100, true)).await;
        assert_eq!(r, Ok("hbbs"));
        near(t, 800);
        let (r, t) = run((2000, true), (100, false)).await;
        assert_eq!(r, Ok("coord"));
        near(t, 2000);
        let (r, _) = run((900, false), (900, false)).await;
        assert_eq!(r, Err("hbbs".to_owned()));
    }
}
