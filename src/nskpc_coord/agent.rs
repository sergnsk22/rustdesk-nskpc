//! WSS-агенты: callee (процесс службы) и caller (процесс GUI).
use super::{
    handshake::{self, Token, OP_PROBE, OP_SESSION},
    protocol::*,
    upnp::{self, Mapping},
};
use crate::server::{ConnectionMeta, ServerPtr};
use hbb_common::{
    anyhow::anyhow,
    bail,
    config::{self, Config, LocalConfig},
    futures::{SinkExt, StreamExt},
    log,
    rand::Rng,
    tokio::{
        self,
        net::{TcpListener, TcpStream},
        runtime::Handle,
        sync::{mpsc, watch},
        time::{interval, sleep, timeout, Duration, Instant},
    },
    ResultType, Stream,
};
use std::{
    collections::HashMap,
    net::{IpAddr, SocketAddr},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex, OnceLock,
    },
};
use tokio_tungstenite::{connect_async, tungstenite::Message};

static CALLEE_AGENT_RUNNING: AtomicBool = AtomicBool::new(false);
/// false по умолчанию: пока проба не доказала обратное, проброс держим до конца сессии.
static KEEP_TCP_ON_UNMAP: AtomicBool = AtomicBool::new(false);
const IO_TIMEOUT: Duration = Duration::from_secs(10);
const PROBE_WAIT: Duration = Duration::from_secs(15);

type Outbound = mpsc::UnboundedSender<Envelope>;
type Pending = Arc<Mutex<HashMap<String, Outbound>>>;

#[derive(Clone)]
struct Link {
    out: Outbound,
    probed: watch::Receiver<bool>,
}

#[derive(Clone)]
enum State {
    Connecting,
    Up(Link),
    Down,
}

enum Role {
    Callee(ServerPtr),
    Caller(Pending),
}

struct Caller {
    state: watch::Receiver<State>,
    pending: Pending,
    runtime: Handle,
}

/// `bytes` случайных байт (до 16) в hex.
fn random_hex(bytes: usize) -> String {
    let random = hbb_common::rand::thread_rng().gen::<u128>().to_be_bytes();
    hex::encode(&random[..bytes])
}

fn manual_port() -> Option<u16> {
    LocalConfig::get_option("nskpc-manual-port")
        .trim()
        .parse()
        .ok()
        .filter(|p| *p != 0)
}

fn service_stopped() -> bool {
    config::option2bool("stop-service", &Config::get_option("stop-service"))
}

fn session_limit(timeout_ms: u64) -> Duration {
    match timeout_ms {
        0 => IO_TIMEOUT,
        ms => Duration::from_millis(ms.min(30_000)),
    }
}

struct Opened {
    listener: TcpListener,
    port: u16,
    mapping: Option<Mapping>,
    map_error: Option<String>,
}

/// Слушатель и, если есть IGD и не задан ручной порт, временный проброс.
async fn open_listener() -> ResultType<Opened> {
    let manual = manual_port();
    let listener = TcpListener::bind(("0.0.0.0", manual.unwrap_or(0))).await?;
    let port = listener.local_addr()?.port();
    let (mut mapping, mut map_error) = (None, None);
    if manual.is_none() {
        // Без IGD остаётся голый слушатель: сработает на машине с белым IP.
        // Ждать шлюз дольше нельзя: сервер ждёт listen_ready всего 1,5 с.
        let found = timeout(Duration::from_millis(1200), upnp::discover())
            .await
            .unwrap_or_else(|_| Err(anyhow!("no answer in time")));
        match found {
            Ok(gateway) => match Mapping::add(gateway, port).await {
                Ok(m) => mapping = Some(m),
                Err(e) => map_error = Some(e.to_string()),
            },
            Err(e) => log::info!("nskpc-coord: UPnP discover: {e}"),
        }
    }
    Ok(Opened {
        listener,
        port,
        mapping,
        map_error,
    })
}

/// Свой адрес на интерфейсе маршрута по умолчанию.
fn lan_addrs(wanted: bool) -> Vec<String> {
    wanted
        .then(upnp::default_lan_ip)
        .flatten()
        .map(|ip| ip.to_string())
        .into_iter()
        .collect()
}

