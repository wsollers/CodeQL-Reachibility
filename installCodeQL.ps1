# installCodeQL.ps1
# Downloads and installs the most current versions of CodeQL CLI and queries if not already present

[CmdletBinding()]
param(
    [Parameter()]
    [string]$InstallPath = (Join-Path $PSScriptRoot "codeql-home"),
    
    [Parameter()]
    [switch]$Force
)

$ErrorActionPreference = "Stop"

function Get-LatestGitHubRelease {
    param(
        [Parameter(Mandatory)]
        [string]$Owner,
        
        [Parameter(Mandatory)]
        [string]$Repo
    )
    
    $apiUrl = "https://api.github.com/repos/$Owner/$Repo/releases/latest"
    
    try {
        $release = Invoke-RestMethod -Uri $apiUrl -Headers @{
            "Accept" = "application/vnd.github.v3+json"
            "User-Agent" = "PowerShell-CodeQL-Installer"
        }
        return $release
    }
    catch {
        Write-Error "Failed to get latest release from $Owner/$Repo : $_"
        throw
    }
}

function Get-CodeQLAssetUrl {
    param(
        [Parameter(Mandatory)]
        [object]$Release
    )
    
    # Determine OS-specific asset name
    $osType = if ($IsWindows -or $env:OS -match "Windows") {
        "win64"
    } elseif ($IsMacOS) {
        "osx64"
    } else {
        "linux64"
    }
    
    $assetName = "codeql-bundle-$osType.tar.gz"
    
    $asset = $Release.assets | Where-Object { $_.name -eq $assetName }
    
    if (-not $asset) {
        # Try alternative naming patterns
        $asset = $Release.assets | Where-Object { $_.name -match "codeql.*$osType.*\.(zip|tar\.gz)$" } | Select-Object -First 1
    }
    
    if (-not $asset) {
        Write-Error "Could not find CodeQL asset for $osType in release $($Release.tag_name)"
        throw "Asset not found"
    }
    
    return @{
        Url = $asset.browser_download_url
        Name = $asset.name
    }
}

function Install-CodeQL {
    param(
        [Parameter(Mandatory)]
        [string]$InstallPath,
        
        [Parameter()]
        [switch]$Force
    )
    
    $codeqlPath = Join-Path $InstallPath "codeql"
    $codeqlExe = if ($IsWindows -or $env:OS -match "Windows") {
        Join-Path $codeqlPath "codeql.exe"
    } else {
        Join-Path $codeqlPath "codeql"
    }
    
    # Check if CodeQL is already installed
    if ((Test-Path $codeqlExe) -and -not $Force) {
        Write-Host "CodeQL CLI is already installed at: $codeqlPath" -ForegroundColor Green
        
        # Get installed version
        try {
            $installedVersion = & $codeqlExe version --format=terse -ErrorAction SilentlyContinue
            if ($installedVersion) {
                Write-Host "Installed version: $installedVersion" -ForegroundColor Cyan
            }
        }
        catch {
            Write-Warning "Could not determine installed version"
        }
        
        return $codeqlPath
    }
    
    Write-Host "Getting latest CodeQL release information..." -ForegroundColor Yellow
    $release = Get-LatestGitHubRelease -Owner "github" -Repo "codeql-action"
    $releaseVersion = $release.tag_name
    Write-Host "Latest release: $releaseVersion" -ForegroundColor Cyan
    
    $assetInfo = Get-CodeQLAssetUrl -Release $release
    $downloadUrl = $assetInfo.Url
    $assetName = $assetInfo.Name
    
    Write-Host "Downloading CodeQL bundle: $assetName" -ForegroundColor Yellow
    
    # Create install directory if it doesn't exist
    if (-not (Test-Path $InstallPath)) {
        New-Item -ItemType Directory -Path $InstallPath -Force | Out-Null
    }
    
    $downloadPath = Join-Path $InstallPath $assetName
    
    try {
        # Download the asset
        $savedProgressPreference = $global:ProgressPreference
        try {
            $global:ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $downloadUrl -OutFile $downloadPath -UseBasicParsing
        }
        finally {
            $global:ProgressPreference = $savedProgressPreference
        }
        
        Write-Host "Download complete. Extracting..." -ForegroundColor Yellow
        
        # Remove existing codeql directory if Force is specified
        if ($Force -and (Test-Path $codeqlPath)) {
            Remove-Item -Path $codeqlPath -Recurse -Force
        }
        
        # Extract the archive
        if ($assetName -match "\.tar\.gz$") {
            # Use tar for .tar.gz files
            Push-Location $InstallPath
            try {
                tar -xzf $assetName
            }
            finally {
                Pop-Location
            }
        }
        elseif ($assetName -match "\.zip$") {
            Expand-Archive -Path $downloadPath -DestinationPath $InstallPath -Force
        }
        else {
            Write-Error "Unsupported archive format: $assetName"
            throw "Unsupported format"
        }
        
        # Clean up downloaded archive
        Remove-Item -Path $downloadPath -Force
        
        Write-Host "CodeQL CLI installed successfully at: $codeqlPath" -ForegroundColor Green
        
        # Verify installation
        if (Test-Path $codeqlExe) {
            try {
                $installedVersion = & $codeqlExe version --format=terse -ErrorAction SilentlyContinue
                if ($installedVersion) {
                    Write-Host "Installed version: $installedVersion" -ForegroundColor Cyan
                }
            }
            catch {
                Write-Warning "Could not determine installed version"
            }
        }
        
        return $codeqlPath
    }
    catch {
        Write-Error "Failed to install CodeQL: $_"
        
        # Clean up on failure
        if (Test-Path $downloadPath) {
            Remove-Item -Path $downloadPath -Force -ErrorAction SilentlyContinue
        }
        
        throw
    }
}

