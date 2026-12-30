use std::sync::atomic::{AtomicU64, Ordering};

#[derive(Default)]
pub(crate) struct UnlockIdentity {
    pub(crate) fingerprint: String,
    locked: bool,
    ticket: Option<u64>,
}

impl UnlockIdentity {
    // A late Face ID result must not authorize a later lock or connection.
    pub(crate) fn transition(&mut self, locked: bool) -> Option<String> {
        static NEXT: AtomicU64 = AtomicU64::new(1);
        if self.locked == locked {
            return None;
        }
        self.locked = locked;
        self.ticket = locked.then(|| NEXT.fetch_add(1, Ordering::Relaxed));
        Some(self.ticket.map(|id| id.to_string()).unwrap_or_default())
    }

    pub(crate) fn consume(&mut self, expected: &str) -> bool {
        let Some(ticket) = self.ticket else {
            return false;
        };
        if self.fingerprint.is_empty() || expected != format!("{ticket}:{}", self.fingerprint) {
            return false;
        }
        self.ticket = None;
        true
    }
}

#[test]
fn one_login_per_lock_on_the_same_connection() {
    let mut peer = UnlockIdentity {
        fingerprint: "fp".into(),
        ..Default::default()
    };
    let first = peer.transition(true).unwrap();
    assert!(!peer.consume(&format!("{first}:other")));
    assert!(peer.consume(&format!("{first}:fp")));
    assert!(!peer.consume(&format!("{first}:fp")));
    assert_eq!(peer.transition(true), None);
    peer.transition(false);
    let second = peer.transition(true).unwrap();
    peer.transition(false);
    let third = peer.transition(true).unwrap();
    assert!(!peer.consume(&format!("{second}:fp")));
    assert!(peer.consume(&format!("{third}:fp")));
    let mut next = UnlockIdentity {
        fingerprint: "fp".into(),
        ..Default::default()
    };
    next.transition(true);
    assert!(!next.consume(&format!("{third}:fp")));
}
