//! Keeping the computer awake while a job runs (BackgroundWork.swift): idle sleep is held off;
//! closing a laptop's lid still sleeps it, and the job says so.

use std::sync::Mutex;

static HOLD: Mutex<Option<Holder>> = Mutex::new(None);

#[cfg(target_os = "macos")]
struct Holder(std::process::Child);

#[cfg(windows)]
struct Holder(std::sync::mpsc::Sender<()>);

#[cfg(not(any(windows, target_os = "macos")))]
struct Holder;

pub fn hold(on: bool) {
    let mut g = HOLD.lock().unwrap_or_else(|e| e.into_inner());
    if !on {
        if let Some(h) = g.take() {
            release(h);
        }
        return;
    }
    if g.is_some() {
        return;
    }
    *g = take();
}

#[cfg(target_os = "macos")]
fn take() -> Option<Holder> {
    // caffeinate holds idle sleep off for as long as it runs, and goes if the app does (-w)
    std::process::Command::new("/usr/bin/caffeinate")
        .args(["-i", "-w", &std::process::id().to_string()])
        .spawn()
        .ok()
        .map(Holder)
}

#[cfg(target_os = "macos")]
fn release(mut h: Holder) {
    let _ = h.0.kill();
    let _ = h.0.wait();
}

#[cfg(windows)]
fn take() -> Option<Holder> {
    use windows_sys::Win32::System::Power::{SetThreadExecutionState, ES_CONTINUOUS, ES_SYSTEM_REQUIRED};
    // the request belongs to the thread that makes it: one thread holds it until told to let go
    let (tx, rx) = std::sync::mpsc::channel::<()>();
    std::thread::spawn(move || unsafe {
        SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED);
        let _ = rx.recv();
        SetThreadExecutionState(ES_CONTINUOUS);
    });
    Some(Holder(tx))
}

#[cfg(windows)]
fn release(h: Holder) {
    let _ = h.0.send(());
}

#[cfg(not(any(windows, target_os = "macos")))]
fn take() -> Option<Holder> {
    None
}

#[cfg(not(any(windows, target_os = "macos")))]
fn release(_h: Holder) {}
