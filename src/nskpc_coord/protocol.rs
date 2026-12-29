//! JSON-сообщения nskpc-coord, 1 в 1 с messages.go.
use serde::Serialize;
use serde_derive::Deserialize;
use serde_json::Value;

pub const TYPE_HELLO: &str = "hello";
pub const TYPE_HELLO_ACK: &str = "hello_ack";
pub const TYPE_PROBE_READY: &str = "probe_ready";
pub const TYPE_PROBE_RESULT: &str = "probe_result";
pub const TYPE_SESSION_REQ: &str = "session_req";
pub const TYPE_PREPARE_LISTEN: &str = "prepare_listen";
pub const TYPE_LISTEN_READY: &str = "listen_ready";
pub const TYPE_CONNECT_DIRECT: &str = "connect_direct";
pub const TYPE_FALLBACK_ONLY: &str = "fallback_only";
pub const ROLE_CALLER: &str = "caller";
pub const ROLE_CALLEE: &str = "callee";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Envelope {
    #[serde(rename = "type")]
    pub typ: String,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub req_id: String,
    #[serde(default, skip_serializing_if = "Value::is_null")]
    pub data: Value,
}

impl Envelope {
    pub fn new<T: Serialize>(typ: &str, req_id: &str, data: &T) -> Self {
        Self {
            typ: typ.to_owned(),
            req_id: req_id.to_owned(),
            data: serde_json::to_value(data).unwrap_or(Value::Null),
        }
    }
}

#[derive(Debug, Serialize)]
pub struct Hello {
    pub client_id: String,
    pub uuid: String,
    pub version: String,
    pub upnp_available: bool,
    pub manual_port: u16,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub pub_key: String,
}

#[derive(Debug, Deserialize)]
pub struct HelloAck {
    pub external_ip: String,
    pub probe_token: String,
    #[serde(default)]
    pub heartbeat_sec: u64,
}

#[derive(Debug, Serialize)]
pub struct ProbeReady {
    pub port: u16,
    pub is_upnp: bool,
}

#[derive(Debug, Deserialize)]
pub struct ProbeResult {
    pub direct_reachable: bool,
    pub keep_tcp_on_unmap: bool,
}

#[derive(Debug, Serialize)]
pub struct SessionReq {
    pub target_id: String,
}

#[derive(Debug, Deserialize)]
pub struct PrepareListen {
    pub role: String,
    pub session_token: String,
    #[serde(default)]
    pub timeout_ms: u64,
    #[serde(default)]
    pub peer_pub_key: String,
    /// Стороны за одним внешним IP: прислать свои LAN-адреса.
    #[serde(default)]
    pub lan: bool,
}

/// В Go поле `error` без omitempty, поэтому отправляется всегда.
#[derive(Debug, Serialize)]
pub struct ListenReady {
    pub port: u16,
    pub ok: bool,
    pub error: String,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub lan_addrs: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct ConnectDirect {
    pub role: String,
    pub ip: String,
    pub port: u16,
    pub session_token: String,
    #[serde(default)]
    pub timeout_ms: u64,
    #[serde(default)]
    pub peer_pub_key: String,
    #[serde(default)]
    pub lan_addrs: Vec<String>,
}

#[derive(Debug, Deserialize)]
pub struct FallbackOnly {
    #[serde(default)]
    pub reason: String,
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn wire<T: Serialize>(typ: &str, req_id: &str, data: &T) -> Value {
        serde_json::to_value(Envelope::new(typ, req_id, data)).unwrap()
    }

    #[test]
    fn outgoing_matches_go() {
        let hello = Hello {
            client_id: "123".into(),
            uuid: "u".into(),
            version: "1.5.5".into(),
            upnp_available: true,
            manual_port: 0,
            pub_key: String::new(),
        };
        assert_eq!(
            wire(TYPE_HELLO, "", &hello),
            json!({"type":"hello","data":{"client_id":"123","uuid":"u","version":"1.5.5",
                   "upnp_available":true,"manual_port":0}})
        );
        let ready = ListenReady {
            port: 5,
            ok: true,
            error: String::new(),
            lan_addrs: Vec::new(),
        };
        assert_eq!(
            wire(TYPE_LISTEN_READY, "ab", &ready),
            json!({"type":"listen_ready","req_id":"ab","data":{"port":5,"ok":true,"error":""}})
        );
        assert_eq!(
            wire(
                TYPE_SESSION_REQ,
                "r",
                &SessionReq {
                    target_id: "9".into()
                }
            ),
            json!({"type":"session_req","req_id":"r","data":{"target_id":"9"}})
        );
    }

    #[test]
    fn incoming_optional_fields() {
        let e: Envelope = serde_json::from_str(
            r#"{"type":"connect_direct","data":{"role":"caller","ip":"1.2.3.4","port":7,
                "session_token":"aa","timeout_ms":3000}}"#,
        )
        .unwrap();
        let c: ConnectDirect = serde_json::from_value(e.data).unwrap();
        assert!(e.req_id.is_empty() && c.peer_pub_key.is_empty());
        assert_eq!(
            (c.role.as_str(), c.port, c.timeout_ms),
            (ROLE_CALLER, 7, 3000)
        );
    }
}
