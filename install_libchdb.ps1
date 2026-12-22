# Install libchdb on Windows x86_64: libchdb.dll, its import libraries and the C and C++ headers.
#
#   irm https://raw.githubusercontent.com/chdb-io/chdb-io.github.io/main/install_libchdb.ps1 | iex
#
# Environment:
#   INSTALL_VERSION   chdb-core release to install, e.g. v26.12.1 (default: the latest release)
#   CHDB_INSTALL_DIR  where to install it (default: %LOCALAPPDATA%\Programs\chdb)
#
# The directory is added to the user's PATH, where Windows looks for DLLs. No administrator rights
# are needed. On Linux and macOS, use install_libchdb.sh.

& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue' # Windows PowerShell downloads much slower with the bar
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
        throw "libchdb.dll is built for x86_64 only, and this is a $env:PROCESSOR_ARCHITECTURE PowerShell."
    }
    if (-not (Get-Command tar.exe -ErrorAction SilentlyContinue)) {
        throw 'tar.exe is needed. It comes with Windows 10 version 1803 and later.'
    }

    $asset = 'windows-x86_64-libchdb.tar.gz'
    $releases = 'https://github.com/chdb-io/chdb-core/releases'
    $base = if ($env:INSTALL_VERSION) { "$releases/download/$env:INSTALL_VERSION" } else { "$releases/latest/download" }
    $target = if ($env:CHDB_INSTALL_DIR) { $env:CHDB_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'Programs\chdb' }

    $temp = Join-Path ([IO.Path]::GetTempPath()) ('libchdb-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp | Out-Null
    try {
        Write-Host "Downloading $base/$asset"
        $archive = Join-Path $temp $asset
        try {
            Invoke-WebRequest -UseBasicParsing "$base/$asset" -OutFile $archive
        } catch {
            throw "Could not download $base/$asset ($($_.Exception.Message)). Older releases have no libchdb for Windows."
        }

        $sums = Join-Path $temp 'SHA256SUMS'
        Invoke-WebRequest -UseBasicParsing "$base/SHA256SUMS" -OutFile $sums
        $line = Get-Content $sums | Where-Object { ($_ -split '\s+', 2)[1] -eq $asset }
        if (-not $line) { throw "SHA256SUMS of this release does not list $asset." }
        $expected = ($line -split '\s+', 2)[0]
        $actual = (Get-FileHash $archive -Algorithm SHA256).Hash
        if ($actual -ne $expected) { throw "The checksum of $asset is $actual, not $expected." }

        New-Item -ItemType Directory -Force -Path $target | Out-Null
        tar.exe -xzf $archive -C $target
        if ($LASTEXITCODE -ne 0) { throw "tar.exe failed with $LASTEXITCODE. A program that uses $target\libchdb.dll keeps it from being replaced." }
    } finally {
        Remove-Item -Recurse -Force $temp
    }

    # Through the registry, because [Environment] would replace the variables in the PATH by their values.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    $userPath = "$($key.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))"
    if (($userPath -split ';') -notcontains $target) {
        $key.SetValue('Path', ("$($userPath.TrimEnd(';'));$target").TrimStart(';'), 'ExpandString')
        # Setting any variable tells the running programs, such as Explorer, to read the environment again.
        [Environment]::SetEnvironmentVariable('CHDB_INSTALL_NOTIFY', '1', 'User')
        [Environment]::SetEnvironmentVariable('CHDB_INSTALL_NOTIFY', $null, 'User')
        Write-Host "Added $target to your PATH; new terminals see it."
    }
    $key.Dispose()
    if (($env:Path -split ';') -notcontains $target) { $env:Path = "$env:Path;$target" }

    Write-Host "Installed libchdb.dll, chdb.lib (MSVC), libchdb.dll.a (MinGW), chdb.h and chdb.hpp in $target"
}