/// Не больше четырёх частных IPv4 другой стороны.
fn lan_targets(addrs: &[String], port: u16) -> Vec<SocketAddr> {
    addrs
        .iter()
        .filter_map(|a| a.parse::<std::net::Ipv4Addr>().ok())
        .filter(|ip| ip.is_private())
        .take(4)
        .map(|ip| SocketAddr::from((ip, port)))
        .collect()
}

fn send_ready(out: &Outbound, req_id: &str, port: u16, error: Option<String>, lan: Vec<String>) {
    let ready = ListenReady {
        port,
        ok: error.is_none(),
        error: error.unwrap_or_default(),
        lan_addrs: lan,
    };
    out.send(Envelope::new(TYPE_LISTEN_READY, req_id, &ready))
        .ok();
}

async fn probe(out: Outbound, token: Token) -> ResultType<()> {
    let opened = open_listener().await?;
    if let Some(e) = &opened.map_error {
        log::warn!("nskpc-coord: UPnP: {e}");
    }
    let ready = ProbeReady {
        port: opened.port,
        is_upnp: opened.mapping.is_some(),
    };
    log::info!(
        "nskpc-coord: probe listening on port {} (upnp={})",
        opened.port,
        opened.mapping.is_some()
    );
    out.send(Envelope::new(TYPE_PROBE_READY, "", &ready))?;
    let accepted = handshake::accept(&opened.listener, OP_PROBE, &token, PROBE_WAIT).await;
    drop(opened.listener);
    // Проброс снимается до второй фазы: так сервер проверяет, переживёт ли это TCP.
    if let Some(mapping) = opened.mapping {
        mapping.remove().await;
    }
    let (mut stream, _) = accepted?;
    handshake::probe_reply(&mut stream).await
}

async fn serve(server: ServerPtr, stream: TcpStream, peer: SocketAddr) -> ResultType<()> {
    stream.set_nodelay(true).ok();
    let local = stream.local_addr()?;
    crate::server::create_tcp_connection(
        server,
        Stream::from(stream, local),
        peer,
        true,
        ConnectionMeta::default(),
    )
    .await
}

async fn callee_listen(
    server: ServerPtr,
    out: Outbound,
    req_id: String,
    request: PrepareListen,
) -> ResultType<()> {
    let token = handshake::parse_token(&request.session_token)?;
    let opened = match open_listener().await {
        Ok(opened) => opened,
        Err(e) => {
            send_ready(&out, &req_id, 0, Some(e.to_string()), Vec::new());
            return Err(e);
        }
    };
    let lan = lan_addrs(request.lan);
    match &opened.map_error {
        // Проброс не удался, но по LAN слушатель всё равно доступен.
        Some(e) if lan.is_empty() => {
            send_ready(&out, &req_id, 0, Some(e.clone()), lan);
            bail!(e.clone());
        }
        error => send_ready(&out, &req_id, opened.port, error.clone(), lan),
    }
    let limit = session_limit(request.timeout_ms);
    let accepted = handshake::accept(&opened.listener, OP_SESSION, &token, limit).await;
    drop(opened.listener);
    let (stream, peer) = accepted?;
    match opened.mapping {
        Some(mapping) if !KEEP_TCP_ON_UNMAP.load(Ordering::SeqCst) => {
            mapping.hold(serve(server, stream, peer)).await
        }
        mapping => {
            if let Some(mapping) = mapping {
                mapping.remove().await;
            }
            serve(server, stream, peer).await
        }
    }
}

/// Reverse Direct: служба сама звонит управляющей стороне.
async fn callee_dial(server: ServerPtr, request: ConnectDirect) -> ResultType<()> {
    let token = handshake::parse_token(&request.session_token)?;
    let peer = SocketAddr::new(request.ip.parse::<IpAddr>()?, request.port);
    let limit = session_limit(request.timeout_ms);
    let lan = lan_targets(&request.lan_addrs, request.port);
    let stream = handshake::dial_any(peer, &lan, &token, limit).await?;
    let peer = stream.peer_addr()?;
    serve(server, stream, peer).await
}

fn log_failure(what: &'static str, result: ResultType<()>) {
    if let Err(e) = result {
        log::info!("nskpc-coord: {what}: {e}");
    }
}

