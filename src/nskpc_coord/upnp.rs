//! Минимальный UPnP IGD: SSDP + SOAP, без сторонних крейтов.
use hbb_common::{
    anyhow::anyhow,
    bail, log,
    tokio::{
        self,
        net::UdpSocket,
        time::{interval, timeout, Duration, Instant},
    },
    ResultType,
};
use std::{
    future::Future,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::Mutex,
};
use url::Url;

pub const LEASE_SEC: u32 = 300;
const RENEW_EVERY: Duration = Duration::from_secs(180);
const CACHE_TTL: Duration = Duration::from_secs(600);
const SSDP_WAIT: Duration = Duration::from_millis(1500);
const HTTP_TIMEOUT: Duration = Duration::from_secs(3);

#[derive(Clone, Debug)]
pub struct Gateway {
    control_url: Url,
    service_type: String,
    lan_ip: Ipv4Addr,
}

static CACHE: Mutex<Option<(Instant, Gateway)>> = Mutex::new(None);

fn invalidate() {
    *CACHE.lock().unwrap() = None;
}

fn http() -> ResultType<reqwest::Client> {
    Ok(reqwest::Client::builder()
        .no_proxy()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(HTTP_TIMEOUT)
        .build()?)
}

fn tag<'a>(xml: &'a str, name: &str) -> Option<&'a str> {
    let start = xml.find(&format!("<{name}>"))? + name.len() + 2;
    let end = start + xml[start..].find(&format!("</{name}>"))?;
    Some(xml[start..end].trim())
}

/// Возвращает (controlURL, serviceType) первого сервиса WAN*Connection.
pub fn parse_description(xml: &str, location: &Url) -> Option<(Url, String)> {
    let base = tag(xml, "URLBase")
        .and_then(|b| Url::parse(b).ok())
        .unwrap_or_else(|| location.clone());
    for block in xml.split("<service>").skip(1) {
        let block = block.split("</service>").next()?;
        let Some(kind) = tag(block, "serviceType") else {
            continue;
        };
        if kind.contains(":WANIPConnection:") || kind.contains(":WANPPPConnection:") {
            let url = base.join(tag(block, "controlURL")?).ok()?;
            // Управляющий адрес не должен уводить на другой хост.
            if url.scheme() == "http" && url.host_str() == location.host_str() {
                return Some((url, kind.to_owned()));
            }
        }
    }
    None
}

/// LOCATION принимается, только если это http на самом ответившем узле локальной сети.
fn parse_location(reply: &str, from: IpAddr) -> Option<Url> {
    let IpAddr::V4(ip) = from else {
        return None;
    };
    if !(ip.is_private() || ip.is_link_local()) {
        return None;
    }
    let value = reply.lines().find_map(|line| {
        let (name, value) = line.split_once(':')?;
        name.trim()
            .eq_ignore_ascii_case("location")
            .then(|| value.trim())
    })?;
    let url = Url::parse(value).ok()?;
    (url.scheme() == "http" && url.host_str() == Some(ip.to_string().as_str())).then_some(url)
}

/// UDP connect не отправляет пакетов, а только выбирает исходящий интерфейс.
fn lan_ip_towards(gateway: Ipv4Addr) -> ResultType<Ipv4Addr> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0")?;
    socket.connect((gateway, 1900))?;
    match socket.local_addr()?.ip() {
        IpAddr::V4(ip) => Ok(ip),
        _ => bail!("no IPv4 LAN address"),
    }
}

pub(super) fn default_lan_ip() -> Option<Ipv4Addr> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect("1.1.1.1:53").ok()?;
    match socket.local_addr().ok()?.ip() {
        IpAddr::V4(ip) if ip.is_private() || ip.is_link_local() => Some(ip),
        _ => None,
    }
}

#[cfg(windows)]
fn set_multicast_if_v4(sock: &std::net::UdpSocket, ip: Ipv4Addr) {
    use std::os::windows::io::AsRawSocket;
    #[link(name = "ws2_32")]
    extern "system" {
        fn setsockopt(s: usize, level: i32, optname: i32, optval: *const u8, optlen: i32) -> i32;
    }
    const IPPROTO_IP: i32 = 0;
    const IP_MULTICAST_IF: i32 = 9;
    let octets = ip.octets();
    unsafe {
        setsockopt(
            sock.as_raw_socket() as usize,
            IPPROTO_IP,
            IP_MULTICAST_IF,
            octets.as_ptr(),
            octets.len() as i32,
        );
    }
}