function Install-CodeQLQueries {
    param(
        [Parameter(Mandatory)]
        [string]$InstallPath,
        
        [Parameter()]
        [switch]$Force
    )
    
    $queriesPath = Join-Path $InstallPath "codeql-queries"
    
    # Check if queries are already installed
    if ((Test-Path $queriesPath) -and -not $Force) {
        Write-Host "CodeQL queries are already installed at: $queriesPath" -ForegroundColor Green
        return $queriesPath
    }
    
    Write-Host "Getting latest CodeQL queries release information..." -ForegroundColor Yellow
    $release = Get-LatestGitHubRelease -Owner "github" -Repo "codeql"
    $releaseVersion = $release.tag_name
    Write-Host "Latest queries release: $releaseVersion" -ForegroundColor Cyan
    
    # Find the source code zip asset or use tarball URL
    $downloadUrl = $release.zipball_url
    
    Write-Host "Downloading CodeQL queries..." -ForegroundColor Yellow
    
    # Create install directory if it doesn't exist
    if (-not (Test-Path $InstallPath)) {
        New-Item -ItemType Directory -Path $InstallPath -Force | Out-Null
    }
    
    $downloadPath = Join-Path $InstallPath "codeql-queries.zip"
    
    try {
        # Download the queries
        $savedProgressPreference = $global:ProgressPreference
        try {
            $global:ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $downloadUrl -OutFile $downloadPath -UseBasicParsing -Headers @{
                "Accept" = "application/vnd.github.v3+json"
                "User-Agent" = "PowerShell-CodeQL-Installer"
            }
        }
        finally {
            $global:ProgressPreference = $savedProgressPreference
        }
        
        Write-Host "Download complete. Extracting..." -ForegroundColor Yellow
        
        # Remove existing queries directory if Force is specified
        if ($Force -and (Test-Path $queriesPath)) {
            Remove-Item -Path $queriesPath -Recurse -Force
        }
        
        # Create temp extraction directory
        $tempExtractPath = Join-Path $InstallPath "codeql-queries-temp"
        if (Test-Path $tempExtractPath) {
            Remove-Item -Path $tempExtractPath -Recurse -Force
        }
        
        # Extract the archive
        Expand-Archive -Path $downloadPath -DestinationPath $tempExtractPath -Force
        
        # The extracted folder has a name like "github-codeql-<hash>"
        # Rename it to codeql-queries
        $extractedFolder = Get-ChildItem -Path $tempExtractPath -Directory | Select-Object -First 1
        
        if ($extractedFolder) {
            if (Test-Path $queriesPath) {
                Remove-Item -Path $queriesPath -Recurse -Force
            }
            Move-Item -Path $extractedFolder.FullName -Destination $queriesPath
            Remove-Item -Path $tempExtractPath -Recurse -Force -ErrorAction SilentlyContinue
        }
        else {
            # If no subfolder, just rename the temp directory
            Rename-Item -Path $tempExtractPath -NewName "codeql-queries"
        }
        
        # Clean up downloaded archive
        Remove-Item -Path $downloadPath -Force
        
        Write-Host "CodeQL queries installed successfully at: $queriesPath" -ForegroundColor Green
        
        return $queriesPath
    }
    catch {
        Write-Error "Failed to install CodeQL queries: $_"
        
        # Clean up on failure
        if (Test-Path $downloadPath) {
            Remove-Item -Path $downloadPath -Force -ErrorAction SilentlyContinue
        }
        
        throw
    }
}

# Main execution
Write-Host "============================================" -ForegroundColor Magenta
Write-Host "CodeQL Installation Script" -ForegroundColor Magenta
Write-Host "============================================" -ForegroundColor Magenta
Write-Host ""

Write-Host "Install path: $InstallPath" -ForegroundColor Cyan
Write-Host ""

try {
    # Install CodeQL CLI
    $codeqlPath = Install-CodeQL -InstallPath $InstallPath -Force:$Force
    Write-Host ""
    
    # Install CodeQL Queries
    $queriesPath = Install-CodeQLQueries -InstallPath $InstallPath -Force:$Force
    Write-Host ""
    
    # Summary
    Write-Host "============================================" -ForegroundColor Magenta
    Write-Host "Installation Summary" -ForegroundColor Magenta
    Write-Host "============================================" -ForegroundColor Magenta
    Write-Host "CodeQL CLI: $codeqlPath" -ForegroundColor Green
    Write-Host "CodeQL Queries: $queriesPath" -ForegroundColor Green
    Write-Host ""
    
    # Add to PATH suggestion
    $codeqlExePath = if ($IsWindows -or $env:OS -match "Windows") {
        Join-Path $codeqlPath "codeql.exe"
    } else {
        Join-Path $codeqlPath "codeql"
    }
    
    if (Test-Path $codeqlExePath) {
        Write-Host "To add CodeQL to your PATH for this session, run:" -ForegroundColor Yellow
        if ($IsWindows -or $env:OS -match "Windows") {
            Write-Host "`$env:PATH = `"$codeqlPath;`$env:PATH`"" -ForegroundColor White
        } else {
            Write-Host "`$env:PATH = `"${codeqlPath}:`$env:PATH`"" -ForegroundColor White
        }
    }
    
    Write-Host ""
    Write-Host "Installation complete!" -ForegroundColor Green
}
catch {
    Write-Error "Installation failed: $_"
    exit 1
}
