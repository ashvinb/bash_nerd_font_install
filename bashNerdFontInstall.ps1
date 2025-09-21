<# 
Install-NerdFont-For-GitBash.ps1
- Installs MesloLGS NF per-user (no admin).
- Tries multiple download methods (Invoke-WebRequest, BITS, curl.exe).
- Supports offline install: -FontFilePath "C:\path\MesloLGS NF Regular.ttf"
- Configures Git for Windows "Git Bash" (mintty) fonts via:
   * %APPDATA%\mintty\config
   * $HOME\.minttyrc
- Also updates HKCU:\Console keys (if Git Bash is launched in a conhost window).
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

# Try to detect Git for Windows installation (best-effort)
function Get-GitForWindowsPath {
  $candidates = @()
  try {
    $uninst = Get-ChildItem "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall" -ErrorAction SilentlyContinue
    $wow = Get-ChildItem "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall" -ErrorAction SilentlyContinue
    $all = @($uninst + $wow)
    foreach($k in $all){
      try{
        $disp = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue)."DisplayName"
        $inst = (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue)."InstallLocation"
        if($disp -and $disp -match "Git" -and $inst -and (Test-Path $inst)){
          $candidates += $inst
        }
      } catch {}
    }
  } catch {}
  # Common defaults
  $candidates += @(
    "$env:ProgramFiles\Git",
    "${env:ProgramFiles(x86)}\Git",
    "C:\Program Files\Git",
    "C:\Program Files (x86)\Git"
  ) | Where-Object { Test-Path $_ }

  $uniq = $candidates | Select-Object -Unique
  if ($uniq) { return $uniq[0] }
  return $null
}

$GitRoot = Get-GitForWindowsPath
if ($GitRoot) {
  Write-Info "Detected Git for Windows at: $GitRoot"
} else {
  Write-Warn "Could not auto-detect Git for Windows install path (continuing anyway)."
}

# Candidate download URLs for the font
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

function Update-MinttyConfig([string]$ConfigPath){
  # Ensure dir exists
  $dir = Split-Path $ConfigPath -Parent
  New-Item -ItemType Directory -Path $dir -Force | Out-Null

  if(Test-Path $ConfigPath){
    $content = Get-Content $ConfigPath -Raw
    # Remove existing Font / FontHeight lines
    $content = $content -replace "(?im)^\s*Font=.*$",""
    $content = $content -replace "(?im)^\s*FontHeight=.*$",""
  } else {
    $content = ""
  }
  $content = ($content.Trim() + "`nFont=$FontName`nFontHeight=12`n").Trim() + "`n"
  Set-Content -Path $ConfigPath -Value $content -Encoding ASCII
  Write-Info "Updated mintty config: $ConfigPath -> Font='$FontName'"
}

function Configure-GitBashMintty(){
  # Primary user mintty config
  $MinttyCfg = Join-Path $env:APPDATA "mintty\config"
  Update-MinttyConfig -ConfigPath $MinttyCfg

  # Also create/update ~/.minttyrc (mintty reads this for Git Bash too)
  $HomeMintty = Join-Path $HOME ".minttyrc"
  Update-MinttyConfig -ConfigPath $HomeMintty

  # If we can see a system minttyrc in Git install, DO NOT overwrite it (admin required and affects all users).
  if($GitRoot){
    $SystemMintty = Join-Path $GitRoot "etc\minttyrc"
    if (Test-Path $SystemMintty) {
      Write-Info "System minttyrc exists ($SystemMintty). User configs will override; not touching system file."
    }
  }
}

function Update-ConsoleFont(){
  # Apply to console keys that include 'bash' (covers Git Bash console launch, though Git Bash defaults to mintty)
  $ConsoleRoot = "HKCU:\Console"
  if(Test-Path $ConsoleRoot){
    $targets = Get-ChildItem $ConsoleRoot | Where-Object { $_.Name -match "bash|git-bash|git\\-bash" }
    if(-not $targets){ $targets = @(Get-Item $ConsoleRoot) } # fallback generic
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
      Write-Host "  .\Install-NerdFont-For-GitBash.ps1 -FontFilePath `"C:\path\to\$FontFileName`""
      throw "Download blocked or failed."
    }
    $FontFilePath = $tempFont
  } else {
    Write-Info ("Using local font file: " + $FontFilePath)
  }

  Install-FontPerUser -SourcePath $FontFilePath
  Configure-GitBashMintty
  Update-ConsoleFont

  Write-Host "`n✅ Done." -ForegroundColor Green
  Write-Host "   • Close and reopen **Git Bash**." -ForegroundColor Green
  Write-Host "   • In Git Bash → Options → Text, the font should show as '$FontName'." -ForegroundColor Green
  Write-Host "   • If you use Windows Terminal, set `"font.face`" to '$FontName' in its settings for the Git Bash profile." -ForegroundColor Green
}
catch{
  Write-Err $_
  if($VerboseLog){ throw }
}
