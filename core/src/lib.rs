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
/// The longest sealed body, in hex, that any version accepts.
const LONGEST: usize = 1900;
/// Remembered packets. Strangers fill 512 at most, the rest come from friends.
const REMEMBERED: usize = 16384;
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
/// A friend chooses this name, so leave out anything that could disguise it.
fn tidy(name: &str) -> String {
    let hidden = |c: char| {
        c.is_control()
            || matches!(c, '\u{200b}' | '\u{200e}' | '\u{200f}' | '\u{feff}')
            || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2060}'..='\u{206f}')
    };
    let name: String = name.chars().filter(|c| !hidden(*c)).take(32).collect();
    match name.trim() {
        "" => "Friend".into(),
        name => name.into(),
    }
}
fn lower_hex(s: &str) -> bool {
    s.bytes()
        .all(|c| c.is_ascii_digit() || matches!(c, b'a'..=b'f'))
}
/// Signs what each release offers, in the release workflow only. BIP340.
const RELEASE_KEY: &str = "76e1d42f8e1019e6c658bc607d3cd072a3e61e070525e94a3ae5b9f3bd768a41";
/// Signed along with the description, so the signature means nothing else.
const RELEASE_CONTEXT: &[u8] = b"HopFerry update 1\n";
const DOWNLOADS: &str = "https://github.com/hopferry/hopferry/releases/download/";
/// Checks a published update notice and returns one platform's download.
/// Given a path, the file there must be exactly that download.
fn release(v: &Value, key: &str) -> Result<Value> {
    use k256::schnorr::{Signature, VerifyingKey};
    let notice = &v["release"];
    let signed = notice["signed"].as_str().ok_or("No signed update")?;
    let sig = hex::decode(notice["sig"].as_str().unwrap_or("")).unwrap_or_default();
    let digest = Sha256::digest([RELEASE_CONTEXT, signed.as_bytes()].concat());
    let key = hex::decode(key).unwrap_or_default();
    let valid = VerifyingKey::from_bytes(&key).ok().is_some_and(|k| {
        Signature::try_from(sig.as_slice()).is_ok_and(|s| k.verify_raw(&digest, &s).is_ok())
    });
    if !valid {
        return Err("This update isn't signed by HopFerry");
    }
    let about: Value = serde_json::from_str(signed).map_err(|_| "Unreadable update")?;
    let file = &about["files"][v["platform"].as_str().unwrap_or("")];
    let (version, url, sha256, size) = (
        about["version"].as_str().unwrap_or(""),
        file["url"].as_str().unwrap_or(""),
        file["sha256"].as_str().unwrap_or(""),
        file["size"].as_u64().unwrap_or(0),
    );
    // The outer copy is what older versions read. Both must agree.
    if version.is_empty() || notice["version"] != version {
        return Err("Unreadable update");
    }
    if !url.starts_with(DOWNLOADS) || sha256.len() != 64 || !lower_hex(sha256) {
        return Err("No update for this device");
    }
    if !(1..=500_000_000).contains(&size) {
        return Err("No update for this device");
    }
    if let Some(path) = v["path"].as_str() {
        let mut hash = Sha256::new();
        let read = std::fs::File::open(path).and_then(|mut f| std::io::copy(&mut f, &mut hash));
        if read.ok() != Some(size) || hex::encode(hash.finalize()) != sha256 {
            return Err("The download was damaged. Try again");
        }
    }
    Ok(json!({"version":version,"url":url,"sha256":sha256,"size":size}))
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
    /// Pairings finished since launch, so the screen notices a repeated one.
    paired: usize,
}
fn builder() -> snow::Builder<'static> {
    snow::Builder::new("Noise_XXpsk3_25519_ChaChaPoly_BLAKE2s".parse().unwrap())
}
impl Node {
    fn friend(&self, id: &str) -> Result<usize> {
        let found = self.data.friends.iter().position(|f| f.id == id);
        found.ok_or("Unknown friend")
    }
    fn enqueue(&mut self, k: &str, v: Value, until: u64) -> Result<String> {
        self.enqueue_as(k, v, until, label(k, now() / DAY))
    }
    fn enqueue_as(&mut self, k: &str, v: Value, until: u64, tag: String) -> Result<String> {
        let body = seal(k, v.to_string().as_bytes(), &until.to_be_bytes())?;
        // Quotes and line breaks take more room once encoded.
        if body.len() > LONGEST {
            return Err("Try sending a shorter message");
        }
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
            .flat_map(|f| (today.saturating_sub(8)..=today + 1).map(|day| label(&f.rx, day)))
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
            let name = tidy(info[0].as_str().ok_or("Missing name")?);
            let rx = info[1].as_str().ok_or("Missing key")?.to_ascii_lowercase();
            key(&rx)?;
            if self.data.id == id || rx == p.tx {
                self.pair = None;
                return Err("Use this invitation on another device");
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
            // Pairing again recovers from an exchange that only one side
            // finished. The handshake proves it is the same identity, but
            // both people confirm again because the keys are new.
            self.data.friends.retain(|f| f.id != id);
            self.paired += 1;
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
            // Offline clocks drift. Labels allow for a day as well.
            || p.until > now() + WEEK + DAY
            || p.body.len() > LONGEST
            || p.body.len() < 80
            || !lower_hex(&p.body)
            || self.data.seen.contains_key(&id)
            || self.data.seen.len() >= REMEMBERED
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
                // Friends only send text once they have both confirmations, so
                // it stands in for a "yes" that is late or lost.
                Some("text") if f.me => {
                    f.them = true;
                    let text = v[1].as_str().unwrap_or("");
                    if !text.is_empty() && text.len() <= 600 {
                        let tx = f.tx.clone();
                        // Already here if the clock was wrong for a while.
                        let known = |m: &Value| m["id"] == *id && m["friend"] == *f.id;
                        if !self.data.messages.iter().any(known) {
                            self.data.messages.push(
                                json!({"id":id,"friend":f.id,"text":text,"mine":false,"time":now()}),
                            );
                        }
                        self.enqueue(&tx, json!(["ack", id]), now() + WEEK)?;
                    }
                }
                Some("ack") => {
                    for m in &mut self.data.messages {
                        if m["friend"] == f.id && m["mine"] == true && m["id"] == v[1] {
                            m["delivered"] = json!(true);
                        }
                    }
                    // Also when the chat was cleared. Only our own packets to
                    // this friend, so an ack can't drop what we carry for others.
                    let tx = &f.tx;
                    self.data.queue.retain(|x| {
                        x.id() != v[1] || open(tx, &x.body, &x.until.to_be_bytes()).is_none()
                    });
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
                    // Version 0.3.0 could store these, and then not show them.
                    self.data.messages.retain(|m| m["text"].is_string());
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
                // A copy under another label would never reach the friend.
                let found = Packet::from_event(&v["event"]).and_then(|p| {
                    let id = p.id();
                    let mut queue = self.data.queue.iter();
                    queue.any(|q| q.tag == p.tag && q.id() == id).then_some(id)
                });
                return Ok(json!(found));
            }
            "arrive" => {
                let p = Packet::from_event(&v["event"]).ok_or("Bad packet")?;
                return Ok(json!(self.receive(p, false)?));
            }
            // Forgets a friend for good: their keys, the chat and anything
            // still waiting to reach them. They aren't told. Whatever they send
            // later looks like anyone else's sealed packet.
            "remove" => {
                let f = self.friend(arg)?;
                let tx = self.data.friends.remove(f).tx;
                self.data.messages.retain(|m| m["friend"] != arg);
                self.data
                    .queue
                    .retain(|p| open(&tx, &p.body, &p.until.to_be_bytes()).is_none());
            }
            // Only this device's copy. Messages on their way still travel.
            "clear" => {
                self.friend(arg)?;
                self.data.messages.retain(|m| m["friend"] != arg);
            }
            "release" => return release(&v, RELEASE_KEY),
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
            json!({"name":self.data.name,"id":self.data.id,"friends":friends,"messages":self.data.messages,"pending":self.data.queue.len(),"code":self.pair.as_ref().map(|p|&p.code),"paired":self.paired}),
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
    use k256::schnorr::VerifyingKey;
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
    fn pairing_again_repairs_a_half_finished_exchange() {
        for lost in [true, false] {
            let (mut a, mut b) = (node("A"), node("B"));
            a.pair("").unwrap();
            b.pair(&a.pair.as_ref().unwrap().code).unwrap();
            ferry(&b, &mut a);
            ferry(&a, &mut b);
            // The last packet never arrives, so only B knows about A.
            assert_eq!((a.data.friends.len(), b.data.friends.len()), (0, 1));
            b.call(json!({"op":"confirm","arg":a.data.id})).unwrap();
            let (inviter, joiner) = if lost {
                (&mut a, &mut b)
            } else {
                (&mut b, &mut a)
            };
            inviter.pair("").unwrap();
            joiner.pair(&inviter.pair.as_ref().unwrap().code).unwrap();
            ferry(joiner, inviter);
            ferry(inviter, joiner);
            ferry(joiner, inviter);
            for (x, y) in [(&a, &b), (&b, &a)] {
                assert_eq!(x.data.friends.len(), 1);
                assert_eq!(x.data.friends[0].tx, y.data.friends[0].rx);
                assert!(!x.data.friends[0].me && !x.data.friends[0].them);
            }
            assert_eq!(b.call(json!({"op":"view"})).unwrap()["paired"], 2);
        }
    }
    #[test]
    fn text_arriving_before_the_confirmation_is_kept() {
        let (mut a, mut b) = online_friends();
        // As if A's confirmation were still on its way, or had expired.
        b.data.friends[0].them = false;
        a.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        ferry(&a, &mut b);
        assert_eq!(b.data.messages[0]["text"], "hi");
        assert!(b.data.friends[0].them);
        // Someone we have not confirmed still can't write to us.
        b.data.friends[0].me = false;
        a.call(json!({"op":"send","arg":b.data.id,"text":"again"}))
            .unwrap();
        ferry(&a, &mut b);
        assert_eq!(b.data.messages.len(), 1);
    }
    #[test]
    fn malformed_text_from_a_friend_is_not_stored() {
        let (mut a, mut b) = online_friends();
        a.data.queue.clear();
        let k = a.data.friends[0].tx.clone();
        for odd in [
            json!(7),
            Value::Null,
            json!(["x"]),
            json!(""),
            json!("x".repeat(601)),
        ] {
            a.enqueue(&k, json!(["text", odd]), now() + WEEK).unwrap();
        }
        ferry(&a, &mut b);
        assert!(b.data.messages.is_empty());
        b.data.messages.push(json!({"friend":a.data.id,"text":7}));
        let saved = b.call(json!({"op":"save"})).unwrap();
        let mut again = Node::default();
        again
            .call(json!({"op":"init","arg":b.vault,"saved":saved}))
            .unwrap();
        assert!(again.data.messages.is_empty());
    }
    #[test]
    fn a_text_is_shown_once_even_if_the_clock_was_wrong() {
        let (mut a, mut b) = online_friends();
        a.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        ferry(&a, &mut b);
        b.data.seen.clear();
        ferry(&a, &mut b);
        assert_eq!(b.data.messages.len(), 1);
    }
    #[test]
    fn text_that_grows_too_long_is_refused_when_sending() {
        let (mut a, mut b) = online_friends();
        a.data.queue.clear();
        let mut send = |text: String| {
            a.call(json!({"op":"send","arg":b.data.id,"text":text}))
                .is_ok()
        };
        assert!(!send("\"".repeat(600)));
        assert!(!send("x".repeat(601)));
        assert!(send("x".repeat(600)));
        assert!(send("\n".repeat(400)));
        assert_eq!(a.data.queue.len(), 2);
        ferry(&a, &mut b);
        assert_eq!(b.data.messages.len(), 2);
    }
    #[test]
    fn a_copy_under_a_false_label_does_not_count() {
        let (mut a, b) = online_friends();
        a.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        let mut event = post(&mut a).remove(0);
        event["tags"][0][1] = json!("0".repeat(32));
        assert!(a
            .call(json!({"op":"identify","event":event}))
            .unwrap()
            .is_null());
    }
    #[test]
    fn a_removed_friend_is_forgotten() {
        let (mut a, mut b) = online_friends();
        a.data.queue.clear();
        b.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        ferry(&a, &mut b);
        b.call(json!({"op":"send","arg":a.data.id,"text":"hello"}))
            .unwrap();
        ferry(&b, &mut a);
        // Carried for other people, so these stay.
        assert!(a.receive(stranger(), true).unwrap());
        assert!(a.receive(stranger(), true).unwrap());
        a.call(json!({"op":"send","arg":b.data.id,"text":"waiting"}))
            .unwrap();
        assert_eq!(a.data.queue.len(), 4);
        let view = a.call(json!({"op":"remove","arg":b.data.id})).unwrap();
        assert_eq!(view["friends"], json!([]));
        assert_eq!(view["messages"], json!([]));
        assert_eq!(a.data.queue.len(), 2);
        assert!(a.labels().is_empty());
        // Later texts look like anyone else's and are never shown.
        b.call(json!({"op":"send","arg":a.data.id,"text":"still there?"}))
            .unwrap();
        ferry(&b, &mut a);
        assert!(a.data.messages.is_empty());
        assert!(a.call(json!({"op":"remove","arg":b.data.id})).is_err());
    }
    fn stranger() -> Packet {
        let mut s = node("Stranger");
        s.enqueue(
            &hex::encode(random::<32>()),
            json!(["text", "x"]),
            now() + WEEK,
        )
        .unwrap();
        s.data.queue.pop().unwrap()
    }
    #[test]
    fn clearing_a_chat_keeps_the_friend_and_the_delivery() {
        let (mut a, mut b) = online_friends();
        a.data.queue.clear();
        b.data.queue.clear();
        a.call(json!({"op":"send","arg":b.data.id,"text":"hi"}))
            .unwrap();
        let view = a.call(json!({"op":"clear","arg":b.data.id})).unwrap();
        assert_eq!(view["messages"], json!([]));
        assert_eq!(view["friends"].as_array().unwrap().len(), 1);
        ferry(&a, &mut b);
        assert_eq!(b.data.messages[0]["text"], "hi");
        // The receipt still ends the trip, though nothing shows it.
        ferry(&b, &mut a);
        assert!(a.data.queue.is_empty());
        assert!(a.call(json!({"op":"clear","arg":"nobody"})).is_err());
    }
    const TEST_KEY: &str = "08251af487e520514e8affd0973eb029a610361d27ea37501eacbb84ddfc2a09";
    /// Made by .github/scripts/sign_update.py with a key used only here.
    fn signed_notice() -> Value {
        json!({"version": "9.9.9", "signed": "{\"files\":{\"android\":{\"sha256\":\"60603127c5da8e735f967dc0cf5ee4792a1500ee674ea5e509ae0521b8a48881\",\"size\":16,\"url\":\"https://github.com/hopferry/hopferry/releases/download/v9.9.9/x.apk\"}},\"version\":\"9.9.9\"}", "sig": "49ab4bd58263ab2bff916797a71e8e56edce55b442e6246e7a81cc71f3922c30e6ccfc0bebe233a7da38e90e699f8ebc53e0cbb20ddae0e029006f16d57d0bb5"})
    }
    #[test]
    fn only_a_signed_untouched_update_is_accepted() {
        let ask = |notice: &Value, platform: &str, path: Option<&str>| {
            release(
                &json!({"release":notice,"platform":platform,"path":path}),
                TEST_KEY,
            )
        };
        let notice = signed_notice();
        let found = ask(&notice, "android", None).unwrap();
        assert_eq!(found["version"], "9.9.9");
        assert_eq!(found["size"], 16);
        assert!(ask(&notice, "windows", None).is_err());
        let file = std::env::temp_dir().join(format!("hf-{}", hex::encode(random::<8>())));
        std::fs::write(&file, "pretend download").unwrap();
        let path = file.to_str().unwrap();
        assert!(ask(&notice, "android", Some(path)).is_ok());
        std::fs::write(&file, "pretend downloaD").unwrap();
        assert!(ask(&notice, "android", Some(path)).is_err());
        std::fs::write(&file, "pretend download!").unwrap();
        assert!(ask(&notice, "android", Some(path)).is_err());
        std::fs::remove_file(&file).unwrap();
        assert!(ask(&notice, "android", Some(path)).is_err());
        let mut changed = notice.clone();
        changed["signed"] = json!(notice["signed"].as_str().unwrap().replace("x.apk", "y.apk"));
        assert!(ask(&changed, "android", None).is_err());
        let mut older = notice.clone();
        older["version"] = json!("9.9.8");
        assert!(ask(&older, "android", None).is_err());
        // The release key is real, and this notice isn't from it.
        assert_ne!(RELEASE_KEY, TEST_KEY);
        assert!(VerifyingKey::from_bytes(&hex::decode(RELEASE_KEY).unwrap()).is_ok());
        assert!(release(&json!({"release":notice,"platform":"android"}), RELEASE_KEY).is_err());
        let mut n = Node::default();
        assert!(n
            .call(json!({"op":"release","release":notice,"platform":"android"}))
            .is_err());
    }
    #[test]
    fn names_cannot_hide_anything() {
        assert_eq!(tidy(" Sam\u{202e}\n\u{0} "), "Sam");
        assert_eq!(tidy("\u{200b}\t"), "Friend");
        assert_eq!(tidy(&"é".repeat(400)).chars().count(), 32);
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
