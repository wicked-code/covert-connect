use super::DesktopAppInfo;
use anyhow::{Context, Result, ensure};
use std::{mem::size_of_val, path::Path, ptr};
use windows::{
    Win32::{
        Graphics::Imaging::{
            CLSID_WICImagingFactory, GUID_WICPixelFormat32bppRGBA, IWICImagingFactory, WICConvertBitmapSource,
        },
        Storage::FileSystem::{GetFileVersionInfoSizeW, GetFileVersionInfoW, VerQueryValueW},
        System::{
            Com::{CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, CoUninitialize},
            ProcessStatus::EnumProcesses,
        },
        UI::Shell::{SHFILEINFOW, SHGFI_ICON, SHGFI_LARGEICON, SHGetFileInfoW},
    },
    core::{HSTRING, Owned},
};

pub(super) fn process_ids() -> Result<Vec<u32>> {
    let mut ids = vec![0; 1024];
    loop {
        let capacity = size_of_val(ids.as_slice()).try_into()?;
        let mut bytes = 0;
        // EnumProcesses reports bytes written and gives no truncation flag.
        unsafe { EnumProcesses(ids.as_mut_ptr(), capacity, &mut bytes)? };
        if bytes < capacity {
            ids.truncate(bytes as usize / size_of::<u32>());
            return Ok(ids);
        }
        ids.resize(ids.len() * 2, 0);
    }
}

pub(super) fn app_info(path: &Path) -> Result<DesktopAppInfo> {
    let executable_name = path
        .file_name()
        .context("Missing executable name")?
        .to_string_lossy()
        .into_owned();
    let path = HSTRING::from(path.as_os_str());
    Ok(DesktopAppInfo {
        executable_name,
        display_name: display_name(&path),
        icon: icon_png(&path).ok(),
    })
}

fn display_name(path: &HSTRING) -> Option<String> {
    let size = unsafe { GetFileVersionInfoSizeW(path, None) };
    if size == 0 {
        return None;
    }
    let mut block = vec![0u32; (size as usize).div_ceil(4)];
    unsafe { GetFileVersionInfoW(path, None, size, block.as_mut_ptr().cast()).ok()? };

    // Translation lengths are bytes, string lengths are UTF-16 code units.
    // Bound every returned view to the version block, including malformed resources.
    let query = |key: &str, binary: bool| {
        let mut value = ptr::null_mut();
        let mut len = 0;
        unsafe {
            VerQueryValueW(block.as_ptr().cast(), &HSTRING::from(key), &mut value, &mut len)
                .ok()
                .ok()?;
        }
        let offset = (value as usize).checked_sub(block.as_ptr() as usize)?;
        let count = if binary { len as usize / 2 } else { len as usize };
        if offset % 2 != 0 || offset.checked_add(count.checked_mul(2)?)? > size as usize {
            return None;
        }
        // The block is DWORD-aligned and lives for the whole lookup.
        Some(unsafe { std::slice::from_raw_parts(value.cast::<u16>(), count) })
    };
    let translations = query(r"\VarFileInfo\Translation", true).unwrap_or_default();
    let read_field = |field: &str| {
        // Some executables omit the translation table but have English strings.
        for pair in translations.chunks_exact(2).chain([[0x0409, 0x04b0].as_slice()]) {
            let key = format!(r"\StringFileInfo\{:04x}{:04x}\{field}", pair[0], pair[1]);
            if let Some(value) = query(&key, false) {
                let name = String::from_utf16_lossy(value);
                let name = name.trim_end_matches('\0').trim();
                if !name.is_empty() {
                    return Some(name.to_owned());
                }
            }
        }
        None
    };
    shorter_name(read_field("FileDescription"), read_field("ProductName"))
}

fn shorter_name(description: Option<String>, product: Option<String>) -> Option<String> {
    // min_by_key keeps the first value (FileDescription) on ties.
    description
        .into_iter()
        .chain(product)
        .min_by_key(|name| name.chars().count())
}

struct ComApartment;

impl Drop for ComApartment {
    fn drop(&mut self) {
        unsafe { CoUninitialize() };
    }
}

fn icon_png(path: &HSTRING) -> Result<Vec<u8>> {
    // All COM objects and the owned shell icon are released before the worker exits COM.
    unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
        let _apartment = ComApartment;
        let mut info = SHFILEINFOW::default();
        let result = SHGetFileInfoW(
            path,
            Default::default(),
            Some(&mut info),
            size_of::<SHFILEINFOW>() as u32,
            SHGFI_ICON | SHGFI_LARGEICON,
        );
        ensure!(result != 0 && !info.hIcon.is_invalid(), "No shell icon");
        let icon = Owned::new(info.hIcon);
        let factory: IWICImagingFactory = CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER)?;
        let bitmap = factory.CreateBitmapFromHICON(*icon)?;
        let rgba = WICConvertBitmapSource(&GUID_WICPixelFormat32bppRGBA, &bitmap)?;
        let (mut width, mut height) = (0, 0);
        rgba.GetSize(&mut width, &mut height)?;
        ensure!(
            (1..=1024).contains(&width) && (1..=1024).contains(&height),
            "Invalid icon size"
        );
        let mut pixels = vec![0; (width * height * 4) as usize];
        rgba.CopyPixels(ptr::null(), width * 4, &mut pixels)?;

        let mut bytes = Vec::new();
        let mut encoder = png::Encoder::new(&mut bytes, width, height);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        encoder.write_header()?.write_image_data(&pixels)?;
        Ok(bytes)
    }
}

#[test]
fn prefers_shorter_windows_name_by_character_count() {
    let choose = |description: Option<&str>, product: Option<&str>| {
        shorter_name(description.map(str::to_owned), product.map(str::to_owned))
    };
    assert_eq!(choose(Some("Git for Windows"), Some("Git")).as_deref(), Some("Git"));
    assert_eq!(choose(Some("Тест"), Some("Tools")).as_deref(), Some("Тест"));
    assert_eq!(choose(Some("Word"), Some("Tool")).as_deref(), Some("Word"));
    assert_eq!(choose(None, Some("Git")).as_deref(), Some("Git"));
    assert_eq!(choose(Some("Git"), None).as_deref(), Some("Git"));
    assert_eq!(choose(None, None), None);
}
