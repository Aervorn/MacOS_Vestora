//! Écritures sur le disque : quitter ou relancer l'app attend la fin de celles en cours.

use std::sync::{PoisonError, RwLock, RwLockReadGuard};

static WRITES: RwLock<()> = RwLock::new(());

/// À garder le temps d'une écriture. Plusieurs peuvent avoir lieu en même temps.
pub fn begin() -> RwLockReadGuard<'static, ()> {
    WRITES.read().unwrap_or_else(PoisonError::into_inner)
}

/// En quittant : attend les écritures en cours, et n'en laisse plus commencer.
pub fn finish() {
    std::mem::forget(WRITES.write().unwrap_or_else(PoisonError::into_inner));
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::time::Duration;

    /// Un seul test : `finish` ferme les écritures pour de bon.
    #[test]
    fn quitter_attend_l_ecriture_en_cours() {
        static WRITTEN: AtomicBool = AtomicBool::new(false);
        let (started, wait) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let _writing = super::begin();
            started.send(()).unwrap();
            std::thread::sleep(Duration::from_millis(100));
            WRITTEN.store(true, Ordering::SeqCst);
        });
        wait.recv().unwrap();
        super::finish();
        assert!(WRITTEN.load(Ordering::SeqCst));
    }
}
