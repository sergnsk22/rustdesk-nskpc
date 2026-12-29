//! Бинарный pre-handshake: "NSKP" + op + 32 байта токена, ответ "NKOK".
use hbb_common::{
    anyhow::anyhow,
    bail,
    futures::stream::{FuturesUnordered, StreamExt},
    log,
    sodiumoxide::{crypto::auth, randombytes::randombytes},
    tokio::{
        self,
        io::{AsyncReadExt, AsyncWriteExt},
        net::{TcpListener, TcpStream},
        time::{sleep, timeout, Duration},
    },
    ResultType,
};
use std::net::SocketAddr;

pub const OP_PROBE: u8 = 0x01;
pub const OP_SESSION: u8 = 0x02;
/// Сессия по LAN: вместо токена идут nonce и HMAC, токен в сеть не попадает.
const OP_LAN: u8 = 0x03;
const LAN_TIMEOUT: Duration = Duration::from_millis(1000);
const ACK: [u8; 4] = *b"NKOK";
const HEADER_LEN: usize = 37;
const HEADER_TIMEOUT: Duration = Duration::from_millis(1500);
const PROBE_TIMEOUT: Duration = Duration::from_millis(3000);
const MAX_PENDING: usize = 16;

pub type Token = [u8; 32];

pub fn parse_token(text: &str) -> ResultType<Token> {
    let mut token = [0u8; 32];
    hex::decode_to_slice(text, &mut token).map_err(|e| anyhow!("bad session token: {e}"))?;
    Ok(token)
}

pub fn header(op: u8, token: &Token) -> [u8; HEADER_LEN] {
    let mut h = [0u8; HEADER_LEN];
    h[..4].copy_from_slice(b"NSKP");
    h[4] = op;
    h[5..].copy_from_slice(token);
    h
}

/// `side` различает запрос и ответ, чтобы тег нельзя было просто отразить.
fn lan_data(nonce: &[u8], side: u8) -> Vec<u8> {
    let mut data = nonce.to_vec();
    data.push(side);
    data
}

async fn check(
    mut stream: TcpStream,
    addr: SocketAddr,
    expected: [u8; HEADER_LEN],
) -> Option<(TcpStream, SocketAddr, Vec<u8>)> {
    let mut got = [0u8; HEADER_LEN];
    timeout(HEADER_TIMEOUT, stream.read_exact(&mut got))
        .await
        .ok()?
        .ok()?;
    if expected[4] == OP_SESSION && got[..4] == expected[..4] && got[4] == OP_LAN {
        let mut tag = [0u8; 32];
        timeout(HEADER_TIMEOUT, stream.read_exact(&mut tag))
            .await
            .ok()?
            .ok()?;
        let key = auth::Key::from_slice(&expected[5..])?;
        let tag = auth::Tag::from_slice(&tag)?;
        if !auth::verify(&tag, &lan_data(&got[5..], b'c'), &key) {
            return None;
        }
        let mut reply = ACK.to_vec();
        reply.extend_from_slice(auth::authenticate(&lan_data(&got[5..], b's'), &key).as_ref());
        return Some((stream, addr, reply));
    }
    // Сравнение без раннего выхода, чтобы не подсказывать токен по времени.
    let diff = got.iter().zip(&expected).fold(0, |d, (a, b)| d | (a ^ b));
    (diff == 0).then_some((stream, addr, ACK.to_vec()))
}

/// Ждёт первое соединение с верным заголовком и отвечает NKOK. Остальные молча закрываются,
/// причём проверяются параллельно, чтобы "молчащий" клиент не блокировал настоящего.
pub async fn accept(
    listener: &TcpListener,
    op: u8,
    token: &Token,
    limit: Duration,
) -> ResultType<(TcpStream, SocketAddr)> {
    let expected = header(op, token);
    let found = timeout(limit, async {
        let mut pending = FuturesUnordered::new();
        loop {
            tokio::select! {
                conn = listener.accept(), if pending.len() < MAX_PENDING => match conn {
                    Ok((stream, addr)) => pending.push(check(stream, addr, expected)),
                    Err(_) => sleep(Duration::from_millis(50)).await,
                },
                Some(result) = pending.next(), if !pending.is_empty() => {
                    if let Some(found) = result {
                        return found;
                    }
                }
            }
        }
    })
    .await;
    let Ok((mut stream, addr, reply)) = found else {
        bail!("no valid incoming connection in {limit:?}");
    };
    timeout(HEADER_TIMEOUT, stream.write_all(&reply)).await??;
    Ok((stream, addr))
}

pub async fn dial(
    addr: SocketAddr,
    op: u8,
    token: &Token,
    limit: Duration,
) -> ResultType<TcpStream> {
    timeout(limit, async {
        let mut stream = TcpStream::connect(addr).await?;
        stream.write_all(&header(op, token)).await?;
        let mut ack = [0u8; 4];
        stream.read_exact(&mut ack).await?;
        if ack != ACK {
            bail!("bad pre-handshake reply from {addr}");
        }
        Ok(stream)
    })
    .await?
}

