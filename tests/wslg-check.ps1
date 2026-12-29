param(
  [Parameter(Mandatory)][string]$Distro,
  [Parameter(Mandatory)][string]$Executable
)
$ErrorActionPreference = 'Stop'
if (!('FireLinuxWindowObserver' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class FireLinuxWindowObserver {
  delegate bool Visitor(IntPtr hwnd, IntPtr context);
  [DllImport("user32.dll")] static extern bool EnumWindows(Visitor callback, IntPtr context);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd, StringBuilder s, int n);
  public static int Count(string caption) {
    int total = 0;
    var buffer = new StringBuilder(512);
    if (!EnumWindows(delegate(IntPtr h, IntPtr context) {
      if (IsWindowVisible(h) && GetClassName(h,buffer,512)>0 && buffer.ToString()=="RAIL_WINDOW" &&
          GetWindowText(h,buffer,512)>0 && buffer.ToString().Contains(caption)) total++;
      return true;
    }, IntPtr.Zero)) throw new InvalidOperationException("EnumWindows failed");
    return total;
  }
}
'@
}
$title = 'FireLinux-' + [guid]::NewGuid().ToString('N')
$proc = New-Object Diagnostics.Process
$proc.StartInfo.FileName = 'wsl.exe'
if ($Distro -match '[\s"]') { throw 'WSLg observation requires a distribution name without spaces or quotes' }
$proc.StartInfo.Arguments = "-d $Distro --exec env FIRELINUX_BACKEND=wayland timeout 75 `"$Executable`" --observe $title"
$proc.StartInfo.UseShellExecute = $false
$proc.StartInfo.RedirectStandardInput = $true
$proc.StartInfo.RedirectStandardOutput = $true
$proc.StartInfo.RedirectStandardError = $true
$proc.StartInfo.CreateNoWindow = $true
$started = $false
try {
  $started = $proc.Start()
  if (!$started) { throw 'WSLg launch failed' }
  $errors = $proc.StandardError.ReadToEndAsync()
  foreach ($stage in 'shown','hidden','reshown','closed','cycled','freed') {
    $read = $proc.StandardOutput.ReadLineAsync()
    if (!$read.Wait(15000)) { throw "WSLg timeout waiting for $stage" }
    if ($read.Result -ne "stage $stage") { throw "WSLg expected $stage, received '$($read.Result)'" }
    $expected = [int]($stage -in 'shown','reshown','cycled')
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
      $actual = [FireLinuxWindowObserver]::Count($title)
      if ($actual -eq $expected) { break }
      Start-Sleep -Milliseconds 80
    } while ($timer.ElapsedMilliseconds -lt 8000)
    if ($actual -ne $expected) { throw "WSLg $stage expected $expected visible windows, found $actual" }
    Write-Output "WSLg $stage visible=$actual"
    $proc.StandardInput.WriteLine('continue')
  }
  if (!$proc.WaitForExit(5000) -or $proc.ExitCode -ne 0) { throw 'WSLg client did not exit cleanly' }
} finally {
  if ($started -and !$proc.HasExited) {
    $proc.StandardInput.Close()
    if (!$proc.WaitForExit(3000)) { $proc.Kill() }
  }
  if ($errors -and $errors.Wait(2000) -and $errors.Result) { Write-Output $errors.Result }
  $proc.Dispose()
}