#[cfg(not(windows))]
fn set_multicast_if_v4(_sock: &std::net::UdpSocket, _ip: Ipv4Addr) {}

fn ssdp_socket() -> ResultType<UdpSocket> {
    let std_sock = if let Some(ip) = default_lan_ip() {
        match std::net::UdpSocket::bind((ip, 0)) {
            Ok(sock) => {
                set_multicast_if_v4(&sock, ip);
                sock
            }
            Err(_) => std::net::UdpSocket::bind("0.0.0.0:0")?,
        }
    } else {
        std::net::UdpSocket::bind("0.0.0.0:0")?
    };
    std_sock.set_nonblocking(true)?;
    Ok(UdpSocket::from_std(std_sock)?)
}

async fn search() -> ResultType<Gateway> {
    let socket = ssdp_socket()?;
    let group = SocketAddr::from(([239, 255, 255, 250], 1900));
    for version in [1, 2] {
        let request = format!(
            "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\n\
             ST: urn:schemas-upnp-org:device:InternetGatewayDevice:{version}\r\n\r\n"
        );
        socket.send_to(request.as_bytes(), group).await?;
    }
    let client = http()?;
    let deadline = Instant::now() + SSDP_WAIT;
    let mut buf = [0u8; 2048];
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        let Ok(Ok((len, from))) = timeout(left, socket.recv_from(&mut buf)).await else {
            bail!("no UPnP gateway found");
        };
        let reply = String::from_utf8_lossy(&buf[..len]);
        let Some(location) = parse_location(&reply, from.ip()) else {
            continue;
        };
        let Ok(response) = client.get(location.clone()).send().await else {
            continue;
        };
        let Ok(xml) = response.text().await else {
            continue;
        };
        if let (Some((control_url, service_type)), IpAddr::V4(ip)) =
            (parse_description(&xml, &location), from.ip())
        {
            let lan_ip = lan_ip_towards(ip)?;
            log::info!(
                "nskpc-coord: UPnP gateway found: {control_url} ({service_type}, lan={lan_ip})"
            );
            return Ok(Gateway {
                control_url,
                service_type,
                lan_ip,
            });
        }
    }
}

pub async fn discover() -> ResultType<Gateway> {
    if let Some((at, gateway)) = CACHE.lock().unwrap().as_ref() {
        if at.elapsed() < CACHE_TTL {
            return Ok(gateway.clone());
        }
    }
    let gateway = search().await?;
    *CACHE.lock().unwrap() = Some((Instant::now(), gateway.clone()));
    Ok(gateway)
}

async fn soap(gateway: &Gateway, action: &str, args: &str) -> ResultType<()> {
    let st = &gateway.service_type;
    let body = format!(
        "<?xml version=\"1.0\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
         s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>\
         <u:{action} xmlns:u=\"{st}\">{args}</u:{action}></s:Body></s:Envelope>"
    );
    let result = async {
        let response = http()?
            .post(gateway.control_url.clone())
            .header("Content-Type", "text/xml; charset=\"utf-8\"")
            .header("SOAPAction", format!("\"{st}#{action}\""))
            .body(body)
            .send()
            .await?;
        let status = response.status();
        if !status.is_success() {
            let text = response.text().await.unwrap_or_default();
            let code = tag(&text, "errorCode").unwrap_or("?");
            return Err(anyhow!("{action}: HTTP {status}, UPnP error {code}"));
        }
        Ok(())
    }
    .await;
    if let Err(ref e) = result {
        if !e.to_string().contains("UPnP error 725") {
            invalidate();
        }
    }
    result
}

fn port_args(port: u16) -> String {
    format!(
        "<NewRemoteHost></NewRemoteHost><NewExternalPort>{port}</NewExternalPort>\
         <NewProtocol>TCP</NewProtocol>"
    )
}

pub async fn add_port_mapping(gateway: &Gateway, port: u16, lease_sec: u32) -> ResultType<()> {
    let args = format!(
        "{}<NewInternalPort>{port}</NewInternalPort><NewInternalClient>{}</NewInternalClient>\
         <NewEnabled>1</NewEnabled><NewPortMappingDescription>NSKPC-Remote</NewPortMappingDescription>\
         <NewLeaseDuration>{lease_sec}</NewLeaseDuration>",
        port_args(port),
        gateway.lan_ip
    );
    soap(gateway, "AddPortMapping", &args).await
}

