param(
  [string]$Executable = 'build/windows/x64/runner/Release/startup_app.exe'
)

$ErrorActionPreference = 'Stop'
$appProcess = $null
$stderrPath = $null
$screenReaderBefore = $null
$listenerStarted = $false

function Write-AanganAnnotation([string]$Level, [string]$Title, [string]$Message) {
  $escaped = $Message.Replace('%', '%25').Replace([string][char]13, '%0D').Replace([string][char]10, '%0A')
  Write-Output "::$Level title=$($Title)::$escaped"
}

try {
  Add-Type -AssemblyName UIAutomationClient
  Add-Type -AssemblyName UIAutomationTypes
  Add-Type -AssemblyName WindowsBase
  Add-Type -ReferencedAssemblies @(
    'System.dll',
    [System.Windows.Automation.AutomationElement].Assembly.Location,
    [System.Windows.Automation.ControlType].Assembly.Location,
    [System.Windows.Rect].Assembly.Location
  ) -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class AanganAccessibilityClient {
  private static readonly System.Windows.Automation.AutomationFocusChangedEventHandler FocusListener =
    delegate(object sender, System.Windows.Automation.AutomationFocusChangedEventArgs args) {};
  public static void StartListening() {
    System.Windows.Automation.Automation.AddAutomationFocusChangedEventHandler(FocusListener);
  }
  public static void StopListening() {
    System.Windows.Automation.Automation.RemoveAutomationFocusChangedEventHandler(FocusListener);
  }
  [DllImport("UIAutomationCore.dll")]
  public static extern bool UiaClientsAreListening();
  [DllImport("user32.dll")]
  public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", SetLastError = true)]
  private static extern bool GetParameters(uint action, uint parameter, ref bool value, uint flags);
  [DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", SetLastError = true)]
  private static extern bool SetParameters(uint action, uint parameter, IntPtr value, uint flags);
  public static bool ReadScreenReader() {
    bool active = false;
    if (!GetParameters(0x0046, 0, ref active, 0)) throw new System.ComponentModel.Win32Exception();
    return active;
  }
  public static void WriteScreenReader(bool active) {
    if (!SetParameters(0x0047, active ? 1U : 0U, IntPtr.Zero, 0)) throw new System.ComponentModel.Win32Exception();
  }
  public static int ChildCount(object client) {
    try {
      return Convert.ToInt32(client.GetType().InvokeMember("accChildCount",
        System.Reflection.BindingFlags.GetProperty, null, client, null));
    } catch { return -1; }
  }
  [DllImport("oleacc.dll")]
  private static extern int AccessibleObjectFromWindow(
    IntPtr window, uint objectId, ref Guid interfaceId,
    [MarshalAs(UnmanagedType.Interface)] out object client);
  public static object GetClientObject(IntPtr window) {
    Guid interfaceId = new Guid("618736e0-3c3d-11cf-810c-00aa00389b71");
    object client;
    int result = AccessibleObjectFromWindow(window, 0xFFFFFFFC, ref interfaceId, out client);
    if (result < 0) Marshal.ThrowExceptionForHR(result);
    return client;
  }
}
'@
  [AanganAccessibilityClient]::SetProcessDPIAware() | Out-Null
  [AanganAccessibilityClient]::StartListening()
  $listenerStarted = $true
  Write-AanganAnnotation 'notice' 'Aangan accessibility listener' ([AanganAccessibilityClient]::UiaClientsAreListening().ToString())
  $screenReaderBefore = [AanganAccessibilityClient]::ReadScreenReader()
  [AanganAccessibilityClient]::WriteScreenReader($true)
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
  $window = [System.Windows.Automation.AutomationElement]::FromHandle($appProcess.MainWindowHandle)
  if ($appProcess.MainWindowTitle -ne 'Aangan Business') {
    throw "Unexpected application window title: $($appProcess.MainWindowTitle)"
  }
  $accessibilityClients = New-Object 'System.Collections.Generic.List[object]'
  $accessibilityClients.Add([AanganAccessibilityClient]::GetClientObject($appProcess.MainWindowHandle))
  $treeDeadline = [DateTime]::UtcNow.AddSeconds(20)
  do {
    $controls = $window.FindAll(
      [System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition
    )
    foreach ($control in $controls) {
      if ($control.Current.NativeWindowHandle -ne 0) {
        $accessibilityClients.Add([AanganAccessibilityClient]::GetClientObject(
          [IntPtr]$control.Current.NativeWindowHandle
        ))
      }
    }
    if ($controls.Count -gt 1) { break }
    Start-Sleep -Milliseconds 500
  } while ([DateTime]::UtcNow -lt $treeDeadline)
  $names = @(
    foreach ($control in $controls) {
      try {
        if ($control.Current.Name) {
          "$($control.Current.ControlType.ProgrammaticName) | $($control.Current.Name)"
        }
      } catch {
        # A control may disappear during the startup transition.
      }
    }
  )
  $legacyCounts = @($accessibilityClients | ForEach-Object { [AanganAccessibilityClient]::ChildCount($_) })
  Write-AanganAnnotation 'notice' 'Aangan native accessibility' ($legacyCounts -join ',')
  try {
    Add-Type -AssemblyName System.Drawing
    $rectangle = $window.Current.BoundingRectangle
    $bitmap = [Drawing.Bitmap]::new([int]$rectangle.Width, [int]$rectangle.Height)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen([int]$rectangle.Left, [int]$rectangle.Top, 0, 0, $bitmap.Size)
    $stream = [IO.MemoryStream]::new()
    $encoder = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg' | Select-Object -First 1
    $parameters = [Drawing.Imaging.EncoderParameters]::new(1)
    $parameters.Param[0] = [Drawing.Imaging.EncoderParameter]::new([Drawing.Imaging.Encoder]::Quality, [long]35)
    $bitmap.Save($stream, $encoder, $parameters)
    $encoded = [Convert]::ToBase64String($stream.ToArray())
    for ($offset = 0; $offset -lt $encoded.Length; $offset += 20000) {
      $part = [int]($offset / 20000)
      Write-AanganAnnotation 'notice' "Aangan startup screenshot $part" $encoded.Substring($offset, [Math]::Min(20000, $encoded.Length - $offset))
    }
    $parameters.Dispose()
    $stream.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
  } catch {
    Write-AanganAnnotation 'warning' 'Aangan startup screenshot unavailable' $_.Exception.Message
  }
  $summary = ($names | Select-Object -Unique -First 60) -join [Environment]::NewLine
  Write-AanganAnnotation 'notice' 'Aangan startup controls' $summary
  Write-AanganAnnotation 'notice' 'Aangan compiled startup' "Main window opened; accessible descendants: $($controls.Count)."
} catch {
  $failureMessage = $_.Exception.Message
  if ($stderrPath -and (Test-Path -LiteralPath $stderrPath)) {
    $failureMessage += [Environment]::NewLine + ((Get-Content -LiteralPath $stderrPath -Tail 12) -join [Environment]::NewLine)
  }
  Write-AanganAnnotation 'error' 'Aangan compiled startup failed' $failureMessage
  exit 1
} finally {
  if ($listenerStarted) { [AanganAccessibilityClient]::StopListening() }
  if ($null -ne $screenReaderBefore) {
    [AanganAccessibilityClient]::WriteScreenReader($screenReaderBefore)
    if ([AanganAccessibilityClient]::ReadScreenReader() -ne $screenReaderBefore) {
      Write-AanganAnnotation 'error' 'Aangan accessibility cleanup failed' 'The original screen-reader flag was not restored.'
      exit 1
    }
  }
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
