<# : Ailem Nerede? guncelleyici. Cift tiklayin. (Toplu is + PowerShell karmasi: alttaki kod PowerShell'dir.)
@echo off
setlocal
set "AN_DIZIN=%~dp0"
set "AN_BAT=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath $env:AN_BAT -Encoding UTF8 -Raw; Invoke-Expression $s"
set "KOD=%ERRORLEVEL%"
if not defined AN_SESSIZ pause
exit /b %KOD%
#>

# Bu dosyanın durduğu klasöre:
#   repo\              GitHub'daki kaynak kodun main dalı (git varsa clone/pull, yoksa zip)
#   vps\public_html\   VPS'e yüklenecek son paket (CI'ın her main güncellemesinde ürettiği)
#   vps\SURUM.txt      paketin hangi commit'ten derlendiği
# Bu dosyayı depo içindeki araclar\ klasöründen değil, kendi klasörüne kopyalayıp çalıştırın.
# Değiştirilebilir: AN_DEPO (sahip/ad), AN_PAKET_ETIKETI, AN_PAKET_URL (paket adresi, deneme için).

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$depo = if ($env:AN_DEPO) { $env:AN_DEPO } else { 'mrbalkay/AilemNerede' }
$etiket = if ($env:AN_PAKET_ETIKETI) { $env:AN_PAKET_ETIKETI } else { 'sunucu-son' }
$paketAdres = if ($env:AN_PAKET_URL) { $env:AN_PAKET_URL.TrimEnd('/') } else { "https://github.com/$depo/releases/download/$etiket" }
$kok = ($env:AN_DIZIN).TrimEnd('\')
$repo = Join-Path $kok 'repo'
$vps = Join-Path $kok 'vps'
# Geçici klasör aynı sürücüde olmalı: PowerShell 5.1 klasörü sürücüler arasında taşıyamaz
$gecici = Join-Path $kok ('.gecici-' + [guid]::NewGuid().ToString('N'))
# Zip ile indirilen repo kopyasının işareti: bu varsa klasör bizimdir, yedeklemeden yenilenir
$zipIsareti = '.guncelle-zip'

function Baslik($metin) { Write-Host ''; Write-Host "== $metin ==" -ForegroundColor Cyan }
function Indir($adres, $hedef) { Invoke-WebRequest -Uri $adres -OutFile $hedef -UseBasicParsing }
function Sil($yol) { if (Test-Path -LiteralPath $yol) { Remove-Item -LiteralPath $yol -Recurse -Force } }

# Yeni klasörü yerine koyar; eskisi ancak yenisi yerleştikten sonra silinir
function Yerlestir($yeni, $hedef) {
    $eski = "$hedef.eski"
    Sil $eski
    if (Test-Path -LiteralPath $hedef) { Rename-Item -LiteralPath $hedef -NewName (Split-Path $eski -Leaf) }
    Move-Item -LiteralPath $yeni -Destination $hedef
    Sil $eski
}

# Yarıda kesilmiş bir önceki çalıştırmanın artıkları
function Toparla($hedef) {
    $eski = "$hedef.eski"
    if ((Test-Path -LiteralPath $eski) -and -not (Test-Path -LiteralPath $hedef)) {
        Rename-Item -LiteralPath $eski -NewName (Split-Path $hedef -Leaf)
    }
    Sil $eski
}

$hatali = $false
try {
    $ust = Split-Path $kok -Parent
    if ((Split-Path $kok -Leaf) -eq 'araclar' -and $ust -and (Test-Path -LiteralPath (Join-Path $ust '.git'))) {
        Write-Host ''
        Write-Host 'HATA: guncelle.bat depo içindeki araclar klasöründen çalıştırıldı.' -ForegroundColor Red
        Write-Host 'Dosyayı repo ve vps klasörlerinin oluşacağı ayrı bir klasöre kopyalayıp oradan çalıştırın.'
        exit 1
    }

    Get-ChildItem -LiteralPath $kok -Directory -Filter '.gecici-*' -Force -ErrorAction SilentlyContinue | ForEach-Object { Sil $_.FullName }
    New-Item -ItemType Directory -Force -Path $gecici | Out-Null

    # ---------- 1. Kaynak kod ----------
    Baslik 'Kaynak kod (main)'
    try {
        Toparla $repo
        $git = Get-Command git -ErrorAction SilentlyContinue
        if ($git -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
            git -C $repo fetch --quiet origin main
            if ($LASTEXITCODE -ne 0) { throw 'git fetch başarısız.' }
            git -C $repo checkout --quiet main
            if ($LASTEXITCODE -ne 0) { throw 'main dalına geçilemedi (kaydedilmemiş değişiklik olabilir).' }
            git -C $repo merge --ff-only --quiet origin/main
            if ($LASTEXITCODE -ne 0) { throw "repo klasöründe main'den ayrılan yerel değişiklikler var; güncelleme durduruldu." }
            Write-Host ('repo güncel: ' + (git -C $repo log -1 --format='%h %s'))
        } else {
            $yeniRepo = Join-Path $gecici 'repo'
            if ($git) {
                git clone --quiet --branch main "https://github.com/$depo.git" $yeniRepo
                if ($LASTEXITCODE -ne 0) { throw 'git clone başarısız.' }
            } else {
                $zip = Join-Path $gecici 'kaynak.zip'
                Indir "https://github.com/$depo/archive/refs/heads/main.zip" $zip
                $acik = Join-Path $gecici 'kaynak'
                Expand-Archive -LiteralPath $zip -DestinationPath $acik -Force
                $ic = Get-ChildItem -LiteralPath $acik -Directory | Select-Object -First 1
                Move-Item -LiteralPath $ic.FullName -Destination $yeniRepo
                Set-Content -LiteralPath (Join-Path $yeniRepo $zipIsareti) -Value 'guncelle.bat bu klasörü her çalıştırmada yeniden indirir; buradaki değişiklikler silinir.' -Encoding UTF8
            }
            if ((Test-Path -LiteralPath $repo) -and -not (Test-Path -LiteralPath (Join-Path $repo $zipIsareti))) {
                # Bizim indirmediğimiz ya da git ile alınmış bir klasör: içindekiler kaybolmasın
                $yedek = 'repo-yedek-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
                Rename-Item -LiteralPath $repo -NewName $yedek
                Write-Host "Önceki repo klasörü yedeklendi: $(Join-Path $kok $yedek)"
            }
            Yerlestir $yeniRepo $repo
            if ($git) { Write-Host ('repo indirildi: ' + (git -C $repo log -1 --format='%h %s')) }
            else { Write-Host 'repo indirildi (git kurulu değil, zip olarak; her çalıştırmada yenilenir).' }
        }
    } catch {
        $hatali = $true
        Write-Host ('HATA (kaynak kod): ' + $_.Exception.Message) -ForegroundColor Red
        Write-Host 'VPS paketi yine de hazırlanıyor.'
    }

    # ---------- 2. VPS paketi ----------
    Baslik 'VPS paketi (public_html)'
    try {
        New-Item -ItemType Directory -Force -Path $vps | Out-Null
        $paketDizin = Join-Path $vps 'public_html'
        Toparla $paketDizin
        $yeniSurum = Join-Path $gecici 'SURUM.txt'
        Indir "$paketAdres/SURUM.txt" $yeniSurum
        $eskiSurumDosya = Join-Path $vps 'SURUM.txt'
        $eskiSurum = if (Test-Path -LiteralPath $eskiSurumDosya) { (Get-Content -LiteralPath $eskiSurumDosya -Encoding UTF8 | Select-Object -First 1) } else { $null }
        $yeni = @(Get-Content -LiteralPath $yeniSurum -Encoding UTF8)

        if ($eskiSurum -and $eskiSurum -eq $yeni[0] -and (Test-Path -LiteralPath $paketDizin)) {
            Write-Host 'Paket değişmedi, indirilecek yeni bir şey yok.' -ForegroundColor Green
            $yeni | ForEach-Object { Write-Host "  $_" }
            Write-Host "Son paket: $paketDizin"
        } else {
            $zip = Join-Path $gecici 'public_html.zip'
            Indir "$paketAdres/public_html.zip" $zip
            $acik = Join-Path $gecici 'paket'
            Expand-Archive -LiteralPath $zip -DestinationPath $acik -Force
            if (-not (Test-Path -LiteralPath (Join-Path $acik 'public_html\index.php'))) { throw 'İndirilen paket beklenen yapıda değil.' }

            # Bilgi için: son indirmeden bu yana gelen veritabanı adımları
            $eskiMig = @()
            $migDizin = Join-Path $paketDizin 'database\migrations'
            if (Test-Path -LiteralPath $migDizin) { $eskiMig = @(Get-ChildItem -LiteralPath $migDizin -Filter *.php | ForEach-Object Name) }
            $yeniMig = @(Get-ChildItem -LiteralPath (Join-Path $acik 'public_html\database\migrations') -Filter *.php | ForEach-Object Name)
            $eklenen = @($yeniMig | Where-Object { $eskiMig -notcontains $_ })

            Yerlestir (Join-Path $acik 'public_html') $paketDizin
            Copy-Item -LiteralPath $zip -Destination (Join-Path $vps 'public_html.zip') -Force
            # Sürüm en son yazılır: yarıda kalırsa bir sonraki çalıştırma paketi yeniden indirir
            Copy-Item -LiteralPath $yeniSurum -Destination $eskiSurumDosya -Force

            Write-Host 'Yeni paket hazır:' -ForegroundColor Green
            $yeni | ForEach-Object { Write-Host "  $_" }
            Write-Host ''
            Write-Host "VPS'e yüklenecek klasör: $paketDizin"
            Write-Host '  - İçeriğini sunucudaki public_html içine yükleyin (gizli .htaccess dosyaları dahil).'
            Write-Host '  - Pakette config.php yoktur; sunucudaki ayarlar korunur.'
            if ($eskiSurum -and $eklenen.Count -gt 0) {
                Write-Host ('  - Son indirmeden bu yana yeni veritabanı adımları: ' + ($eklenen -join ', ')) -ForegroundColor Yellow
            }
            Write-Host '  - Yükledikten sonra sunucuda çalıştırın:  php database/migrate.php' -ForegroundColor Yellow
            Write-Host '    (Yalnızca eksik adımları uygular; gerek yoksa "Veritabanı güncel." der.)'
        }
    } catch {
        $hatali = $true
        Write-Host ('HATA (VPS paketi): ' + $_.Exception.Message) -ForegroundColor Red
    }

    Write-Host ''
    if ($hatali) {
        Write-Host 'Bazı adımlar tamamlanamadı (yukarıdaki HATA satırları).' -ForegroundColor Red
        exit 1
    }
    Write-Host 'Tamam.' -ForegroundColor Green
    exit 0
} catch {
    Write-Host ''
    Write-Host ('HATA: ' + $_.Exception.Message) -ForegroundColor Red
    exit 1
} finally {
    try { Sil $gecici } catch { }
}
