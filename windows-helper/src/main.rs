#![windows_subsystem = "windows"]
// Stop windows from showing cmd window when launching.
// NOTE: that through the way how lua launches this a cmd window will stil be shown

use std::io::{Read, Seek};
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

const MAX_LOG_LENGTH: usize = 5000;
fn log(level: &str, msg: &str) -> Result<()> {
    let log_file_path = env::current_exe()?
        .parent()
        .context("Failed to get parent of path of exe")?
        .join("WindowsHelper.log");

    let mut log_file = OpenOptions::new()
        .create(true)
        .append(true)
        .read(true)
        .open(log_file_path)?;

    let time_stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f32();

    // Append to log
    writeln!(log_file, "[{}] {}: {}", time_stamp, level, msg)?;

    // Shorten log if necessary
    let mut read_log = String::new();
    log_file.seek(io::SeekFrom::Start(0))?;
    log_file.read_to_string(&mut read_log)?;

    if read_log.len() > MAX_LOG_LENGTH {
        // clear file
        log_file.set_len(0)?;

        // keep a quarter of the limit
        let shortened_log = match read_log.char_indices().nth_back(MAX_LOG_LENGTH / 4 - 1) {
            Some((idx, _)) => &read_log[idx..],
            None => &read_log,
        };
        log_file.seek(io::SeekFrom::Start(0))?;
        write!(log_file, "{}", shortened_log)?;
    }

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
