#![windows_subsystem = "windows"] // Stop windows from launching a cmd when launching

use std::os::windows::process::CommandExt;
use std::{
    env,
    fs::OpenOptions,
    io::{self, BufRead, Write},
    path::PathBuf,
    process::Command,
    time::{SystemTime, UNIX_EPOCH},
};

use anyhow::{Context, Ok, Result, bail};

fn log(level: &str, msg: &str) -> Result<()> {
    let log_file_path = env::current_exe()?
        .parent()
        .context("Failed to get parent of path of exe")?
        .join("WindowsHelper.log");

    let mut log_file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(log_file_path)?;

    let time_stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f32();

    writeln!(log_file, "[{}] {}: {}", time_stamp, level, msg)?;

    Ok(())
}

const CREATE_NO_WINDOW: u32 = 0x08000000;

fn main() -> Result<()> {
    let arguments: Vec<String> = env::args().collect();
    if arguments.len() != 2 {
        let error_msg = "Wrong usage! windows-helper /PATH/TO/WAKATIME-CLI";
        log("ERROR", error_msg)?;
        bail!(error_msg)
    }

    let wakatime_path: PathBuf = PathBuf::from(arguments[1].clone());
    if !wakatime_path.exists() {
        let error_msg = format!(
            "Given path to wakatime-cli doesn't exist: {}",
            wakatime_path.display()
        );
        log("ERROR", &error_msg)?;
        bail!(error_msg)
    }

    log("INFO", "Starting helper and listening to input.")?;
    log("INFO", &format!("Using '{}'", wakatime_path.display()))?;

    let stdin = io::stdin();
    for line in stdin.lock().lines() {
        let line = line?;

        let arguments = line.split_whitespace();
        log(
            "INFO",
            &format!(
                "received these arguments: {:?}",
                arguments.clone().collect::<Vec<&str>>()
            ),
        )?;

        let call = Command::new(wakatime_path.clone())
            .args(arguments)
            .creation_flags(CREATE_NO_WINDOW)
            .output()?;

        let status = call.status;
        let out_stdout = String::from_utf8_lossy(&call.stdout);
        let out_stderr = String::from_utf8_lossy(&call.stderr);

        if status.success() {
            log(
                "INFO",
                &format!("wakatime-cli call result was successfull: {}", out_stdout),
            )?;
        } else {
            log(
                "ERROR",
                &format!(
                    "wakatime-cli call result was an error\nstderr: {}\n\n stdout: {}",
                    out_stderr, out_stdout
                ),
            )?;
        }
    }

    log("INFO", "Quitting...")?;
    Ok(())
}
