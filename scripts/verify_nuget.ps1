$ErrorActionPreference = 'Stop'

$nuget = Get-Command 'nuget.exe' `
  -CommandType Application `
  -ErrorAction SilentlyContinue |
  Select-Object -First 1

if (-not $nuget) {
  throw 'NuGet CLI was not found on PATH. Windows builds that include flutter_inappwebview require nuget.exe. Install it from https://learn.microsoft.com/nuget/install-nuget-client-tools and add its directory to PATH before running a Windows build.'
}

$helpOutput = @(& $nuget.Source help 2>&1)
if ($LASTEXITCODE -ne 0) {
  throw "NuGet CLI validation failed: $($nuget.Source)"
}

$versionLine = $helpOutput | Select-Object -First 1
Write-Host "NuGet CLI ready: $versionLine ($($nuget.Source))"

# Cached CMakeCache.txt from an earlier CI run can pin an older hostedtoolcache
# nuget.exe path that no longer exists after NuGet/setup-nuget upgrades.
$cmakeCachePath = 'build/windows/x64/CMakeCache.txt'
if (Test-Path $cmakeCachePath) {
  $staleNuget = Select-String -Path $cmakeCachePath -Pattern '=([^\r\n]*nuget\.exe)$' -CaseSensitive:$false |
    ForEach-Object { $_.Matches[0].Groups[1].Value.Trim() } |
    Where-Object { $_ -and -not (Test-Path $_) } |
    Select-Object -First 1
  if ($staleNuget) {
    Write-Host "Stale CMake NuGet path detected ($staleNuget); clearing CMake cache for clean reconfigure..."
    Remove-Item -Force $cmakeCachePath
    if (Test-Path 'build/windows/x64/CMakeFiles') {
      Remove-Item -Recurse -Force 'build/windows/x64/CMakeFiles'
    }
  }
}
