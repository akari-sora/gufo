<#
Builds Gufo for Strix Point and Gorgon Point (Radeon 890M and 880M, gfx1150) on Windows and packs a ZIP.

  powershell -ExecutionPolicy Bypass -File tools\windows\build-strix-point.ps1 -Work D:\gufo-build

Needs Visual Studio 2022 with "Desktop development with C++", Git, Python 3 and Rust from rustup.
Everything it downloads stays in -Work (about 25 GB with the build) and is checked by sha256 before use.
Run it again after an interruption: finished steps are skipped.
#>
param(
  [Parameter(Mandatory)][string]$Work,
  [string]$Extensions = 'qwen4_35b_a3b',   # semicolon list, or * for every model (takes far longer)
  [int]$Jobs = 3,                          # parallel compilers; each device compile takes 1 to 2 GB of memory
  [string]$Python = 'python',
  [string]$RustBin = ''                    # folder with rustc.exe and cargo.exe; default: asked from rustup
)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$src = (Resolve-Path "$PSScriptRoot\..\..").Path
$null = New-Item -ItemType Directory -Force $Work, "$Work\dl", "$Work\vcpkg-cache"; $Work = (Resolve-Path $Work).Path
(Get-Process -Id $PID).PriorityClass = 'Idle'   # the compilers inherit it, so the machine stays usable
$build = "$src\build\windows-release"; $sdk = "$Work\sdk"; $cmake = '4.5.1'

# Runs a program and stops on a bad exit code. Native programs may write to stderr without having failed.
function Run([string]$What, [scriptblock]$Do) {
  Write-Host "$(Get-Date -Format HH:mm:ss) $What"
  $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; & $Do 2>&1 | ForEach-Object { "$_" }; $rc = $LASTEXITCODE; $ErrorActionPreference = $old
  if ($rc) { throw "$What failed with code $rc" }
}
function Fetch([string]$Url, [string]$Sha256) {
  $file = "$Work\dl\$(Split-Path $Url -Leaf)"
  if (!(Test-Path $file)) {
    Run "download $(Split-Path $Url -Leaf)" { curl.exe -q -fSL --proto '=https' --retry 5 --retry-all-errors -C - --no-progress-meter -o "$file.part" $Url }
    if ((Get-FileHash "$file.part").Hash -ne $Sha256) { Remove-Item "$file.part"; throw "$Url does not match its sha256" }
    Move-Item "$file.part" $file
  }
  $file
}

