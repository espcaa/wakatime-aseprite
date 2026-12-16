# This helper is used to prevent aseprite from stalling on windows when wakatime-cli has to be called.
# It gets launched and passed the path to wakatime-cli.
# Then it starts listening for input on stdin, from which it gets fed arguments, with which it calls wakatime-cli.
#
# Through the helper a cmd window is only shown once when the helper is started
# and because it detaches from that cmd window, it can even be closed by the user!
#
# Also note that it logs to "WindowsHelper.log" in the extension folder.

$MaxLogLength = 5000
$LogFile = Join-Path $PSScriptRoot 'WindowsHelper.log'
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

Add-Type -Namespace Native -Name Kernel32 -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool FreeConsole();
'@
# Detach from the parent's console so closing that cmd window doesn't kill the helper.
[void][Native.Kernel32]::FreeConsole()

function Write-Log {
    # Write given message to the log file and shorten log if necessary
    param([string]$Level, [string]$Message)

    $ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0
    $tsText = $ts.ToString('0.000', [Globalization.CultureInfo]::InvariantCulture)
    $line = "[$tsText] ${Level}: $Message`n"
    [IO.File]::AppendAllText($LogFile, $line, $Utf8NoBom)

    # Shorten log if necessary: keep the last quarter of the limit
    $content = [IO.File]::ReadAllText($LogFile, $Utf8NoBom)
    if ($content.Length -gt $MaxLogLength) {
        $keep = [int]($MaxLogLength / 4)
        $shortened = $content.Substring($content.Length - $keep)
        [IO.File]::WriteAllText($LogFile, $shortened, $Utf8NoBom)
    }
}

function Split-WhitespaceQuoted {
    # Split arguments by spaces, whilst keeping quoted arguments together
    param([string]$InputText)

    $args_ = New-Object 'System.Collections.Generic.List[string]'
    $arg = New-Object System.Text.StringBuilder
    $inQuotes = $false

    foreach ($ch in $InputText.ToCharArray()) {
        if ($ch -eq ' ' -and -not $inQuotes) {
            if ($arg.Length -gt 0) {
                $args_.Add($arg.ToString())
                [void]$arg.Clear()
            }
        }
        elseif ($ch -eq '"') {
            $inQuotes = -not $inQuotes
        }
        else {
            [void]$arg.Append($ch)
        }
    }
    if ($arg.Length -gt 0) { $args_.Add($arg.ToString()) }

    if ($inQuotes) { throw 'input contains unclosed quotes!' }
    return ,$args_.ToArray()
}

function ConvertTo-QuotedArg {
    # Quote one argument for a Windows command line (needed for PS 5.1)
    param([string]$Arg)
    if ($Arg.Length -gt 0 -and $Arg -notmatch '[\s"]') { return $Arg }
    $escaped = $Arg -replace '(\\*)"', '$1$1\"'
    $escaped = $escaped -replace '(\\+)$', '$1$1'
    return '"' + $escaped + '"'
}

# ---- main ----

if ($args.Count -ne 1) {
    $msg = 'Wrong usage! windows-helper.ps1 /PATH/TO/WAKATIME-CLI'
    Write-Log 'ERROR' $msg
    throw $msg
}

$wakatimePath = $args[0]
if (-not (Test-Path -LiteralPath $wakatimePath -PathType Leaf)) {
    $msg = "Given path to wakatime-cli doesn't exist: $wakatimePath"
    Write-Log 'ERROR' $msg
    throw $msg
}
$wakatimePath = (Resolve-Path -LiteralPath $wakatimePath).Path

Write-Log 'INFO' 'Starting helper and listening to input.'
Write-Log 'INFO' "Using '$wakatimePath'"

$stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), $Utf8NoBom)

while ($null -ne ($line = $stdin.ReadLine())) {
    try {
        $callArgs = Split-WhitespaceQuoted $line
    }
    catch {
        Write-Log 'ERROR' "Failed to parse given arguments: $($_.Exception.Message)"
        continue
    }

    $proc = $null
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $wakatimePath
        $psi.Arguments = ($callArgs | ForEach-Object { ConvertTo-QuotedArg $_ }) -join ' '
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true # Stops it from showing a cmd window
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $Utf8NoBom
        $psi.StandardErrorEncoding = $Utf8NoBom

        $proc = [System.Diagnostics.Process]::Start($psi)

        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        $stdout = $outTask.Result
        $stderr = $errTask.Result

        if ($proc.ExitCode -eq 0) {
            Write-Log 'INFO' "wakatime-cli call result was successful: $stdout"
        }
        else {
            Write-Log 'ERROR' "wakatime-cli call result was an error`nstderr: $stderr`n`n stdout: $stdout"
        }
    } catch {
        Write-Log 'ERROR' "Unexpected error when calling wakatime-cli: $($_.Exception.Message)"
        continue
    } finally {
        if ($null -ne $proc) { $proc.Dispose() }
    }
}

Write-Log 'INFO' 'Quitting...'

# ---- end main ----
