<# 
Install-NerdFontForGitBash.ps1
- Installs MesloLGS NF per-user (no admin).
- Tries multiple download methods (Invoke-WebRequest, BITS, curl.exe).
- Can install from a local file: -FontFilePath "C:\path\MesloLGS NF Regular.ttf"
- Configures Git Bash (mintty) font via %APPDATA%\mintty\config
- Also updates HKCU:\Console keys for bash consoles.
#>

param(
  [string]$FontName = "MesloLGS NF",
  [string]$FontDisplayName = "MesloLGS NF Regular",
  [string]$FontFileName = "MesloLGS NF Regular.ttf",
  [string]$FontFilePath, # Optional local TTF path if downloads are blocked
  [switch]$VerboseLog
)

# --- Helpers ---
function Write-Info($m){ Write-Host "[INFO] $m" -ForegroundColor Cyan }
function Write-Warn($m){ Write-Host "[WARN] $m" -ForegroundColor Yellow }
function Write-Err($m){ Write-Host "[ERR ] $m" -ForegroundColor Red }

# Force TLS 1.2 (helps on older Windows)
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

# Per-user Fonts directory (no admin required)
$UserFontsDir = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
New-Item -ItemType Directory -Path $UserFontsDir -Force -ErrorAction SilentlyContinue | Out-Null

$TargetFontPath = Join-Path $UserFontsDir $FontFileName
$HKCUFonts = "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"

# Candidate download URLs
$Urls = @(
  "https://github.com/ryanoasis/nerd-fonts/raw/master/patched-fonts/Meslo/L/Regular/complete/MesloLGS%20NF%20Regular.ttf",
  "https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/patched-fonts/Meslo/L/Regular/complete/MesloLGS%20NF%20Regular.ttf"
)

function Get-FontFromWeb([string[]]$CandidateUrls, [string]$OutPath){
  foreach($u in $CandidateUrls){
    try{
      Write-Info "Trying Invoke-WebRequest -> $u"
      Invoke-WebRequest -Uri $u -OutFile $OutPath -UseBasicParsing -TimeoutSec 60
      if(Test-Path $OutPath -PathType Leaf){ return $true }
    } catch {
      Write-Warn ("Invoke-WebRequest failed: " + $_.Exception.Message)
    }
    try{
      Write-Info "Trying BITS -> $u"
      Start-BitsTransfer -Source $u -Destination $OutPath -ErrorAction Stop
      if(Test-Path $OutPath -PathType Leaf){ return $true }
    } catch {
      Write-Warn ("BITS failed: " + $_.Exception.Message)
    }
    try{
      $curlCmd = Get-Command curl.exe -ErrorAction SilentlyContinue
      if ($null -ne $curlCmd) {
        Write-Info "Trying curl.exe -L -> $u"
        & $curlCmd.Source -L $u -o $OutPath 2>$null
        if(Test-Path $OutPath -PathType Leaf){ return $true }
      }
    } catch {
      Write-Warn ("curl.exe failed: " + $_.Exception.Message)
    }
  }
  return $false
}

function Install-FontPerUser([string]$SourcePath){
  if(-not (Test-Path $SourcePath)){ throw "Font source not found: $SourcePath" }
  Copy-Item $SourcePath $TargetFontPath -Force
  New-Item -Path $HKCUFonts -Force | Out-Null
  New-ItemProperty -Path $HKCUFonts -Name "$FontDisplayName (TrueType)" -Value $FontFileName -PropertyType String -Force | Out-Null
  Write-Info "Installed per-user font: $FontDisplayName"
}

function Update-MinttyFont(){
  $MinttyCfgDir = Join-Path $env:APPDATA "mintty"
  $MinttyCfg = Join-Path $MinttyCfgDir "config"
  New-Item -ItemType Directory -Path $MinttyCfgDir -Force | Out-Null
  if(Test-Path $MinttyCfg){
    $content = Get-Content $MinttyCfg -Raw
    $content = $content -replace "(?im)^\s*Font=.*$",""
    $content = $content -replace "(?im)^\s*FontHeight=.*$",""
  } else {
    $content = ""
  }
  $content = ($content.Trim() + "`nFont=$FontName`nFontHeight=12`n").Trim() + "`n"
  Set-Content -Path $MinttyCfg -Value $content -Encoding ASCII
  Write-Info "Updated %APPDATA%\mintty\config to use '$FontName'"
}

function Update-ConsoleFont(){
  $ConsoleRoot = "HKCU:\Console"
  if(Test-Path $ConsoleRoot){
    $targets = Get-ChildItem $ConsoleRoot | Where-Object { $_.Name -match "bash" }
    if(-not $targets){ $targets = @(Get-Item $ConsoleRoot) } # fallback
    foreach($t in $targets){
      try{
        New-ItemProperty -Path $t.PSPath -Name "FaceName" -Value $FontName -Force | Out-Null
        New-ItemProperty -Path $t.PSPath -Name "FontFamily" -PropertyType DWord -Value 48 -Force | Out-Null
        New-ItemProperty -Path $t.PSPath -Name "FontSize" -PropertyType DWord -Value 0x00100000 -Force | Out-Null # ~16pt
        Write-Info ("Set console font for: " + $t.PSChildName)
      } catch {
        Write-Warn ("Could not set console font on " + $t.PSChildName + ": " + $_.Exception.Message)
      }
    }
  }
}

# --- Main ---
try{
  $tempFont = Join-Path $env:TEMP ($FontFileName -replace " ","_")

  if([string]::IsNullOrWhiteSpace($FontFilePath)){
    Write-Info "No -FontFilePath provided; attempting online download…"
    $ok = Get-FontFromWeb -CandidateUrls $Urls -OutPath $tempFont
    if(-not $ok){
      Write-Warn "Online download failed. If you’re behind a proxy, manually download the TTF and rerun:"
      Write-Host "  .\Install-NerdFontForGitBash.ps1 -FontFilePath `"C:\path\to\$FontFileName`""
      throw "Download blocked or failed."
    }
    $FontFilePath = $tempFont
  } else {
    Write-Info ("Using local font file: " + $FontFilePath)
  }

  Install-FontPerUser -SourcePath $FontFilePath
  Update-MinttyFont
  Update-ConsoleFont

  Write-Host "`n✅ Done. Close and reopen Git Bash. In Git Bash → Options → Text, ensure the font shows as '$FontName'." -ForegroundColor Green
}
catch{
  Write-Err $_
  if($VerboseLog){ throw }
}