fn dispatch(role: &Role, out: &Outbound, envelope: Envelope) -> ResultType<()> {
    if envelope.typ == TYPE_PROBE_RESULT {
        let result: ProbeResult = serde_json::from_value(envelope.data)?;
        KEEP_TCP_ON_UNMAP.store(result.keep_tcp_on_unmap, Ordering::SeqCst);
        log::info!(
            "nskpc-coord: probe direct_reachable={} keep_tcp_on_unmap={}",
            result.direct_reachable,
            result.keep_tcp_on_unmap
        );
        return Ok(());
    }
    match role {
        Role::Caller(pending) => {
            if let Some(waiter) = pending.lock().unwrap().get(&envelope.req_id) {
                waiter.send(envelope).ok();
            }
        }
        Role::Callee(server) => {
            if service_stopped() {
                return Ok(());
            }
            let server = server.clone();
            if envelope.typ == TYPE_PREPARE_LISTEN {
                let request: PrepareListen = serde_json::from_value(envelope.data)?;
                if request.role == ROLE_CALLEE {
                    let (out, req_id) = (out.clone(), envelope.req_id);
                    tokio::spawn(async move {
                        log_failure("listen", callee_listen(server, out, req_id, request).await);
                    });
                }
            } else if envelope.typ == TYPE_CONNECT_DIRECT {
                let request: ConnectDirect = serde_json::from_value(envelope.data)?;
                if request.role == ROLE_CALLEE {
                    tokio::spawn(async move {
                        log_failure("reverse connect", callee_dial(server, request).await);
                    });
                }
            }
        }
    }
    Ok(())
}

/// Одно подключение к координатору от hello до разрыва.
async fn connection(
    url: &str,
    client_id: &str,
    role: &Role,
    state: &watch::Sender<State>,
) -> ResultType<()> {
    let manual = manual_port();
    let upnp_available = manual.is_none() && upnp::discover().await.is_ok();
    let (socket, _) = timeout(IO_TIMEOUT, connect_async(url)).await??;
    let (mut sink, mut source) = socket.split();

    let hello = Hello {
        client_id: client_id.to_owned(),
        uuid: crate::encode64(hbb_common::get_uuid()),
        version: crate::VERSION.to_owned(),
        upnp_available,
        manual_port: manual.unwrap_or(0),
        pub_key: crate::encode64(Config::get_key_pair().1),
    };
    let text = serde_json::to_string(&Envelope::new(TYPE_HELLO, "", &hello))?;
    timeout(IO_TIMEOUT, sink.send(Message::text(text))).await??;

    let ack: HelloAck = timeout(IO_TIMEOUT, async {
        while let Some(message) = source.next().await {
            if let Message::Text(text) = message? {
                let envelope: Envelope = serde_json::from_str(text.as_str())?;
                if envelope.typ == TYPE_HELLO_ACK {
                    return Ok(serde_json::from_value(envelope.data)?);
                }
            }
        }
        Err(anyhow!("closed before hello_ack"))
    })
    .await??;
    log::info!("nskpc-coord: registered, external ip {}", ack.external_ip);

    let (out, mut outgoing) = mpsc::unbounded_channel();
    let (probed_tx, probed) = watch::channel(false);
    let token = handshake::parse_token(&ack.probe_token)?;
    let probe_out = out.clone();
    // "Проба готова" = сервер прислал probe_result, а не просто закончился наш probe():
    // иначе session_req обгоняет результат и первое подключение получает both_nat.
    let probed_tx = Arc::new(probed_tx);
    let probe_failed = probed_tx.clone();
    tokio::spawn(async move {
        let result = probe(probe_out, token).await;
        if result.is_err() {
            probe_failed.send(true).ok();
        }
        log_failure("probe", result);
    });
    state
        .send(State::Up(Link {
            out: out.clone(),
            probed,
        }))
        .ok();

    let heartbeat = Duration::from_secs(match ack.heartbeat_sec {
        0 => 30,
        s => s,
    });
    let mut tick = interval(heartbeat);
    let mut heard = Instant::now();
    loop {
        tokio::select! {
            message = source.next() => {
                let Some(message) = message else { bail!("connection closed") };
                heard = Instant::now();
                // Pong на серверный ping tungstenite отправляет сам.
                if let Message::Text(text) = message? {
                    let handled = serde_json::from_str(text.as_str())
                        .map_err(Into::into)
                        .and_then(|envelope: Envelope| {
                            let is_probe_result = envelope.typ == TYPE_PROBE_RESULT;
                            let handled = dispatch(role, &out, envelope);
                            if is_probe_result {
                                probed_tx.send(true).ok();
                            }
                            handled
                        });
                    log_failure("message", handled);
                }
            }
            Some(envelope) = outgoing.recv() => {
                let text = serde_json::to_string(&envelope)?;
                timeout(IO_TIMEOUT, sink.send(Message::text(text))).await??;
            }
            _ = tick.tick() => {
                if heard.elapsed() > heartbeat * 3 {
                    bail!("heartbeat lost");
                }
                if let Role::Callee(_) = role {
                    if service_stopped() || !client_id.eq(&Config::get_id()) {
                        bail!("service stopped or id changed");
                    }
                }
                timeout(IO_TIMEOUT, sink.send(Message::Ping(Default::default()))).await??;
            }
        }
    }
}

