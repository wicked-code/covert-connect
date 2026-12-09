use anyhow::Result;
use std::cell::RefCell;
use crypto::kdf::Kdf;

// ±1 epochs for the main protocol + ±1 epochs for the special request
const KEY_CACHE_SIZE: usize = 6;
const HEADER_KEY_LEN: usize = 32;

#[derive(Clone, Copy)]
struct CachedKey {
    kdf: Kdf,
    key_epoch: i64,
    key: [u8; HEADER_KEY_LEN],
    last_used: u64,
}

struct KeyCache {
    entries: [Option<CachedKey>; KEY_CACHE_SIZE],
    tick: u64,
}

thread_local! {
    static KEY_CACHE: RefCell<KeyCache> = const {
        RefCell::new(KeyCache { entries: [None; KEY_CACHE_SIZE], tick: 0 })
    };
}

pub(crate) fn derive_key_cached(kdf: Kdf, key: &str, key_epoch: i64, out: &mut [u8]) -> Result<()> {
    KEY_CACHE.with_borrow_mut(|cache| {
        cache.tick += 1;
        let tick = cache.tick;

        if let Some(entry) = cache
            .entries
            .iter_mut()
            .flatten()
            .find(|e| e.kdf == kdf && e.key_epoch == key_epoch)
        {
            entry.last_used = tick;
            out.copy_from_slice(&entry.key);
            return Ok(());
        }

        let mut derived = [0u8; HEADER_KEY_LEN];
        kdf.derive_key_from_timestamp(key.as_bytes(), key_epoch, &mut derived)?;
        out.copy_from_slice(&derived);

        // empty slot first, otherwise least recently used
        let slot = cache
            .entries
            .iter_mut()
            .min_by_key(|e| e.as_ref().map_or(0, |e| e.last_used))
            .unwrap();
        *slot = Some(CachedKey { kdf, key_epoch, key: derived, last_used: tick });
        Ok(())
    })
}
