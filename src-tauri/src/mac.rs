//! Touch ID et mise en veille, via les API d'Apple.

use block2::RcBlock;
use objc2::rc::Retained;
use objc2::runtime::Bool;
use objc2_app_kit::{NSWorkspace, NSWorkspaceWillSleepNotification};
use objc2_foundation::{
    NSDistributedNotificationCenter, NSError, NSFileManager, NSNotification, NSNotificationCenter,
    NSString, NSURL,
};
use objc2_local_authentication::{LAContext, LAPolicy};
use std::ptr::NonNull;
use std::sync::mpsc;

/// Touch ID, ou le mot de passe de la session. Bloque : à appeler hors du fil principal.
pub fn authenticate(reason: &str) -> Result<(), String> {
    let context = unsafe { LAContext::new() };
    let policy = LAPolicy::DeviceOwnerAuthentication;
    if unsafe { context.canEvaluatePolicy_error(policy) }.is_err() {
        return Err("Ni Touch ID ni mot de passe de session disponible.".into());
    }
    let (sender, receiver) = mpsc::channel();
    let reply = RcBlock::new(move |success: Bool, _error: *mut NSError| {
        let _ = sender.send(success.as_bool());
    });
    unsafe {
        context.evaluatePolicy_localizedReason_reply(policy, &NSString::from_str(reason), &reply);
    }
    match receiver.recv() {
        Ok(true) => Ok(()),
        _ => Err("Déverrouillage annulé.".into()),
    }
}

/// Appelle `lock` à la mise en veille et au verrouillage de l'écran, tant que l'app tourne.
pub fn on_sleep_or_screen_lock(lock: impl Fn() + Clone + 'static) {
    let observe = |center: &NSNotificationCenter, name: &NSString, lock: Box<dyn Fn()>| {
        let block = RcBlock::new(move |_: NonNull<NSNotification>| lock());
        let observer: Retained<_> = unsafe {
            center.addObserverForName_object_queue_usingBlock(Some(name), None, None, &block)
        };
        // L'observateur vit aussi longtemps que l'application.
        std::mem::forget(observer);
    };
    let workspace = NSWorkspace::sharedWorkspace();
    observe(
        &workspace.notificationCenter(),
        unsafe { NSWorkspaceWillSleepNotification },
        Box::new(lock.clone()),
    );
    let distributed = NSDistributedNotificationCenter::defaultCenter();
    observe(
        &distributed,
        &NSString::from_str("com.apple.screenIsLocked"),
        Box::new(lock),
    );
}

/// Met un fichier à la corbeille. Sans effet en cas d'échec.
pub fn trash(path: &std::path::Path) {
    let url = NSURL::fileURLWithPath(&NSString::from_str(&path.to_string_lossy()));
    let _ = NSFileManager::defaultManager().trashItemAtURL_resultingItemURL_error(&url, None);
}