async fn dial_lan(addr: SocketAddr, token: &Token) -> ResultType<TcpStream> {
    timeout(LAN_TIMEOUT, async {
        let key = auth::Key::from_slice(token).ok_or_else(|| anyhow!("bad key"))?;
        let nonce = randombytes(32);
        let mut hello = b"NSKP".to_vec();
        hello.push(OP_LAN);
        hello.extend_from_slice(&nonce);
        hello.extend_from_slice(auth::authenticate(&lan_data(&nonce, b'c'), &key).as_ref());
        let mut stream = TcpStream::connect(addr).await?;
        stream.write_all(&hello).await?;
        let mut reply = [0u8; 36];
        stream.read_exact(&mut reply).await?;
        let tag = auth::Tag::from_slice(&reply[4..]).ok_or_else(|| anyhow!("bad tag"))?;
        if reply[..4] != ACK || !auth::verify(&tag, &lan_data(&nonce, b's'), &key) {
            bail!("bad LAN reply from {addr}");
        }
        Ok(stream)
    })
    .await?
}

/// Звонит на все LAN-адреса и на внешний одновременно: побеждает первый ответивший.
pub async fn dial_any(
    wan: SocketAddr,
    lan: &[SocketAddr],
    token: &Token,
    limit: Duration,
) -> ResultType<TcpStream> {
    let mut attempts = FuturesUnordered::new();
    for addr in std::iter::once(wan).chain(lan.iter().copied()) {
        let is_lan = addr != wan;
        attempts.push(async move {
            let result = if is_lan {
                dial_lan(addr, token).await
            } else {
                dial(addr, OP_SESSION, token, limit).await
            };
            (addr, result)
        });
    }
    let mut last = anyhow!("no addresses to dial");
    while let Some((addr, result)) = attempts.next().await {
        match result {
            Ok(stream) => {
                log::info!("nskpc-coord: connected via {addr}");
                return Ok(stream);
            }
            Err(e) => last = anyhow!("{addr}: {e}"),
        }
    }
    Err(last)
}

/// Вторая фаза пробы: после снятия проброса ждём 0x50 и отвечаем 0x51.
pub async fn probe_reply(stream: &mut TcpStream) -> ResultType<()> {
    timeout(PROBE_TIMEOUT, async {
        if stream.read_u8().await? != 0x50 {
            bail!("unexpected probe byte");
        }
        stream.write_u8(0x51).await?;
        stream.flush().await?;
        Ok(())
    })
    .await?
}

#[cfg(test)]
mod tests {
    use super::*;

    const SEC: Duration = Duration::from_secs(5);

    async fn listener() -> (TcpListener, SocketAddr) {
        let l = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let a = l.local_addr().unwrap();
        (l, a)
    }

    #[test]
    fn header_and_token_layout() {
        let token = parse_token(&"ab".repeat(32)).unwrap();
        let h = header(OP_SESSION, &token);
        assert_eq!((h.len(), &h[..5]), (37, &b"NSKP\x02"[..]));
        assert_eq!(&h[5..], &[0xab; 32]);
        assert!(parse_token("abcd").is_err());
    }

    #[tokio::test]
    async fn rejects_bad_magic_token_and_silent_client() {
        let (l, addr) = listener().await;
        let token = [7u8; 32];
        let server = tokio::spawn(async move { accept(&l, OP_SESSION, &token, SEC).await });

        let _silent = TcpStream::connect(addr).await.unwrap();
        let mut bad_magic = header(OP_SESSION, &token);
        bad_magic[0] = b'X';
        for bad in [
            bad_magic,
            header(OP_SESSION, &[8u8; 32]),
            header(OP_PROBE, &token),
        ] {
            let mut s = TcpStream::connect(addr).await.unwrap();
            s.write_all(&bad).await.unwrap();
            let mut reply = Vec::new();
            // Закрытие без ответа: EOF или reset, но ни одного байта.
            let _ = timeout(SEC, s.read_to_end(&mut reply)).await.unwrap();
            assert!(reply.is_empty());
        }
        dial(addr, OP_SESSION, &token, SEC).await.unwrap();
        server.await.unwrap().unwrap();
    }

    #[tokio::test]
    async fn probe_exchange() {
        let (l, addr) = listener().await;
        let token = [1u8; 32];
        let server = tokio::spawn(async move {
            let (mut s, _) = accept(&l, OP_PROBE, &token, SEC).await.unwrap();
            drop(l);
            probe_reply(&mut s).await
        });
        let mut s = dial(addr, OP_PROBE, &token, SEC).await.unwrap();
        s.write_u8(0x50).await.unwrap();
        assert_eq!(s.read_u8().await.unwrap(), 0x51);
        server.await.unwrap().unwrap();
    }
}
