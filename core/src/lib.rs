//! One local node. Only the opaque wire queue crosses the radio boundary.
use chacha20poly1305::{
    aead::{Aead, KeyInit, Payload},
    XChaCha20Poly1305,
};
use rand::{rngs::OsRng, RngCore};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    ffi::{c_char, CStr, CString},
    sync::Mutex,
    time::{SystemTime, UNIX_EPOCH},
};

type Result<T> = std::result::Result<T, &'static str>;
const WEEK: u64 = 604800;
const DAY: u64 = 86400;
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
fn random<const N: usize>() -> [u8; N] {
    let mut a = [0; N];
    OsRng.fill_bytes(&mut a);
    a
}
fn key(s: &str) -> Result<[u8; 32]> {
    let mut k = [0; 32];
    hex::decode_to_slice(s, &mut k).map_err(|_| "Check the invitation code")?;
    Ok(k)
}
fn fingerprint(data: &[u8]) -> String {
    hex::encode(&Sha256::digest(data)[..16])
}
fn seal(k: &str, data: &[u8], aad: &[u8]) -> Result<String> {
    let n = random::<24>();
    let bytes = XChaCha20Poly1305::new(&key(k)?.into())
        .encrypt(&n.into(), Payload { msg: data, aad })
        .map_err(|_| "Encryption failed")?;
    Ok(hex::encode([n.as_slice(), &bytes].concat()))
}
fn open(k: &str, s: &str, aad: &[u8]) -> Option<Vec<u8>> {
    let b = hex::decode(s).ok()?;
    if b.len() < 40 {
        return None;
    }
    XChaCha20Poly1305::new(&key(k).ok()?.into())
        .decrypt((&b[..24]).into(), Payload { msg: &b[24..], aad })
        .ok()
}
/// A relay event type that other Nostr apps have no use for.
const KIND: u64 = 4275;
/// Names a day's messages in one direction between two friends. Without their
/// shared key it is indistinguishable from random. It changes every day.
fn label(k: &str, day: u64) -> String {
    fingerprint(format!("HopFerry label 1:{k}:{day}").as_bytes())
}
fn lower_hex(s: &str) -> bool {
    s.bytes()
        .all(|c| c.is_ascii_digit() || matches!(c, b'a'..=b'f'))
}
#[derive(Serialize, Deserialize, Clone)]
struct Packet {
    until: u64,
    body: String,
    /// Lets any carrier leave the packet on a relay. Older versions drop it.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    tag: String,
}
impl Packet {
    fn id(&self) -> String {
        fingerprint(format!("{}:{}", self.until, self.body).as_bytes())
    }
    /// Signed with a fresh key every time, so events cannot be linked.
    fn event(&self) -> Result<Value> {
        let signer = k256::schnorr::SigningKey::random(&mut OsRng);
        let author = hex::encode(signer.verifying_key().to_bytes());
        let (at, tags) = (
            now(),
            json!([
                ["t", self.tag],
                ["x", self.id()],
                ["expiration", self.until.to_string()]
            ]),
        );
        let digest = Sha256::digest(
            json!([0, author, at, KIND, tags, self.body])
                .to_string()
                .as_bytes(),
        );
        let sig = signer
            .sign_raw(&digest, &random::<32>())
            .map_err(|_| "Signing failed")?;
        Ok(
            json!({"id":hex::encode(digest),"pubkey":author,"created_at":at,"kind":KIND,"tags":tags,"content":self.body,"sig":hex::encode(sig.to_bytes())}),
        )
    }
    fn from_event(v: &Value) -> Option<Packet> {
        let find = |name: &str| {
            v["tags"]
                .as_array()?
                .iter()
                .find(|t| t[0] == name)
                .and_then(|t| t[1].as_str())
        };
        (v["kind"] == KIND).then_some(())?;
        Some(Packet {
            until: find("expiration")?.parse().ok()?,
            body: v["content"].as_str()?.into(),
            tag: find("t")?.into(),
        })
    }
}
#[derive(Serialize, Deserialize)]
struct Friend {
    id: String,
    name: String,
    tx: String,
    rx: String,
    me: bool,
    them: bool,
}
#[derive(Serialize, Deserialize, Default)]
struct Data {
    name: String,
    secret: String,
    id: String,
    friends: Vec<Friend>,
    messages: Vec<Value>,
    queue: Vec<Packet>,
    seen: std::collections::HashMap<String, u64>,
}
struct Pair {
    state: snow::HandshakeState,
    code: String,
    tx: String,
    step: u8,
    until: u64,
}
#[derive(Default)]
struct Node {
    data: Data,
    pair: Option<Pair>,
    vault: String,
    cursor: usize,
}
fn builder() -> snow::Builder<'static> {
    snow::Builder::new("Noise_XXpsk3_25519_ChaChaPoly_BLAKE2s".parse().unwrap())
}
impl Node {
    fn enqueue(&mut self, k: &str, v: Value, until: u64) -> Result<String> {
        self.enqueue_as(k, v, until, label(k, now() / DAY))
    }
    fn enqueue_as(&mut self, k: &str, v: Value, until: u64, tag: String) -> Result<String> {
        let body = seal(k, v.to_string().as_bytes(), &until.to_be_bytes())?;
        let packet = Packet { until, body, tag };
        let id = packet.id();
        self.data.seen.insert(id.clone(), until);
        self.data.queue.push(packet);
        Ok(id)
    }
    /// Everything that could be waiting for this device on a relay.
    fn labels(&self) -> Vec<String> {
        let today = now() / DAY;
        // One day either side allows for clocks that disagree.
        let mut all: Vec<_> = self
            .data
            .friends
            .iter()
            .flat_map(|f| (today - 8..=today + 1).map(|day| label(&f.rx, day)))
            .collect();
        all.extend(self.pair.as_ref().map(|p| label(&p.code, 0)));
        all
    }
    /// Messages queued by version 0.2.0 have no label yet.
    fn relabel(&mut self) {
        let friends = &self.data.friends;
        for p in self.data.queue.iter_mut().filter(|p| p.tag.is_empty()) {
            if let Some(f) = friends
                .iter()
                .find(|f| open(&f.tx, &p.body, &p.until.to_be_bytes()).is_some())
            {
                p.tag = label(&f.tx, p.until.saturating_sub(WEEK) / DAY);
            }
        }
    }
    fn pair(&mut self, invite: &str) -> Result<()> {
        let create = invite.is_empty();
        let code = if create {
            hex::encode(random::<32>())
        } else {
            invite.to_ascii_lowercase()
        };
        let psk = key(&code)?;
        let sk = key(&self.data.secret)?;
        let b = snow::Builder::new("Noise_XXpsk3_25519_ChaChaPoly_BLAKE2s".parse().unwrap())
            .local_private_key(&sk)
            .psk(3, &psk);
        let mut state = if create {
            b.build_responder()
        } else {
            b.build_initiator()
        }
        .map_err(|_| "Can't start pairing")?;
        let until = now() + 3600;
        if !create {
            let mut buf = [0; 512];
            let n = state
                .write_message(&[], &mut buf)
                .map_err(|_| "Pairing failed")?;
            let v = json!([1, hex::encode(&buf[..n])]);
            self.enqueue_as(&code, v, until, label(&code, 0))?;
        }
        self.pair = Some(Pair {
            state,
            code,
            tx: hex::encode(random::<32>()),
            step: if create { 1 } else { 2 },
            until,
        });
        Ok(())
    }
    fn handshake(&mut self, v: Value) -> Result<()> {
        let p = self.pair.as_mut().ok_or("No invitation")?;
        if v[0] != p.step {
            return Ok(());
        }
        let wire = hex::decode(v[1].as_str().unwrap_or("")).map_err(|_| "Invalid invite")?;
        let mut buf = [0; 1024];
        let n = p
            .state
            .read_message(&wire, &mut buf)
            .map_err(|_| "Can't verify friend")?;
        let info: Value = serde_json::from_slice(&buf[..n]).unwrap_or(Value::Null);
        let mut outgoing = None;
        if p.step < 3 {
            let payload = json!([self.data.name, p.tx]).to_string();
            let n = p
                .state
                .write_message(payload.as_bytes(), &mut buf)
                .map_err(|_| "Pairing failed")?;
            outgoing = Some((
                p.code.clone(),
                json!([p.step + 1, hex::encode(&buf[..n])]),
                p.until,
            ));
        }
        if p.step == 1 {
            p.step = 3;
        } else {
            let id = fingerprint(p.state.get_remote_static().ok_or("Missing identity")?);
            let name = info[0].as_str().ok_or("Missing name")?.to_string();
            let rx = info[1].as_str().ok_or("Missing key")?.to_string();
            key(&rx)?;
            if self.data.id == id || self.data.friends.iter().any(|f| f.id == id) {
                self.pair = None;
                return Err("Already connected or same device");
            }
            // A fast peer's confirmation can arrive via a different helper
            // before the final handshake packet. Revisit those envelopes now.
            let mut confirmed = false;
            self.data.queue.retain(|p| {
                let Some(bytes) = open(&rx, &p.body, &p.until.to_be_bytes()) else {
                    return true;
                };
                if serde_json::from_slice::<Value>(&bytes).ok() == Some(json!(["yes"])) {
                    confirmed = true;
                    return false;
                }
                true
            });
            self.data.friends.push(Friend {
                id,
                name,
                tx: p.tx.clone(),
                rx,
                me: false,
                them: confirmed,
            });
            self.pair = None;
        }
        if let Some((code, msg, until)) = outgoing {
            let tag = label(&code, 0);
            self.enqueue_as(&code, msg, until, tag)?;
        }
        Ok(())
    }
    /// Nearby packets may be carried for others. Relay ones must be personal.
    fn receive(&mut self, p: Packet, nearby: bool) -> Result<bool> {
        let id = p.id();
        if !(p.tag.is_empty() || p.tag.len() == 32 && lower_hex(&p.tag)) {
            return Ok(false);
        }
        // A copy that passed through version 0.2.0 may have arrived first.
        if nearby && !p.tag.is_empty() && self.data.seen.contains_key(&id) {
            let mut bare = self.data.queue.iter_mut().filter(|q| q.tag.is_empty());
            if let Some(q) = bare.find(|q| q.until == p.until && q.body == p.body) {
                q.tag = p.tag;
                return Ok(true);
            }
            return Ok(false);
        }
        if p.until <= now()
            || p.until > now() + WEEK + 300
            || p.body.len() > 1900
            || p.body.len() < 80
            || !lower_hex(&p.body)
            || self.data.seen.contains_key(&id)
            || self.data.seen.len() >= 4096
        {
            return Ok(false);
        }
        let decode = |k: &str| -> Option<Value> {
            serde_json::from_slice(&open(k, &p.body, &p.until.to_be_bytes())?).ok()
        };
        if let Some(v) = self.pair.as_ref().and_then(|pair| decode(&pair.code)) {
            self.handshake(v)?;
        } else if let Some((f, v)) = self
            .data
            .friends
            .iter_mut()
            .find_map(|f| decode(&f.rx).map(|v| (f, v)))
        {
            match v[0].as_str() {
                Some("yes") => f.them = true,
                Some("text") if f.me && f.them => {
                    let tx = f.tx.clone();
                    self.data
                        .messages
                        .push(json!({"friend":f.id,"text":v[1],"mine":false,"time":now()}));
                    self.enqueue(&tx, json!(["ack", id]), now() + WEEK)?;
                }
                Some("ack") => {
                    for m in &mut self.data.messages {
                        if m["friend"] == f.id && m["mine"] == true && m["id"] == v[1] {
                            m["delivered"] = json!(true);
                            self.data.queue.retain(|x| x.id() != m["id"]);
                        }
                    }
                }
                _ => return Ok(false),
            }
        } else {
            if !nearby {
                return Ok(false);
            }
            // Keep room for personal packets. Every active node helps by default.
            if self.data.queue.len() >= 512 {
                return Ok(false);
            }
            self.data.queue.push(p.clone());
        }
        self.data.seen.insert(id, p.until);
        Ok(true)
    }
    fn call(&mut self, v: Value) -> Result<Value> {
        let op = v["op"].as_str().unwrap_or("");
        let arg = v["arg"].as_str().unwrap_or("");
        let t = now();
        self.data.queue.retain(|p| p.until > t);
        self.data.seen.retain(|_, until| *until > t);
        if self.pair.as_ref().is_some_and(|p| p.until <= t) {
            self.pair = None
        }
        match op {
            "init" => {
                key(arg)?;
                self.vault = arg.into();
                if let Some(saved) = v["saved"].as_str() {
                    let bytes = open(arg, saved, b"HF1").ok_or("Could not unlock your chats")?;
                    self.data =
                        serde_json::from_slice(&bytes).map_err(|_| "Could not read chats")?;
                    self.relabel();
                } else {
                    let kp = builder()
                        .generate_keypair()
                        .map_err(|_| "Can't create identity")?;
                    self.data = Data {
                        secret: hex::encode(kp.private),
                        id: fingerprint(&kp.public),
                        ..Default::default()
                    };
                }
            }
            "save" => {
                return Ok(json!(seal(
                    &self.vault,
                    &serde_json::to_vec(&self.data).unwrap(),
                    b"HF1"
                )?))
            }
            "name" => {
                if arg.is_empty() || arg.chars().count() > 32 {
                    return Err("Choose a shorter name");
                }
                self.data.name = arg.into()
            }
            "pair" => self.pair(arg)?,
            "cancel" => self.pair = None,
            "batch" => {
                let q = &self.data.queue;
                let mut burst: Vec<_> = q.iter().rev().take(4).collect();
                for _ in 0..q.len().min(8) {
                    if burst.len() >= 8 {
                        break;
                    }
                    self.cursor = (self.cursor + 1) % q.len();
                    let item = &q[self.cursor];
                    if !burst.iter().any(|p| p.body == item.body) {
                        burst.push(item)
                    }
                }
                return Ok(json!(burst));
            }
            "next" => {
                if self.data.queue.is_empty() {
                    return Ok(Value::Null);
                }
                self.cursor = (self.cursor + 1) % self.data.queue.len();
                return Ok(json!(self.data.queue[self.cursor]));
            }
            "receive" => {
                return Ok(json!(self.receive(
                    serde_json::from_value(v["packet"].clone()).map_err(|_| "Bad packet")?,
                    true
                )?))
            }
            "labels" => return Ok(json!(self.labels())),
            // Newest first, leaving out anything about to expire.
            "outbox" => {
                let ready = self.data.queue.iter().rev();
                let ids: Vec<_> = ready
                    .filter(|p| !p.tag.is_empty() && p.until > t + 60)
                    .map(Packet::id)
                    .collect();
                return Ok(json!(ids));
            }
            "event" => {
                return match self.data.queue.iter().find(|p| p.id() == arg) {
                    Some(p) => p.event(),
                    None => Ok(Value::Null),
                }
            }
            "identify" => {
                return Ok(json!(Packet::from_event(&v["event"]).map(|p| p.id())));
            }
            "arrive" => {
                let p = Packet::from_event(&v["event"]).ok_or("Bad packet")?;
                return Ok(json!(self.receive(p, false)?));
            }
            "confirm" | "send" => {
                let f = self
                    .data
                    .friends
                    .iter_mut()
                    .find(|f| f.id == arg)
                    .ok_or("Unknown friend")?;
                let k = f.tx.clone();
                if op == "confirm" {
                    f.me = true;
                    self.enqueue(&k, json!(["yes"]), t + WEEK)?;
                } else {
                    if !(f.me && f.them) {
                        return Err("Waiting for both of you to confirm");
                    }
                    let text = v["text"].as_str().ok_or("Missing message")?;
                    if text.is_empty() || text.len() > 600 {
                        return Err("Try sending a shorter message");
                    }
                    let id = self.enqueue(&k, json!(["text", text]), t + WEEK)?;
                    self.data
                        .messages
                        .push(json!({"id":id,"friend":arg,"text":text,"mine":true,"time":t}));
                }
            }
            "view" => {}
            _ => return Err("Unknown operation"),
        }
        let friends: Vec<_> = self
            .data
            .friends
            .iter()
            .map(|f| json!({"id":f.id,"name":f.name,"me":f.me,"them":f.them}))
            .collect();
        Ok(
            json!({"name":self.data.name,"id":self.data.id,"friends":friends,"messages":self.data.messages,"pending":self.data.queue.len(),"code":self.pair.as_ref().map(|p|&p.code)}),
        )
    }
}
static NODE: Mutex<Option<Node>> = Mutex::new(None);
/// # Safety
/// Input must be a valid NUL-terminated UTF-8 string for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn hf_call(input: *const c_char) -> *mut c_char {
    let r = std::panic::catch_unwind(|| {
        let v = serde_json::from_slice(CStr::from_ptr(input).to_bytes())
            .map_err(|_| "Invalid request")?;
        NODE.lock()
            .map_err(|_| "Restart HopFerry")?
            .get_or_insert_with(Node::default)
            .call(v)
    })
    .unwrap_or(Err("Restart HopFerry"))
    .unwrap_or_else(|e| json!({"error":e}));
    CString::new(r.to_string()).unwrap().into_raw()
}
/// # Safety
/// Pointer must be the unfreed result of hf_call.
#[no_mangle]
pub unsafe extern "C" fn hf_free(p: *mut c_char) {
    drop(CString::from_raw(p))
}
#[cfg(test)]
mod tests {
    use super::*;
    fn node(name: &str) -> Node {
        let mut n = Node::default();
        n.call(json!({"op":"init","arg":hex::encode(random::<32>())}))
            .unwrap();
        n.call(json!({"op":"name","arg":name})).unwrap();
        n
    }
    fn ferry(from: &Node, to: &mut Node) {
        for packet in &from.data.queue {
            let wire = serde_json::to_string(packet).unwrap();
            assert!(!wire.contains("secret text"));
            to.receive(serde_json::from_str(&wire).unwrap(), true)
                .unwrap();
        }
    }
    #[test]
    fn carried_across_restart() {
        let (mut a, mut b, mut h) = (node("Alex"), node("Sam"), node("helper"));
        a.pair("").unwrap();
        let code = a.pair.as_ref().unwrap().code.clone();
        b.pair(&code).unwrap();
        ferry(&b, &mut a);
        ferry(&a, &mut b);
        ferry(&b, &mut a);
        assert!(a.pair.is_none() && b.pair.is_none());
        let send = json!({"op":"send","arg":b.data.id,"text":"secret text"});
        a.call(json!({"op":"confirm","arg":b.data.id})).unwrap();
        assert!(a.call(send.clone()).is_err());
        b.call(json!({"op":"confirm","arg":a.data.id})).unwrap();
        ferry(&a, &mut b);
        ferry(&b, &mut a);
        a.call(send).unwrap();
        ferry(&a, &mut h);
        assert!(h.data.messages.is_empty());
        let saved = h.call(json!({"op":"save"})).unwrap();
        let mut restarted = Node::default();
        assert!(restarted
            .call(json!({"op":"init","arg":b.vault,"saved":saved}))
            .is_err());
        restarted
            .call(json!({"op":"init","arg":h.vault,"saved":saved}))
            .unwrap();
        let mut bad = restarted.data.queue.last().unwrap().clone();
        bad.until -= 1;
        b.receive(bad, true).unwrap();
        assert!(b.data.messages.is_empty());
        ferry(&restarted, &mut b);
        ferry(&restarted, &mut b);
        assert_eq!(b.data.messages.len(), 1);
        assert_eq!(b.data.messages[0]["text"], "secret text");
        ferry(&b, &mut restarted);
        ferry(&restarted, &mut a);
        assert_eq!(a.data.messages[0]["delivered"], true);
    }
    #[test]
    fn confirmation_arriving_before_last_handshake_packet() {
        let (mut a, mut b) = (node("A"), node("B"));
        a.pair("").unwrap();
        b.pair(&a.pair.as_ref().unwrap().code).unwrap();
        ferry(&b, &mut a);
        ferry(&a, &mut b);
        b.call(json!({"op":"confirm","arg":a.data.id})).unwrap();
        b.data.queue.reverse();
        ferry(&b, &mut a);
        assert!(a.data.friends[0].them);
    }
    #[test]
    fn house_car_house_car_in_brief_contacts() {
        let (mut source, mut destination) = (node("Home"), node("Friend"));
        source.pair("").unwrap();
        destination
            .pair(&source.pair.as_ref().unwrap().code)
            .unwrap();
        ferry(&destination, &mut source);
        ferry(&source, &mut destination);
        ferry(&destination, &mut source);
        source
            .call(json!({"op":"confirm","arg":destination.data.id}))
            .unwrap();
        destination
            .call(json!({"op":"confirm","arg":source.data.id}))
            .unwrap();
        ferry(&source, &mut destination);
        ferry(&destination, &mut source);
        source
            .call(json!({"op":"send","arg":destination.data.id,"text":"secret text"}))
            .unwrap();
        let mut helpers = [node("Car A"), node("House"), node("Car B")];
        let mut previous = &mut source;
        for helper in &mut helpers {
            let batch = previous.call(json!({"op":"batch"})).unwrap();
            helper
                .call(json!({"op":"receive","packet":batch[0]}))
                .unwrap();
            assert!(helper.data.messages.is_empty());
            previous = helper;
        }
        ferry(previous, &mut destination);
        assert_eq!(destination.data.messages[0]["text"], "secret text");
    }
    /// What a relay does: hand over events that carry a requested label.
    fn relay(events: &[Value], to: &mut Node) -> usize {
        let labels = to.call(json!({"op":"labels"})).unwrap();
        let wanted = |e: &&Value| labels.as_array().unwrap().contains(&e["tags"][0][1]);
        let mut fresh = 0;
        for event in events.iter().filter(wanted) {
            fresh += (to.call(json!({"op":"arrive","event":event})).unwrap() == true) as usize;
        }
        fresh
    }
    fn post(from: &mut Node) -> Vec<Value> {
        let ids = from.call(json!({"op":"outbox"})).unwrap();
        ids.as_array()
            .unwrap()
            .iter()
            .map(|id| from.call(json!({"op":"event","arg":id})).unwrap())
            .collect()
    }
    fn online_friends() -> (Node, Node) {
        let (mut a, mut b) = (node("A"), node("B"));
        a.pair("").unwrap();
        b.pair(&a.pair.as_ref().unwrap().code).unwrap();
        relay(&post(&mut b), &mut a);
        relay(&post(&mut a), &mut b);
        relay(&post(&mut b), &mut a);
        assert!(a.pair.is_none() && b.pair.is_none());
        a.call(json!({"op":"confirm","arg":b.data.id})).unwrap();
        b.call(json!({"op":"confirm","arg":a.data.id})).unwrap();
        relay(&post(&mut a), &mut b);
        relay(&post(&mut b), &mut a);
        assert!(a.data.friends[0].them && b.data.friends[0].them);
        (a, b)
    }
    #[test]
    fn car_leaves_an_offline_message_on_a_relay() {
        let (mut a, mut b) = online_friends();
        let mut car = node("Car");
        a.call(json!({"op":"send","arg":b.data.id,"text":"secret text"}))
            .unwrap();
        ferry(&a, &mut car);
        let events = post(&mut car);
        assert!(!json!(events).to_string().contains("secret"));
        assert_eq!(relay(&events, &mut car), 0);
        assert_eq!(relay(&events, &mut b), 1);
        assert_eq!(relay(&post(&mut a), &mut b), 0);
        assert_eq!(b.data.messages.len(), 1);
        relay(&post(&mut b), &mut a);
        assert_eq!(a.data.messages[0]["delivered"], true);
    }
    #[test]
    fn events_are_valid_and_unlinkable() {
        let (mut a, b) = online_friends();
        a.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        let (one, two) = (post(&mut a).remove(0), post(&mut a).remove(0));
        assert_ne!(one["pubkey"], two["pubkey"]);
        assert_eq!(one["tags"], two["tags"]);
        let signed = json!([
            0,
            one["pubkey"],
            one["created_at"],
            one["kind"],
            one["tags"],
            one["content"]
        ]);
        let digest = Sha256::digest(signed.to_string().as_bytes());
        assert_eq!(one["id"], hex::encode(digest));
        let bytes = |v: &Value| hex::decode(v.as_str().unwrap()).unwrap();
        k256::schnorr::VerifyingKey::from_bytes(&bytes(&one["pubkey"]))
            .unwrap()
            .verify_raw(
                &digest,
                &k256::schnorr::Signature::try_from(bytes(&one["sig"]).as_slice()).unwrap(),
            )
            .unwrap();
        assert_eq!(
            a.call(json!({"op":"identify","event":one})).unwrap(),
            one["tags"][1][1]
        );
        assert_ne!(label("k", 1), label("k", 2));
    }
    #[test]
    fn relay_junk_is_never_kept() {
        let (mut a, mut b) = online_friends();
        a.data.queue.clear();
        b.data.queue.clear();
        let mut junk = node("Stranger");
        junk.enqueue_as(
            &hex::encode(random::<32>()),
            json!(["text", "x"]),
            now() + WEEK,
            b.labels()[8].clone(),
        )
        .unwrap();
        assert_eq!(relay(&post(&mut junk), &mut b), 0);
        assert!(b.data.queue.is_empty());
        assert!(b.call(json!({"op":"arrive","event":{"kind":1}})).is_err());
    }
    #[test]
    fn label_is_recovered_after_an_older_carrier() {
        let (mut a, b) = online_friends();
        a.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        let full = a.data.queue[0].clone();
        let mut bare = full.clone();
        bare.tag.clear();
        let mut c = node("C");
        assert!(c.receive(bare.clone(), true).unwrap());
        assert!(post(&mut c).is_empty());
        assert!(c.receive(full.clone(), true).unwrap());
        assert!(!c.receive(full.clone(), true).unwrap());
        assert_eq!(post(&mut c).len(), 1);
        a.data.queue = vec![bare];
        a.relabel();
        assert_eq!(a.data.queue[0].tag, full.tag);
    }
    #[test]
    fn wrong_code_and_expiry() {
        let (mut a, mut b) = (node("A"), node("B"));
        a.pair("").unwrap();
        b.pair(&hex::encode(random::<32>())).unwrap();
        ferry(&b, &mut a);
        assert!(a.data.friends.is_empty());
        assert_eq!(a.pair.unwrap().step, 1);
        let mut p = b.data.queue[0].clone();
        p.until = now() - 1;
        assert!(!node("C").receive(p, true).unwrap());
    }
}
