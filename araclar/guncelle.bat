<# : Ailem Nerede? guncelleyici. Cift tiklayin. (Toplu is + PowerShell karmasi: alttaki kod PowerShell'dir.)
@echo off
setlocal
set "AN_DIZIN=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Encoding UTF8 -Raw; Invoke-Expression $s"
set "KOD=%ERRORLEVEL%"
if not defined AN_SESSIZ pause
exit /b %KOD%
#>

# Bu dosyanın durduğu klasöre:
#   repo\              GitHub'daki kaynak kodun main dalı (git varsa clone/pull, yoksa zip)
#   vps\public_html\   VPS'e yüklenecek son paket (CI'ın her main güncellemesinde ürettiği)
#   vps\SURUM.txt      paketin hangi commit'ten derlendiği
# Varsayılan adresler değiştirilebilir: AN_DEPO (sahip/ad), AN_PAKET_ETIKETI.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$depo = if ($env:AN_DEPO) { $env:AN_DEPO } else { 'mrbalkay/AilemNerede' }
$etiket = if ($env:AN_PAKET_ETIKETI) { $env:AN_PAKET_ETIKETI } else { 'sunucu-son' }
$kok = ($env:AN_DIZIN).TrimEnd('\')
$repo = Join-Path $kok 'repo'
$vps = Join-Path $kok 'vps'
$gecici = Join-Path $env:TEMP ('ailemnerede-' + [guid]::NewGuid().ToString('N'))

function Baslik($metin) { Write-Host ''; Write-Host "== $metin ==" -ForegroundColor Cyan }
function Indir($adres, $hedef) { Invoke-WebRequest -Uri $adres -OutFile $hedef -UseBasicParsing }

try {
    New-Item -ItemType Directory -Force -Path $gecici | Out-Null

    # ---------- 1. Kaynak kod ----------
    Baslik 'Kaynak kod (main)'
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git -and (Test-Path (Join-Path $repo '.git'))) {
        git -C $repo fetch --quiet origin main
        if ($LASTEXITCODE -ne 0) { throw 'git fetch başarısız.' }
        git -C $repo checkout --quiet main
        if ($LASTEXITCODE -ne 0) { throw 'main dalına geçilemedi (kaydedilmemiş değişiklik olabilir).' }
        git -C $repo merge --ff-only --quiet origin/main
        if ($LASTEXITCODE -ne 0) { throw "repo klasöründe main'den ayrılan yerel değişiklikler var; güncelleme durduruldu." }
        Write-Host ('repo güncel: ' + (git -C $repo log -1 --format='%h %s'))
    } else {
        if (Test-Path $repo) {
            # Önceki zip kopyası: yerel değişiklik kaybolmasın diye yedeklenir
            $yedek = "$repo-yedek-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
            Rename-Item -LiteralPath $repo -NewName (Split-Path $yedek -Leaf)
            Write-Host "Önceki kopya yedeklendi: $yedek"
        }
        if ($git) {
            git clone --quiet --branch main "https://github.com/$depo.git" $repo
            if ($LASTEXITCODE -ne 0) { throw 'git clone başarısız.' }
            Write-Host ('repo indirildi: ' + (git -C $repo log -1 --format='%h %s'))
        } else {
            $zip = Join-Path $gecici 'kaynak.zip'
            Indir "https://github.com/$depo/archive/refs/heads/main.zip" $zip
            $acik = Join-Path $gecici 'kaynak'
            Expand-Archive -LiteralPath $zip -DestinationPath $acik -Force
            $ic = Get-ChildItem -LiteralPath $acik -Directory | Select-Object -First 1
            Move-Item -LiteralPath $ic.FullName -Destination $repo
            Write-Host 'repo indirildi (git kurulu değil, zip olarak).'
        }
    }

    # ---------- 2. VPS paketi ----------
    Baslik 'VPS paketi (public_html)'
    New-Item -ItemType Directory -Force -Path $vps | Out-Null
    $adres = "https://github.com/$depo/releases/download/$etiket"
    $yeniSurum = Join-Path $gecici 'SURUM.txt'
    Indir "$adres/SURUM.txt" $yeniSurum
    $eskiSurumDosya = Join-Path $vps 'SURUM.txt'
    $eskiSurum = if (Test-Path $eskiSurumDosya) { (Get-Content -LiteralPath $eskiSurumDosya -Encoding UTF8 | Select-Object -First 1) } else { $null }
    $yeni = Get-Content -LiteralPath $yeniSurum -Encoding UTF8
    $paketDizin = Join-Path $vps 'public_html'

    if ($eskiSurum -and $eskiSurum -eq $yeni[0] -and (Test-Path $paketDizin)) {
        Write-Host 'Paket değişmedi, yüklenecek yeni bir şey yok.' -ForegroundColor Green
        $yeni | ForEach-Object { Write-Host "  $_" }
    } else {
        $zip = Join-Path $gecici 'public_html.zip'
        Indir "$adres/public_html.zip" $zip
        $acik = Join-Path $gecici 'paket'
        Expand-Archive -LiteralPath $zip -DestinationPath $acik -Force
        if (-not (Test-Path (Join-Path $acik 'public_html\index.php'))) { throw 'İndirilen paket beklenen yapıda değil.' }

        # Yeni migration'lar: sunucuda veritabanı güncellemesi gerekir mi?
        $eskiMig = @()
        $migDizin = Join-Path $paketDizin 'database\migrations'
        if (Test-Path $migDizin) { $eskiMig = @(Get-ChildItem -LiteralPath $migDizin -Filter *.php | ForEach-Object Name) }
        $yeniMig = @(Get-ChildItem -LiteralPath (Join-Path $acik 'public_html\database\migrations') -Filter *.php | ForEach-Object Name)
        $eklenen = @($yeniMig | Where-Object { $eskiMig -notcontains $_ })

        if (Test-Path $paketDizin) { Remove-Item -LiteralPath $paketDizin -Recurse -Force }
        Move-Item -LiteralPath (Join-Path $acik 'public_html') -Destination $paketDizin
        Copy-Item -LiteralPath $zip -Destination (Join-Path $vps 'public_html.zip') -Force
        Copy-Item -LiteralPath $yeniSurum -Destination $eskiSurumDosya -Force

        Write-Host 'Yeni paket hazır:' -ForegroundColor Green
        $yeni | ForEach-Object { Write-Host "  $_" }
        Write-Host ''
        Write-Host "VPS'e yüklenecek klasör: $paketDizin"
        Write-Host '  - İçeriğini sunucudaki public_html içine yükleyin (gizli .htaccess dosyaları dahil).'
        Write-Host '  - Pakette config.php yoktur; sunucudaki ayarlar korunur.'
        if (-not $eskiSurum) {
            Write-Host '  - İlk indirme: sunucuda bir kez çalıştırın:  php database/migrate.php' -ForegroundColor Yellow
        } elseif ($eklenen.Count -gt 0) {
            Write-Host ('  - Yeni veritabanı adımları var: ' + ($eklenen -join ', ')) -ForegroundColor Yellow
            Write-Host '    Yükledikten sonra sunucuda çalıştırın:  php database/migrate.php' -ForegroundColor Yellow
        } else {
            Write-Host '  - Veritabanı değişikliği yok.'
        }
    }
    Write-Host ''
    Write-Host 'Tamam.' -ForegroundColor Green
    exit 0
} catch {
    Write-Host ''
    Write-Host ('HATA: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
} finally {
    if (Test-Path $gecici) { Remove-Item -LiteralPath $gecici -Recurse -Force -ErrorAction SilentlyContinue }
}
