//! One job for the current user that starts `refresh run` every 10 minutes: launchd on macOS, Task Scheduler
//! on Windows and a systemd timer on Linux. The job has a fixed name, so there is never a second one.
use crate::paths::write_bytes_atomic;
use anyhow::{bail, Context, Result};
use std::path::Path;
use std::process::Command;

#[cfg(any(test, not(windows)))]
const SECONDS: u32 = 600;

/// Runs a system tool. The error is its own message.
fn tool(program: &str, args: &[&str]) -> Result<String> {
    let mut c = Command::new(program);
    c.args(args);
    #[cfg(windows)]
    std::os::windows::process::CommandExt::creation_flags(&mut c, 0x0800_0000); // No console window.
    let out = c.output().with_context(|| format!("{program} cannot be started"))?;
    if !out.status.success() {
        let said = String::from_utf8_lossy(if out.stderr.is_empty() { &out.stdout } else { &out.stderr }).trim().to_string();
        bail!("Your computer did not accept the refresh job. {program}: {said}");
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

#[cfg(any(test, target_os = "macos", windows))]
fn xml(s: &str) -> String {
    s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;")
}

#[cfg(any(test, target_os = "macos"))]
const LABEL: &str = "com.nullstatbonus.sellthat-companion.refresh";

#[cfg(any(test, target_os = "macos"))]
fn launchd_plist(program: &Path) -> String {
    format!(r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>{LABEL}</string>
  <key>ProgramArguments</key><array><string>{}</string><string>refresh</string><string>run</string></array>
  <key>StartInterval</key><integer>{SECONDS}</integer>
  <key>ProcessType</key><string>Background</string>
</dict>
</plist>
"#, xml(&program.to_string_lossy()))
}

#[cfg(target_os = "macos")]
mod system {
    use super::*;
    use std::os::unix::fs::MetadataExt;
    use std::path::PathBuf;

    fn place() -> Result<(PathBuf, String)> {
        let dirs = directories::BaseDirs::new().context("no home folder")?;
        let user = std::fs::metadata(dirs.home_dir())?.uid();
        Ok((dirs.home_dir().join("Library/LaunchAgents").join(format!("{LABEL}.plist")), format!("gui/{user}")))
    }

    pub fn register(program: &Path) -> Result<()> {
        let (file, domain) = place()?;
        let _ = tool("/bin/launchctl", &["bootout", &format!("{domain}/{LABEL}")]);
        write_bytes_atomic(&file, launchd_plist(program).as_bytes())?;
        let mut result = Ok(String::new());
        // launchd can need a moment to forget the old job.
        for _ in 0..5 {
            result = tool("/bin/launchctl", &["bootstrap", &domain, &file.to_string_lossy()]);
            if result.is_ok() {
                return Ok(());
            }
            std::thread::sleep(std::time::Duration::from_millis(300));
        }
        let _ = std::fs::remove_file(&file);
        result.map(|_| ())
    }

    pub fn unregister() -> Result<()> {
        let (file, domain) = place()?;
        if file.exists() {
            std::fs::remove_file(&file)?;
        }
        if registered() {
            tool("/bin/launchctl", &["bootout", &format!("{domain}/{LABEL}")])?;
        }
        Ok(())
    }

    pub fn registered() -> bool {
        place().is_ok_and(|(_, domain)| tool("/bin/launchctl", &["print", &format!("{domain}/{LABEL}")]).is_ok())
    }
}

#[cfg(any(test, target_os = "linux"))]
fn systemd_units(program: &Path) -> (String, String) {
    // In a unit file, % and $ start a placeholder.
    let path = program.to_string_lossy().replace('\\', "\\\\").replace('"', "\\\"").replace('%', "%%").replace('$', "$$");
    (
        format!("[Unit]\nDescription=SellThat Companion price refresh\n\n[Service]\nType=oneshot\nNice=10\nExecStart=\"{path}\" refresh run\n"),
        format!("[Unit]\nDescription=SellThat Companion price refresh\n\n[Timer]\nOnStartupSec=120\nOnUnitActiveSec={SECONDS}\n\n[Install]\nWantedBy=timers.target\n"),
    )
}

#[cfg(target_os = "linux")]
mod system {
    use super::*;

    const TIMER: &str = "sellthat-companion.timer";

    fn folder() -> Result<std::path::PathBuf> {
        Ok(directories::BaseDirs::new().context("no home folder")?.config_dir().join("systemd/user"))
    }

    pub fn register(program: &Path) -> Result<()> {
        tool("systemctl", &["--user", "show-environment"])
            .context("This computer has no systemd user timers. Use the command sellthat-companion watch")?;
        let dir = folder()?;
        let (service, timer) = systemd_units(program);
        write_bytes_atomic(&dir.join("sellthat-companion.service"), service.as_bytes())?;
        write_bytes_atomic(&dir.join(TIMER), timer.as_bytes())?;
        tool("systemctl", &["--user", "daemon-reload"])?;
        tool("systemctl", &["--user", "enable", "--now", TIMER]).map(|_| ())
    }

    pub fn unregister() -> Result<()> {
        let dir = folder()?;
        if !dir.join(TIMER).exists() {
            return Ok(());
        }
        let stopped = tool("systemctl", &["--user", "disable", "--now", TIMER]);
        for name in ["sellthat-companion.service", TIMER] {
            let _ = std::fs::remove_file(dir.join(name));
        }
        let _ = tool("systemctl", &["--user", "daemon-reload"]);
        stopped.map(|_| ())
    }

    pub fn registered() -> bool {
        tool("systemctl", &["--user", "is-active", TIMER]).is_ok()
    }
}

/// `first` is hh:mm:ss of the first start. It spreads the checks of different players.
#[cfg(any(test, windows))]
fn windows_task(program: &Path, first: &str) -> String {
    format!(r#"<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Refreshes auction prices for SellThat when they are due.</Description></RegistrationInfo>
  <Triggers><TimeTrigger><Repetition><Interval>PT10M</Interval></Repetition><StartBoundary>2026-01-01T{first}</StartBoundary></TimeTrigger></Triggers>
  <Principals><Principal id="Author"><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT1H</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Author"><Exec><Command>{}</Command><Arguments>refresh run</Arguments></Exec></Actions>
</Task>
"#, xml(&program.to_string_lossy()))
}

#[cfg(windows)]
mod system {
    use super::*;

    const NAME: &str = "SellThat Companion Refresh";

    pub fn register(program: &Path) -> Result<()> {
        let now = crate::model::now_unix();
        let text = windows_task(program, &format!("00:{:02}:{:02}", now / 60 % 10, now % 60));
        let bytes: Vec<u8> = std::iter::once(0xFEFF).chain(text.encode_utf16()).flat_map(u16::to_le_bytes).collect();
        let file = std::env::temp_dir().join(format!("sellthat-refresh-{}.xml", std::process::id()));
        write_bytes_atomic(&file, &bytes)?;
        let result = tool("schtasks.exe", &["/Create", "/F", "/TN", NAME, "/XML", &file.to_string_lossy()]);
        let _ = std::fs::remove_file(&file);
        result.map(|_| ())
    }

    pub fn unregister() -> Result<()> {
        if registered() {
            tool("schtasks.exe", &["/Delete", "/F", "/TN", NAME])?;
        }
        Ok(())
    }

    pub fn registered() -> bool {
        tool("schtasks.exe", &["/Query", "/TN", NAME]).is_ok()
    }
}

pub use system::{register, registered, unregister};

#[cfg(test)]
mod tests {
    use super::*;

    const PATH: &str = "/Users/Zoë & Co/a \"b\" 100% $HOME/<x>/companion";

    #[test]
    fn job_files_keep_unusual_paths() {
        let in_xml = "<string>/Users/Zoë &amp; Co/a &quot;b&quot; 100% $HOME/&lt;x&gt;/companion</string><string>refresh</string><string>run</string>";
        assert!(launchd_plist(Path::new(PATH)).contains(in_xml));
        let task = windows_task(Path::new(PATH), "00:03:07");
        assert!(task.contains("<Command>/Users/Zoë &amp; Co/a &quot;b&quot; 100% $HOME/&lt;x&gt;/companion</Command><Arguments>refresh run</Arguments>"));
        assert!(task.contains("2026-01-01T00:03:07") && task.contains("LeastPrivilege"));
        let (service, timer) = systemd_units(Path::new(PATH));
        assert!(service.contains(r#"ExecStart="/Users/Zoë & Co/a \"b\" 100%% $$HOME/<x>/companion" refresh run"#), "{service}");
        assert!(timer.contains("OnUnitActiveSec=600"));
    }
}