/// Бесконечный реконнект с backoff 1..30 с.
async fn run(role: Role, state: watch::Sender<State>) {
    let suffix = random_hex(4);
    let mut backoff = 1;
    loop {
        let url = crate::nskpc::coord_server().unwrap_or_default();
        let is_callee = matches!(role, Role::Callee(_));
        let enabled = (url.starts_with("wss://") || url.starts_with("ws://"))
            && !(is_callee && service_stopped());
        if enabled {
            let client_id = if is_callee {
                Config::get_id()
            } else {
                format!("caller:{}:{}", Config::get_id(), suffix)
            };
            let started = Instant::now();
            let result = connection(&url, &client_id, &role, &state).await;
            state.send(State::Down).ok();
            if let Role::Caller(pending) = &role {
                pending.lock().unwrap().clear();
            }
            log_failure("disconnected", result);
            if started.elapsed() > Duration::from_secs(60) {
                backoff = 1;
            }
        } else {
            state.send(State::Down).ok();
        }
        sleep(Duration::from_secs(backoff)).await;
        backoff = (backoff * 2).min(30);
    }
}

pub async fn start_callee_agent(server: ServerPtr) {
    if crate::nskpc::coord_server().is_none() || CALLEE_AGENT_RUNNING.swap(true, Ordering::SeqCst) {
        return;
    }
    let (state, _keep) = watch::channel(State::Connecting);
    run(Role::Callee(server), state).await;
}

/// Caller-агент живёт в своём потоке: runtime клиентской сессии умирает вместе с ней.
/// Отдельный client_id даже в одном процессе с callee: target_id никогда не совпадёт с ним.
fn caller() -> Option<&'static Caller> {
    static CALLER: OnceLock<Option<Caller>> = OnceLock::new();
    CALLER
        .get_or_init(|| {
            let runtime = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
                .ok()?;
            let (state_tx, state) = watch::channel(State::Connecting);
            let pending = Pending::default();
            let handle = runtime.handle().clone();
            let role = Role::Caller(pending.clone());
            std::thread::Builder::new()
                .name("nskpc-coord".into())
                .spawn(move || runtime.block_on(run(role, state_tx)))
                .ok()?;
            Some(Caller {
                state,
                pending,
                runtime: handle,
            })
        })
        .as_ref()
}

/// Запускает caller-агент заранее: подключение к координатору, поиск UPnP и проба проходят
/// до первого подключения, и у сервера уже есть результат нашей стороны.
pub fn warm_up() {
    if caller().is_some() {
        log::info!("nskpc-coord: caller agent warmed up");
    }
}

