use super::DesktopAppInfo;
use anyhow::{Context, Result, ensure};
use objc2::{AnyThread, rc::autoreleasepool};
use objc2_app_kit::{NSBitmapImageFileType, NSBitmapImageRep, NSWorkspace};
use objc2_foundation::{NSBundle, NSDictionary, NSPoint, NSRect, NSSize, NSString};
use std::{mem::size_of_val, path::Path};

pub(super) fn process_ids() -> Result<Vec<u32>> {
    let mut ids = vec![0u32; 1024];
    loop {
        let bytes = size_of_val(ids.as_slice()).try_into()?;
        // proc_listallpids takes the buffer size in bytes but returns a PID count.
        let count = unsafe { libc::proc_listallpids(ids.as_mut_ptr().cast(), bytes) };
        ensure!(count > 0, "Unable to enumerate processes");
        if (count as usize) < ids.len() {
            ids.truncate(count as usize);
            return Ok(ids);
        }
        ids.resize(ids.len() * 2, 0);
    }
}

pub(super) fn app_info(path: &Path) -> Result<DesktopAppInfo> {
    autoreleasepool(|_| {
        let bundle_path = path
            .ancestors()
            .find(|p| p.extension().is_some_and(|ext| ext.eq_ignore_ascii_case("app")));
        let icon_path = NSString::from_str(&bundle_path.unwrap_or(path).to_string_lossy());
        let bundle = bundle_path.and_then(|_| NSBundle::bundleWithPath(&icon_path));

        // Only a selected .app directory needs resolving. A running helper must
        // retain its own executable name even when it lives inside a bundle.
        let executable_name = if bundle_path == Some(path) && path.is_dir() {
            let executable = bundle
                .as_ref()
                .and_then(|b| b.executablePath())
                .context("Missing bundle executable")?;
            Path::new(&executable.to_string())
                .file_name()
                .context("Missing executable name")?
                .to_string_lossy()
                .into_owned()
        } else {
            path.file_name()
                .context("Missing executable name")?
                .to_string_lossy()
                .into_owned()
        };
        let display_name = bundle.as_ref().and_then(|bundle| {
            ["CFBundleDisplayName", "CFBundleName"].into_iter().find_map(|key| {
                let value = bundle.objectForInfoDictionaryKey(&NSString::from_str(key))?;
                let name = value.downcast_ref::<NSString>()?.to_string().trim().to_owned();
                (!name.is_empty()).then_some(name)
            })
        });
        Ok(DesktopAppInfo {
            executable_name,
            display_name,
            icon: icon_png(&icon_path),
        })
    })
}

fn icon_png(path: &NSString) -> Option<Vec<u8>> {
    let icon = NSWorkspace::sharedWorkspace().iconForFile(path);
    let mut rect = NSRect::new(NSPoint::ZERO, NSSize::new(64.0, 64.0));
    // The rect is local to this call. No graphics context or drawing hints are needed.
    let image = unsafe { icon.CGImageForProposedRect_context_hints(&mut rect, None, None)? };
    let bitmap = NSBitmapImageRep::initWithCGImage(NSBitmapImageRep::alloc(), &image);
    let properties = NSDictionary::new();
    // An empty dictionary requests the default PNG encoder settings.
    unsafe { bitmap.representationUsingType_properties(NSBitmapImageFileType::PNG, &properties) }
        .map(|data| data.to_vec())
}
