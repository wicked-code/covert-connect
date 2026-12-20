use anyhow::Result;

#[cfg(target_os = "macos")]
#[path = "desktop_apps/macos.rs"]
mod platform;
#[cfg(target_os = "windows")]
#[path = "desktop_apps/windows.rs"]
mod platform;

pub struct DesktopAppInfo {
    pub executable_name: String,
    pub display_name: Option<String>,
    pub icon: Option<Vec<u8>>,
}

pub struct RunningProcess {
    pub pid: u32,
    pub path: String,
}

// FRB runs these blocking OS calls on its worker pool.
pub fn get_desktop_app_info(path: String) -> Result<DesktopAppInfo> {
    #[cfg(any(target_os = "windows", target_os = "macos"))]
    {
        let path = std::path::Path::new(&path);
        anyhow::ensure!(path.is_absolute() && path.exists(), "Application path unavailable");
        platform::app_info(path)
    }
    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    anyhow::bail!("Desktop app info unavailable for {path}")
}

pub fn get_running_processes() -> Result<Vec<RunningProcess>> {
    #[cfg(any(target_os = "windows", target_os = "macos"))]
    {
        Ok(platform::process_ids()?
            .into_iter()
            .filter_map(|pid| {
                // Processes may terminate or deny access between enumeration and lookup.
                let path = sys_process::path_by_pid(pid).ok()?;
                Some(RunningProcess { pid, path })
            })
            .collect())
    }
    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    anyhow::bail!("Native process enumeration unavailable")
}

#[cfg(all(test, any(target_os = "windows", target_os = "macos")))]
mod tests {
    use super::*;

    #[test]
    fn finds_current_process_with_full_path() {
        let current = get_running_processes()
            .unwrap()
            .into_iter()
            .find(|p| p.pid == std::process::id())
            .unwrap();
        assert_eq!(std::path::Path::new(&current.path), std::env::current_exe().unwrap());
    }

    #[cfg(target_os = "windows")]
    #[test]
    fn windows_shell_metadata_preserves_route_key() {
        let path = std::path::PathBuf::from(std::env::var_os("SystemRoot").unwrap()).join("explorer.exe");
        let info = get_desktop_app_info(path.to_string_lossy().into_owned()).unwrap();
        assert_eq!(info.executable_name, "explorer.exe");
        assert!(!info.display_name.unwrap().is_empty());
        let decoder = png::Decoder::new(std::io::Cursor::new(info.icon.unwrap()));
        let mut reader = decoder.read_info().unwrap();
        let mut pixels = vec![0; reader.output_buffer_size().unwrap()];
        reader.next_frame(&mut pixels).unwrap();
        assert!(pixels.chunks_exact(4).any(|pixel| pixel[3] != 0));
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn macos_bundle_and_process_resolve_to_same_app() {
        let path = "/System/Applications/Calculator.app";
        let bundle = get_desktop_app_info(path.into()).unwrap();
        assert!(!bundle.display_name.as_deref().unwrap().is_empty());
        assert!(bundle.icon.unwrap().starts_with(b"\x89PNG"));
        let process = get_desktop_app_info(format!("{path}/Contents/MacOS/{}", bundle.executable_name)).unwrap();
        assert_eq!(process.executable_name, bundle.executable_name);
        assert_eq!(process.display_name, bundle.display_name);
    }
}