# AMD publishes no checksum for the SDK; this is the archive of 2026-12-31. The other SDK and XRT values are those of BUILD-WINDOWS.md.
if (!(Test-Path "$Work\sdk.ok")) {
  $a = @(Fetch 'https://stable.repo.amd.com/rocm/core/tarball/therock-dist-windows-gfx1150-10.1.0.tar.gz' 'b58d79a319b1267940c8b6397b3d6d714698ed8c74e1f61175ae247a3c2abbc8')[-1]
  $null = New-Item -ItemType Directory -Force $sdk; Run 'unpack the SDK' { tar.exe -xzf $a -C $sdk }; $null = New-Item "$Work\sdk.ok"
}
if (!(Test-Path "$Work\xrt\xrt_sdk")) {
  $a = @(Fetch 'https://github.com/Xilinx/XRT/releases/download/2.21.75/xrt_windows_sdk.zip' 'ccc244c2c423588972ade76142cdc01049477aaa39a35be97e782b97eb7c5295')[-1]
  $null = New-Item -ItemType Directory -Force "$Work\xrt"; Run 'unpack XRT' { tar.exe -xf $a -C "$Work\xrt" }
}
if (!(Test-Path "$Work\vcpkg\vcpkg.exe")) {
  if (!(Test-Path "$Work\vcpkg\.git")) { Run 'clone vcpkg' { git clone -q https://github.com/microsoft/vcpkg.git "$Work\vcpkg" } }
  Run 'bootstrap vcpkg' { & "$Work\vcpkg\bootstrap-vcpkg.bat" -disableMetrics }
}
$cm = "$Work\vcpkg\downloads\tools\cmake-$cmake-windows\cmake-$cmake-windows-x86_64\bin"
if (!(Test-Path "$cm\cmake.exe")) { Run 'fetch CMake' { & "$Work\vcpkg\vcpkg.exe" fetch cmake } }
if (!(Test-Path "$cm\cmake.exe")) { throw "vcpkg fetched another CMake than ${cmake}: set `$cmake to it" }
if (!$RustBin) { Push-Location $src; $RustBin = Split-Path (rustup which rustc); Pop-Location }

# vs-env.cmd loads Visual Studio's variables, which name its own vcpkg and put its CMake first. That CMake (3.30)
# stops on HIP with "MSVC compiler version not detected properly". The rustc.exe of rustup's proxies does not start
# from there either, so the toolchain's own folder goes first.
$run = "$Work\run.cmd"
@"
@echo off
cd /d "$src"
call tools\windows\vs-env.cmd ver >nul || exit /b 1
set "VCPKG_ROOT=$Work\vcpkg"
set "PATH=$cm;$RustBin;%PATH%"
%*
"@ | Set-Content -Encoding ascii $run
$env:HIP_PATH = $sdk; $env:VCPKG_DEFAULT_BINARY_CACHE = "$Work\vcpkg-cache"; $env:VCPKG_DISABLE_METRICS = '1'
$revision = git -C $src rev-parse HEAD; $version = (Get-Content "$src\version.txt" -Raw).Trim()
if (git -C $src status --porcelain --untracked-files=no) { $revision += '-changed' }

Run 'patch the SDK headers' { & $Python "$src\tools\windows\patch_sdk_math.py" $sdk }
Run 'configure' { cmd.exe /c $run cmake --preset windows-release -DBUILD_TESTING=OFF -DCMAKE_HIP_ARCHITECTURES=gfx1150 "-DGUFO_EXTENSIONS=$Extensions" "-DCMAKE_HIP_COMPILER_ROCM_ROOT=$($sdk -replace '\\','/')" "-DXRT_DIR=$($Work -replace '\\','/')/xrt/xrt_sdk/xrt/share/cmake/XRT" "-DGUFO_RELEASE_VERSION=$version" "-DGUFO_REVISION=$revision" }
Run 'compile' { cmd.exe /c $run cmake --build --preset windows-release --parallel $Jobs --target gufo }

# Pack: the program, the DLLs it needs, AMD's kernel files and every licence text.
$name = "gufo-v$version-windows-x86_64-gfx1150"; $stage = "$Work\stage"; $out = "$Work\$name"
foreach ($d in $stage, $out) { if (Test-Path $d) { Remove-Item $d -Recurse -Force } }
Run 'install' { cmd.exe /c $run cmake --install $build --prefix $stage }
$null = New-Item -ItemType Directory $out; Copy-Item "$stage\bin\*" $out -Recurse; Copy-Item "$build\gufo.exe" $out -Force; Copy-Item "$stage\share" $out -Recurse
Remove-Item "$out\gufo.lib" -ErrorAction Ignore
$redist = Get-ChildItem 'C:\Program Files\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT' -Directory | Select-Object -Last 1
$a = @("$src\tools\windows\stage_bundle.py", '--output', $out, '--source', $src, '--gufo', "$build\gufo.exe")
Get-ChildItem $out -File | Where-Object Extension -in '.exe', '.dll' | ForEach-Object { $a += '--root', $_.FullName }
foreach ($x in $out, "$sdk\bin", "$build\vcpkg_installed\x64-windows-release\bin", $build, $redist.FullName) { $a += '--search', $x }
Run 'collect the DLLs' { & $Python @a }
# With no optional library the staging tool writes an empty list, which the check below takes for a damaged one.
if ((Test-Path "$out\runtime-libraries.txt") -and !(Get-Item "$out\runtime-libraries.txt").Length) { Remove-Item "$out\runtime-libraries.txt" }
Run 'check the DLLs' { & $Python "$src\tools\windows\check_bundle.py" $out }
$lic = New-Item -ItemType Directory -Force "$out\share\licenses\sdk"
foreach ($p in 'amd_comgr', 'hipblas', 'hipblaslt', 'origami', 'rocblas', 'rocm-core', 'rocsolver') { Get-ChildItem "$sdk\share\doc\$p" -File | Where-Object Name -match '^LICEN' | ForEach-Object { Copy-Item $_.FullName "$lic\$p-$($_.Name)" } }
foreach ($p in Get-ChildItem "$build\vcpkg_installed\x64-windows-release\share\*\copyright") { Copy-Item $p.FullName "$lic\$($p.Directory.Name)-copyright.txt" }
$zip = "$Work\$name.zip"; if (Test-Path $zip) { Remove-Item $zip }
Run 'zip' { tar.exe -a -cf $zip -C $Work $name }
$sum = (Get-FileHash $zip).Hash.ToLower(); "$sum  $name.zip" | Set-Content -Encoding ascii "$zip.sha256"
Write-Host "$(Get-Date -Format HH:mm:ss) done: $zip ($([int]((Get-Item $zip).Length / 1MB)) MB) sha256 $sum"
