#![windows_subsystem = "windows"]
// Stop windows from showing cmd window when launching.
// NOTE: that through the way the lua launches this there a cmd window will stil be opened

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

fn split_whitespace_quoted(input: &str) -> Result<Vec<String>> {
    let mut args = Vec::new();
    let mut arg = String::new();
    let mut in_quotes = false;

    for ch in input.chars() {
        if ch == ' ' && !in_quotes && !arg.is_empty() {
            args.push(arg);
            arg = String::new();
        } else if ch == '"' {
            in_quotes = !in_quotes;
        } else {
            arg.push(ch);
        }
    }
    if !arg.is_empty() {
        args.push(arg);
    }

    if in_quotes {
        bail!("input contains unclosed quotes!")
    }

    Ok(args)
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

        let arguments = split_whitespace_quoted(&line)?;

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
