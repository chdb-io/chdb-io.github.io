# Install libchdb on Windows x86_64: libchdb.dll, its import libraries and the C and C++ headers.
#
#   irm https://raw.githubusercontent.com/chdb-io/chdb-io.github.io/main/install_libchdb.ps1 | iex
#
# Environment:
#   INSTALL_VERSION   chdb-core release to install, e.g. v26.12.1 or v26.12.1-rc.1 (default: the latest
#                     release, or the newest release candidate if that one has no libchdb for Windows)
#   CHDB_INSTALL_DIR  where to install it (default: %LOCALAPPDATA%\Programs\chdb)
#
# The directory is added to the user's PATH, where Windows looks for DLLs. No administrator rights
# are needed. On Linux and macOS, use install_libchdb.sh.

& {
    $ErrorActionPreference = 'Stop'
    # The session that runs this can have it on. Like the line above, this only counts in here.
    Set-StrictMode -Off
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') {
        throw "libchdb.dll is built for x86_64 only, and this is a $env:PROCESSOR_ARCHITECTURE PowerShell."
    }
    # By its full path: the GNU tar of Git for Windows and MSYS2 takes the C: of a path for a host name.
    $tar = Join-Path ([Environment]::SystemDirectory) 'tar.exe'
    if (-not (Test-Path -LiteralPath $tar)) {
        throw "$tar is needed. It comes with Windows 10 version 1803 and later."
    }

    $asset = 'windows-x86_64-libchdb.tar.gz'
    $releases = 'https://github.com/chdb-io/chdb-core/releases'
    $base = if ($env:INSTALL_VERSION) { "$releases/download/$env:INSTALL_VERSION" } else { "$releases/latest/download" }
    $target = if ($env:CHDB_INSTALL_DIR) { $env:CHDB_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'Programs\chdb' }
    # A full path, because it goes into the PATH.
    $target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($target)

    $temp = Join-Path ([IO.Path]::GetTempPath()) ('libchdb-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp | Out-Null
    # Not Invoke-WebRequest: the one of Windows PowerShell takes the [ and ] of a path for a pattern.
    $web = New-Object Net.WebClient
    try {
        $archive = Join-Path $temp $asset
        try {
            Write-Host "Downloading $base/$asset"
            $web.DownloadFile("$base/$asset", $archive)
        } catch {
            $problem = "Could not download $base/$asset ($($_.Exception.GetBaseException().Message)). Older releases have no libchdb for Windows."
            if ($env:INSTALL_VERSION -or $problem -notmatch '\(404\)') { throw $problem }
            try {
                $candidates = Invoke-RestMethod 'https://api.github.com/repos/chdb-io/chdb-core/releases?per_page=30'
            } catch {
                throw $problem
            }
            $candidate = $candidates | Where-Object { $_.tag_name -like 'v*-rc.*' -and $_.assets.name -contains $asset } | Select-Object -First 1
            if (-not $candidate) { throw $problem }
            $base = "$releases/download/$($candidate.tag_name)"
            Write-Host "The latest release has no libchdb for Windows. Downloading $base/$asset"
            $web.DownloadFile("$base/$asset", $archive)
        }

        $sums = $web.DownloadString("$base/SHA256SUMS") -split '\r?\n'
        $line = $sums | Where-Object { ($_ -split '\s+', 2)[1] -eq $asset }
        if (-not $line) { throw "SHA256SUMS of this release does not list $asset." }
        $expected = ($line -split '\s+', 2)[0]
        $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
        if ($actual -ne $expected) { throw "The checksum of $asset is $actual, not $expected." }

        # tar.exe takes its arguments in the ANSI code page, where the name of a user may not exist, so it gets no paths.
        Push-Location -LiteralPath $temp
        try { & $tar -xzf $asset } finally { Pop-Location }
        if ($LASTEXITCODE -ne 0) { throw "tar.exe failed with $LASTEXITCODE." }

        New-Item -ItemType Directory -Force -Path $target | Out-Null
        # The DLL first: while a program uses it, this fails and leaves the other files as they were.
        foreach ($name in 'libchdb.dll', 'libchdb.dll.a', 'chdb.lib', 'chdb.h', 'chdb.hpp') {
            [IO.File]::Copy((Join-Path $temp $name), (Join-Path $target $name), $true)
        }
    } finally {
        $web.Dispose()
        Remove-Item -Recurse -Force -LiteralPath $temp
    }

    # Through the registry, because [Environment] would replace the variables in the PATH by their values.
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
    $userPath = "$($key.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))"
    if (($userPath -split ';') -notcontains $target) {
        $key.SetValue('Path', ("$($userPath.TrimEnd(';'));$target").TrimStart(';'), 'ExpandString')
        # Setting any variable tells the running programs, such as Explorer, to read the environment again.
        [Environment]::SetEnvironmentVariable('CHDB_INSTALL_NOTIFY', '1', 'User')
        [Environment]::SetEnvironmentVariable('CHDB_INSTALL_NOTIFY', [NullString]::Value, 'User')
        Write-Host "Added $target to your PATH; new terminals see it."
    }
    $key.Dispose()
    if (($env:Path -split ';') -notcontains $target) { $env:Path = "$env:Path;$target" }

    Write-Host "Installed libchdb.dll, chdb.lib (MSVC), libchdb.dll.a (MinGW), chdb.h and chdb.hpp in $target"
}