pub async fn delete_port_mapping(gateway: &Gateway, port: u16) -> ResultType<()> {
    soap(gateway, "DeletePortMapping", &port_args(port)).await
}

/// RAII-проброс. Бессрочных правил не создаём: при падении процесса роутер снимет его сам.
pub struct Mapping {
    gateway: Gateway,
    port: u16,
    permanent: bool,
    live: bool,
}

impl Mapping {
    pub async fn add(gateway: Gateway, port: u16) -> ResultType<Self> {
        let permanent = match add_port_mapping(&gateway, port, LEASE_SEC).await {
            Ok(()) => false,
            Err(e) if e.to_string().contains("UPnP error 725") => {
                log::info!(
                    "nskpc-coord: UPnP router requires permanent lease (725), retrying with lease=0"
                );
                add_port_mapping(&gateway, port, 0).await?;
                true
            }
            Err(e) => return Err(e),
        };
        Ok(Self {
            gateway,
            port,
            permanent,
            live: true,
        })
    }

    pub async fn remove(mut self) {
        self.live = false;
        if let Err(e) = delete_port_mapping(&self.gateway, self.port).await {
            log::warn!("nskpc-coord: {e}");
        }
    }

    /// Продлевает проброс, пока выполняется `work`, затем удаляет.
    pub async fn hold<F: Future>(self, work: F) -> F::Output {
        let output = if self.permanent {
            work.await
        } else {
            tokio::pin!(work);
            let mut tick = interval(RENEW_EVERY);
            tick.tick().await;
            loop {
                tokio::select! {
                    output = &mut work => break output,
                    _ = tick.tick() => {
                        if let Err(e) = add_port_mapping(&self.gateway, self.port, LEASE_SEC).await {
                            log::warn!("nskpc-coord: lease renewal failed: {e}");
                        }
                    }
                }
            }
        };
        self.remove().await;
        output
    }
}

impl Drop for Mapping {
    // Путь отмены (проиграли гонку, ошибка): runtime может уже завершаться, поэтому свой поток.
    fn drop(&mut self) {
        if !self.live {
            return;
        }
        let (gateway, port) = (self.gateway.clone(), self.port);
        std::thread::spawn(move || {
            if let Ok(rt) = tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
            {
                if let Err(e) = rt.block_on(delete_port_mapping(&gateway, port)) {
                    log::warn!("nskpc-coord: {e}");
                }
            }
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const XML: &str = "<?xml version=\"1.0\"?><root><device><serviceList><service>\
        <serviceType>urn:schemas-upnp-org:service:Layer3Forwarding:1</serviceType>\
        <controlURL>/l3f</controlURL></service></serviceList><deviceList><device><serviceList>\
        <service><serviceType>urn:schemas-upnp-org:service:WANIPConnection:1</serviceType>\
        <controlURL>/upnp/control/WANIPConn1</controlURL></service>\
        </serviceList></device></deviceList></device></root>";

    #[test]
    fn parses_control_url() {
        let location = Url::parse("http://192.168.88.1:2828/desc/root.xml").unwrap();
        let (url, kind) = parse_description(XML, &location).unwrap();
        assert_eq!(
            url.as_str(),
            "http://192.168.88.1:2828/upnp/control/WANIPConn1"
        );
        assert_eq!(kind, "urn:schemas-upnp-org:service:WANIPConnection:1");

        let relative = XML.replace("/upnp/control/WANIPConn1", "ctl");
        let (url, _) = parse_description(&relative, &location).unwrap();
        assert_eq!(url.as_str(), "http://192.168.88.1:2828/desc/ctl");

        let foreign = XML.replace("/upnp/control/WANIPConn1", "http://10.0.0.9/x");
        assert!(parse_description(&foreign, &location).is_none());
        assert!(parse_description("<root/>", &location).is_none());
    }

    #[test]
    fn location_must_be_the_responder() {
        let reply = "HTTP/1.1 200 OK\r\nLocation: http://192.168.1.1:80/d.xml\r\n\r\n";
        assert!(parse_location(reply, "192.168.1.1".parse().unwrap()).is_some());
        assert!(parse_location(reply, "192.168.1.2".parse().unwrap()).is_none());
        assert!(parse_location(reply, "8.8.8.8".parse().unwrap()).is_none());
    }
}
