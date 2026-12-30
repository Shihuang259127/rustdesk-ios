//! iOS only supplies a path hint. Never persist it or reconnect a live session.
use std::sync::Mutex;
use std::time::{Duration, Instant};

#[derive(Default)]
struct State {
    cellular: bool,
    generation: u64,
    last: Option<(String, bool, Instant)>,
}

static PATH: Mutex<State> = Mutex::new(State {
    cellular: false,
    generation: 0,
    last: None,
});

#[cfg(any(target_os = "ios", test))]
#[cfg_attr(target_os = "ios", no_mangle)]
pub extern "C" fn ios_set_cellular_path(active: u8) {
    let mut state = PATH.lock().unwrap();
    state.cellular = active == 1;
    state.generation = state.generation.wrapping_add(1);
}

#[derive(Clone, Copy, Default)]
pub(super) struct Plan {
    generation: Option<u64>,
    recent_direct: Option<bool>,
    parallel_relay: bool,
}

impl Plan {
    pub(super) fn for_peer(peer: &str) -> Self {
        Self::from_state(&PATH.lock().unwrap(), peer, Instant::now())
    }

    fn from_state(state: &State, peer: &str, now: Instant) -> Self {
        if !state.cellular {
            return Self::default();
        }
        let recent_direct = state.last.as_ref().and_then(|(id, direct, at)| {
            (id == peer && now.duration_since(*at) < Duration::from_secs(600)).then_some(*direct)
        });
        Self {
            generation: Some(state.generation),
            recent_direct,
            parallel_relay: true,
        }
    }

    fn current(self, state: &State) -> bool {
        state.cellular && self.generation == Some(state.generation)
    }

    pub(super) fn is_cellular_attempt(self) -> bool {
        self.generation.is_some()
    }

    pub(super) fn for_primary(mut self, separate_tcp: bool) -> Self {
        self.parallel_relay &= !separate_tcp;
        self
    }

    pub(super) fn start_parallel_relay(self) -> bool {
        self.parallel_relay && self.active()
    }

    pub(super) fn active(self) -> bool {
        self.is_cellular_attempt() && self.current(&PATH.lock().unwrap())
    }

    pub(super) fn remember(self, peer: &str, direct: bool) {
        if self.generation.is_none() {
            return;
        }
        let mut state = PATH.lock().unwrap();
        if self.current(&state) {
            state.last = Some((peer.to_owned(), direct, Instant::now()));
        }
    }

    // (head start for direct transports, grace after relay is ready), in ms.
    pub(super) fn delays(self) -> (u64, u64) {
        match self.recent_direct {
            Some(false) => (0, 80),
            Some(true) => (450, 350),
            None => (180, 180),
        }
    }

    pub(super) fn window(self, configured: u64) -> u64 {
        if self.active() {
            configured.min(self.delays().1)
        } else {
            configured
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn network_switch_does_not_record_a_late_winner() {
        ios_set_cellular_path(1);
        let first = Plan::for_peer("test-peer");
        assert!(first.start_parallel_relay());
        assert_eq!(first.window(2500), 180);
        assert_eq!(first.window(50), 50);
        first.remember("test-peer", false);
        let retry = Plan::for_peer("test-peer");
        assert_eq!(retry.delays(), (0, 80));
        ios_set_cellular_path(0);
        assert_eq!(retry.window(2500), 2500);
        assert!(!retry.start_parallel_relay());
        assert!(!Plan::for_peer("test-peer").is_cellular_attempt());
        ios_set_cellular_path(1);
        retry.remember("test-peer", true);
        assert_eq!(Plan::for_peer("test-peer").delays(), (0, 80));
        ios_set_cellular_path(0);
    }

    #[test]
    fn only_recent_same_peer_results_affect_cellular() {
        let now = Instant::now();
        let mut state = State {
            cellular: true,
            ..State::default()
        };
        let cold = Plan::from_state(&state, "a", now).delays();
        for direct in [true, false] {
            state.last = Some(("a".into(), direct, now));
            let known = Plan::from_state(&state, "a", now).delays();
            assert_eq!(known.0 > cold.0, direct);
            assert_eq!(known.1 > cold.1, direct);
            assert_eq!(Plan::from_state(&state, "b", now).delays(), cold);
            assert_eq!(
                Plan::from_state(&state, "a", now + Duration::from_secs(600)).delays(),
                cold
            );
        }
    }

    #[test]
    fn wifi_unknown_and_stale_attempts_keep_original_policy() {
        let mut state = State::default();
        let wifi = Plan::from_state(&state, "a", Instant::now());
        assert_eq!(wifi.window(2500), 2500);
        state.cellular = true;
        assert!(!wifi.current(&state));
        let plan = Plan::from_state(&state, "a", Instant::now());
        assert!(plan.for_primary(false).parallel_relay);
        assert!(!plan.for_primary(true).parallel_relay);
        assert!(!wifi.start_parallel_relay());
        assert!(plan.current(&state));
        state.cellular = false;
        assert!(!plan.current(&state));
        state.generation += 1;
        state.cellular = true;
        assert!(!plan.current(&state));
    }
}