struct PendingGuard(&'static Caller, String);

impl Drop for PendingGuard {
    fn drop(&mut self) {
        self.0.pending.lock().unwrap().remove(&self.1);
    }
}

/// Готовое (ещё не зашифрованное) соединение с управляемой стороной.
pub struct Direct {
    pub stream: TcpStream,
    pub peer_pk: [u8; 32],
    mapping: Option<Mapping>,
}

/// Вызывать после успешного крипто-рукопожатия. Session не даёт Drop-хука, поэтому проброс
/// продлевается до выхода процесса, после чего роутер снимает его по lease.
pub fn pin_mapping(mapping: Option<Mapping>) {
    if let (Some(mapping), Some(caller)) = (mapping, caller()) {
        caller
            .runtime
            .spawn(mapping.hold(std::future::pending::<()>()));
    }
}

impl Direct {
    pub fn into_parts(self) -> (TcpStream, [u8; 32], Option<Mapping>) {
        (self.stream, self.peer_pk, self.mapping)
    }
}

fn peer_key(encoded: &str) -> ResultType<[u8; 32]> {
    crate::decode64(encoded)?
        .try_into()
        .map_err(|_| anyhow!("coordinator sent no valid peer_pub_key"))
}

fn fallback(envelope: Envelope) -> ResultType<()> {
    let reason = serde_json::from_value::<FallbackOnly>(envelope.data)
        .map(|f| f.reason)
        .unwrap_or_default();
    bail!("fallback_only: {reason}")
}

async fn caller_listen(
    out: &Outbound,
    req_id: &str,
    request: PrepareListen,
    replies: &mut mpsc::UnboundedReceiver<Envelope>,
) -> ResultType<Direct> {
    let token = handshake::parse_token(&request.session_token)?;
    let peer_pk = peer_key(&request.peer_pub_key)?;
    let opened = match open_listener().await {
        Ok(opened) => opened,
        Err(e) => {
            send_ready(out, req_id, 0, Some(e.to_string()), Vec::new());
            return Err(e);
        }
    };
    let lan = lan_addrs(request.lan);
    match &opened.map_error {
        Some(e) if lan.is_empty() => {
            send_ready(out, req_id, 0, Some(e.clone()), lan);
            bail!(e.clone());
        }
        error => send_ready(out, req_id, opened.port, error.clone(), lan),
    }
    let limit = session_limit(request.timeout_ms);
    let accept = handshake::accept(&opened.listener, OP_SESSION, &token, limit);
    tokio::pin!(accept);
    let stream = loop {
        tokio::select! {
            accepted = &mut accept => break accepted?.0,
            reply = replies.recv() => match reply {
                Some(e) if e.typ == TYPE_FALLBACK_ONLY => return Err(fallback(e).unwrap_err()),
                Some(_) => {}
                None => bail!("coordinator connection lost"),
            },
        }
    };
    let mut mapping = opened.mapping;
    if KEEP_TCP_ON_UNMAP.load(Ordering::SeqCst) {
        if let Some(m) = mapping.take() {
            m.remove().await;
        }
    }
    Ok(Direct {
        stream,
        peer_pk,
        mapping,
    })
}

pub async fn request_session(target_id: &str) -> ResultType<Direct> {
    let caller = caller().ok_or_else(|| anyhow!("caller agent unavailable"))?;
    let mut state = caller.state.clone();
    let link = loop {
        let current = state.borrow().clone();
        match current {
            State::Up(link) => break link,
            State::Down => bail!("coordinator unavailable"),
            State::Connecting => timeout(IO_TIMEOUT, state.changed()).await??,
        }
    };
    // Без результата своей пробы сервер не предложит Reverse Direct. Ожидание бесплатно
    // для пользователя: через 700 мс параллельно уже идёт путь hbbs.
    let mut probed = link.probed.clone();
    timeout(Duration::from_secs(3), probed.wait_for(|done| *done))
        .await
        .ok();

    let req_id = random_hex(16);
    let (tx, mut replies) = mpsc::unbounded_channel();
    caller.pending.lock().unwrap().insert(req_id.clone(), tx);
    let _guard = PendingGuard(caller, req_id.clone());
    let request = SessionReq {
        target_id: target_id.to_owned(),
    };
    link.out
        .send(Envelope::new(TYPE_SESSION_REQ, &req_id, &request))?;

    loop {
        let reply = timeout(IO_TIMEOUT, replies.recv())
            .await?
            .ok_or_else(|| anyhow!("coordinator connection lost"))?;
        if reply.typ == TYPE_FALLBACK_ONLY {
            return Err(fallback(reply).unwrap_err());
        }
        if reply.typ == TYPE_CONNECT_DIRECT {
            let c: ConnectDirect = serde_json::from_value(reply.data)?;
            if c.role != ROLE_CALLER {
                continue;
            }
            let token = handshake::parse_token(&c.session_token)?;
            let peer_pk = peer_key(&c.peer_pub_key)?;
            let addr = SocketAddr::new(c.ip.parse::<IpAddr>()?, c.port);
            let limit = session_limit(c.timeout_ms);
            let lan = lan_targets(&c.lan_addrs, c.port);
            let stream = handshake::dial_any(addr, &lan, &token, limit).await?;
            return Ok(Direct {
                stream,
                peer_pk,
                mapping: None,
            });
        }
        if reply.typ == TYPE_PREPARE_LISTEN {
            let p: PrepareListen = serde_json::from_value(reply.data)?;
            if p.role == ROLE_CALLER {
                return caller_listen(&link.out, &req_id, p, &mut replies).await;
            }
        }
    }
}
