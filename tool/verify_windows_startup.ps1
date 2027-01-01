param(
  [string]$Executable = 'build/windows/x64/runner/Release/startup_app.exe'
)

$ErrorActionPreference = 'Stop'
$appProcess = $null
$stderrPath = $null

function Write-AanganAnnotation([string]$Level, [string]$Title, [string]$Message) {
  $escaped = $Message.Replace('%', '%25').Replace([string][char]13, '%0D').Replace([string][char]10, '%0A')
  Write-Output "::$Level title=$($Title)::$escaped"
}

try {
  $applicationPath = (Resolve-Path -LiteralPath $Executable).Path
  $diagnosticDirectory = Join-Path ([IO.Path]::GetTempPath()) ('aangan-startup-' + [guid]::NewGuid().ToString('N'))
  [IO.Directory]::CreateDirectory($diagnosticDirectory) | Out-Null
  $stderrPath = Join-Path $diagnosticDirectory 'stderr.log'
  $stdoutPath = Join-Path $diagnosticDirectory 'stdout.log'
  $appProcess = Start-Process -FilePath $applicationPath -WorkingDirectory (Split-Path $applicationPath) -RedirectStandardError $stderrPath -RedirectStandardOutput $stdoutPath -PassThru
  $deadline = [DateTime]::UtcNow.AddSeconds(60)
  do {
    Start-Sleep -Milliseconds 400
    $appProcess.Refresh()
    if ($appProcess.HasExited) {
      throw "Compiled app exited during startup with code $($appProcess.ExitCode)."
    }
  } while ($appProcess.MainWindowHandle -eq [IntPtr]::Zero -and [DateTime]::UtcNow -lt $deadline)

  if ($appProcess.MainWindowHandle -eq [IntPtr]::Zero) {
    throw 'Compiled app did not expose its main window within 60 seconds.'
  }
  if ($appProcess.MainWindowTitle -ne 'Aangan Business') {
    throw "Unexpected application window title: $($appProcess.MainWindowTitle)"
  }
  Start-Sleep -Seconds 2
  $appProcess.Refresh()
  if ($appProcess.HasExited -or $appProcess.MainWindowHandle -eq [IntPtr]::Zero) {
    throw 'Compiled app window closed immediately after startup.'
  }
  Write-AanganAnnotation 'notice' 'Aangan compiled startup' 'Release application opened its expected window and remained running.'
} catch {
  $failureMessage = $_.Exception.Message
  if ($stderrPath -and (Test-Path -LiteralPath $stderrPath)) {
    $failureMessage += [Environment]::NewLine + ((Get-Content -LiteralPath $stderrPath -Tail 12) -join [Environment]::NewLine)
  }
  Write-AanganAnnotation 'error' 'Aangan compiled startup failed' $failureMessage
  exit 1
} finally {
  if ($null -ne $appProcess) {
    $appProcess.Refresh()
    if (-not $appProcess.HasExited) {
      $appProcess.CloseMainWindow() | Out-Null
      if (-not $appProcess.WaitForExit(10000)) {
        Stop-Process -Id $appProcess.Id -Force
      }
    }
  }
}
