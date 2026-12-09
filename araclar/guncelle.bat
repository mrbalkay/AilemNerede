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
#
# Depo gizliyse GitHub erişim anahtarı gerekir. github.com > Settings > Developer settings >
# Personal access tokens > Fine-grained tokens: yalnızca bu depo (Only select repositories),
# Repository permissions > Contents: Read-only. Süresi dolunca yenisini oluşturup girin.
# Anahtar sırayla şuralarda aranır (ekrana hiç yazılmaz):
#   1. AN_GITHUB_ANAHTAR ortam değişkeni
#   2. bu dosyanın yanındaki github-anahtari.txt (ilk satır)
# GitHub CLI'ın (gh) girişi kullanılmaz: o anahtar genellikle tüm depolarınıza yazma yetkisi verir.
# github-anahtari.txt'yi kimseyle paylaşmayın, hiçbir depoya eklemeyin (depoda .gitignore'dadır).
# git kuruluysa kaynak kod git ile alınır. Anahtar varsa git'e yalnızca bu çalıştırma için ve
# yalnızca depo adresinin sunucusuna verilir (komut satırına ve git ayarlarına yazılmaz); yoksa
# git'in kendi GitHub girişi (Git Credential Manager) kullanılır. git yine alamazsa ve anahtar
# varsa kaynak kod zip olarak indirilir.
#
# Değiştirilebilir: AN_DEPO (sahip/ad), AN_PAKET_ETIKETI; deneme için: AN_PAKET_URL (anahtarsız
# paket adresi), AN_KAYNAK_URL (git clone adresi), AN_KAYNAK_ZIP_URL (anahtarsız zip adresi), AN_API
# (anahtar yalnızca https ya da 127.0.0.1/localhost adresine gönderilir).

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$depo = if ($env:AN_DEPO) { $env:AN_DEPO } else { 'mrbalkay/AilemNerede' }
$etiket = if ($env:AN_PAKET_ETIKETI) { $env:AN_PAKET_ETIKETI } else { 'sunucu-son' }
$paketAdres = if ($env:AN_PAKET_URL) { $env:AN_PAKET_URL.TrimEnd('/') } else { "https://github.com/$depo/releases/download/$etiket" }
$kaynakAdres = if ($env:AN_KAYNAK_URL) { $env:AN_KAYNAK_URL } else { "https://github.com/$depo.git" }
$kaynakZipAdres = if ($env:AN_KAYNAK_ZIP_URL) { $env:AN_KAYNAK_ZIP_URL } else { "https://github.com/$depo/archive/refs/heads/main.zip" }
$api = if ($env:AN_API) { $env:AN_API.TrimEnd('/') } else { 'https://api.github.com' }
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

# GitHub erişim anahtarı ve nereden alındığı. Anahtarın kendisi hiçbir yere yazılmaz.
function AnahtarBul {
    if ($env:AN_GITHUB_ANAHTAR -and $env:AN_GITHUB_ANAHTAR.Trim()) { return $env:AN_GITHUB_ANAHTAR.Trim(), 'AN_GITHUB_ANAHTAR' }
    $dosya = Join-Path $kok 'github-anahtari.txt'
    if (Test-Path -LiteralPath $dosya) {
        # ReadAllLines BOM'u (UTF-8/UTF-16, Not Defteri) tanır ve atar
        $satir = [string](@([IO.File]::ReadAllLines($dosya)) | Select-Object -First 1)
        if ($satir.Trim()) { return $satir.Trim(), 'github-anahtari.txt' }
    }
    return $null, $null
}

# Anahtar yalnızca https adresine (ya da denemedeki yerel sahte sunucuya) gönderilir
function ApiGuvenliMi($adres) {
    return ($adres -match '^https://[^/]+(/|$)') -or ($adres -match '^http://(127\.0\.0\.1|localhost)(:\d+)?(/|$)')
}

# Anahtarla GitHub API isteği; $hedef verilmezse yanıtın metnini döndürür.
# Yönlendirme elle izlenir: PowerShell 5.1 Authorization başlığını yönlendirilen adrese de gönderir.
# Bu hem anahtarı indirme sunucusuna (S3, codeload) sızdırır hem de isteğin reddedilmesine yol açar.
# Yönlendirilen adres (kısa süreli, imzalı) anahtarsız indirilir.
function ApiIstegi($yol, $tur, $hedef) {
    $adres = "$api/$yol"
    $basliklar = @{ Authorization = "Bearer $anahtar"; Accept = $tur; 'X-GitHub-Api-Version' = '2022-11-28' }
    try {
        # 5.1'de 3xx yanıt döner ve yalnızca "en çok yönlendirme sayısı aşıldı" uyarısı yazılır (susturulur)
        $yanit = Invoke-WebRequest -Uri $adres -Headers $basliklar -MaximumRedirection 0 -UseBasicParsing -ErrorAction SilentlyContinue
    } catch {
        # 4xx/5xx (PowerShell 7'de 3xx de) hata olarak gelir; yanıt hatanın içindedir
        $yanit = $_.Exception.Response
        if (-not $yanit) { throw }
    }
    $kod = [int]$yanit.StatusCode
    if ($kod -ge 300 -and $kod -lt 400) {
        $yer = $yanit.Headers.Location
        if (-not $yer) { try { $yer = $yanit.Headers['Location'] } catch { } }
        $yer = [string](@($yer)[0])
        if (-not $yer) { throw "GitHub yönlendirme adresi vermedi: $yol" }
        # Göreli adres gelirse API adresine göre çözülür; tam adres olduğu gibi kullanılır (imza bozulmasın)
        if ($yer -notmatch '^[a-z][a-z0-9+.-]*://') { $yer = [Uri]::new([Uri]$adres, $yer).AbsoluteUri }
        Indir $yer $hedef
    } elseif ($kod -ge 200 -and $kod -lt 300) {
        if (-not $hedef) { return $yanit.Content }
        [IO.File]::WriteAllBytes($hedef, $yanit.RawContentStream.ToArray())
    } elseif ($kod -in 401, 403, 404) {
        throw ("GitHub erişim anahtarı kabul edilmedi (HTTP $kod; anahtar: $anahtarKaynagi). " +
            "Anahtar yanlış ya da süresi dolmuş olabilir veya bu depoda 'Contents' okuma izni yoktur. " +
            'Yeni bir anahtar oluşturup girin (guncelle.bat dosyasının başındaki açıklamaya bakın).')
    } else {
        throw "GitHub isteği başarısız: HTTP $kod ($yol)"
    }
}

# Son paketin bir dosyası: anahtar varsa sürüm varlığı API'den, yoksa herkese açık adresten
$varliklar = @{}
function PaketIndir($ad, $hedef) {
    if (-not $anahtar) { Indir "$paketAdres/$ad" $hedef; return }
    if ($varliklar.Count -eq 0) {
        $surum = ConvertFrom-Json (ApiIstegi "repos/$depo/releases/tags/$etiket" 'application/vnd.github+json' $null)
        foreach ($v in @($surum.assets)) { $varliklar[$v.name] = $v.id }
    }
    if (-not $varliklar.ContainsKey($ad)) { throw "$etiket sürümünde $ad yok." }
    ApiIstegi "repos/$depo/releases/assets/$($varliklar[$ad])" 'application/octet-stream' $hedef
}

# Anahtarsız indirmede 404: depo gizli olabilir
# Anahtarı git'e ortam değişkenleriyle verir (git 2.31+: GIT_CONFIG_COUNT). Yalnızca https adresinin
# kendi sunucusuna gönderilir; git ayar dosyalarına ve komut satırına yazılmaz. İş bitince GitAnahtarKaldir.
function GitAnahtarVer($adres) {
    $env:GIT_TERMINAL_PROMPT = '0'
    $env:GCM_INTERACTIVE = 'never'
    if (-not $anahtar -or $adres -notmatch '^(https://[^/]+/)') { return }
    $kapsam = $Matches[1]
    $b64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("x-access-token:$anahtar"))
    $env:GIT_CONFIG_COUNT = '1'
    $env:GIT_CONFIG_KEY_0 = "http.$kapsam.extraheader"
    $env:GIT_CONFIG_VALUE_0 = "AUTHORIZATION: basic $b64"
}
function GitAnahtarKaldir {
    foreach ($ad in 'GIT_CONFIG_COUNT', 'GIT_CONFIG_KEY_0', 'GIT_CONFIG_VALUE_0', 'GIT_TERMINAL_PROMPT', 'GCM_INTERACTIVE') {
        Remove-Item -LiteralPath "Env:$ad" -ErrorAction SilentlyContinue
    }
}

# Kaynak kodun zip'i: anahtar varsa API zipball (yönlendirme anahtarsız), yoksa herkese açık adres
function KaynakZip($yeniRepo) {
    $zip = Join-Path $gecici 'kaynak.zip'
    if ($anahtar) { ApiIstegi "repos/$depo/zipball/main" 'application/vnd.github+json' $zip }
    else { Indir $kaynakZipAdres $zip }
    $acik = Join-Path $gecici 'kaynak'
    Expand-Archive -LiteralPath $zip -DestinationPath $acik -Force
    $ic = Get-ChildItem -LiteralPath $acik -Directory | Select-Object -First 1
    Move-Item -LiteralPath $ic.FullName -Destination $yeniRepo
    Set-Content -LiteralPath (Join-Path $yeniRepo $zipIsareti) -Value 'guncelle.bat bu klasörü her çalıştırmada yeniden indirir; buradaki değişiklikler silinir.' -Encoding UTF8
}

function GizliDepoIpucu($hata) {
    if (-not $anahtar -and $hata.Exception.Message -match '404') {
        Write-Host 'Depo gizliyse GitHub erişim anahtarı gerekir (guncelle.bat dosyasının başındaki açıklamaya bakın).' -ForegroundColor Yellow
    }
}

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
    $anahtar, $anahtarKaynagi = AnahtarBul
    if ($anahtar -and -not (ApiGuvenliMi $api)) {
        throw "AN_API güvenli bir adres değil ($api); GitHub erişim anahtarı yalnızca https adresine gönderilir."
    }
    if ($anahtar) { Write-Host "GitHub erişim anahtarı kullanılıyor ($anahtarKaynagi)." }

    # ---------- 1. Kaynak kod ----------
    Baslik 'Kaynak kod (main)'
    try {
        Toparla $repo
        $git = Get-Command git -ErrorAction SilentlyContinue
        if ($git -and (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
            GitAnahtarVer ([string](git -C $repo remote get-url origin))
            try { git -C $repo fetch --quiet origin main } finally { GitAnahtarKaldir }
            if ($LASTEXITCODE -ne 0) {
                if ($anahtar) { throw "git fetch başarısız. git 2.31'den eskiyse güncelleyin ya da repo klasörünü silin (zip ile yeniden indirilir)." }
                throw "git fetch başarısız (depo gizliyse github-anahtari.txt gerekir; dosyanın başındaki açıklamaya bakın)."
            }
            git -C $repo checkout --quiet main
            if ($LASTEXITCODE -ne 0) { throw 'main dalına geçilemedi (kaydedilmemiş değişiklik olabilir).' }
            git -C $repo merge --ff-only --quiet origin/main
            if ($LASTEXITCODE -ne 0) { throw "repo klasöründe main'den ayrılan yerel değişiklikler var; güncelleme durduruldu." }
            Write-Host ('repo güncel: ' + (git -C $repo log -1 --format='%h %s'))
        } else {
            $yeniRepo = Join-Path $gecici 'repo'
            $gitIle = $false
            if ($git) {
                GitAnahtarVer $kaynakAdres
                try { git clone --quiet --branch main $kaynakAdres $yeniRepo } finally { GitAnahtarKaldir }
                if ($LASTEXITCODE -eq 0) {
                    $gitIle = $true
                } elseif ($anahtar) {
                    Write-Host 'git clone başarısız; kaynak kod zip olarak indiriliyor.' -ForegroundColor Yellow
                    Sil $yeniRepo
                } else {
                    throw "git clone başarısız (depo gizliyse github-anahtari.txt gerekir; dosyanın başındaki açıklamaya bakın)."
                }
            }
            if (-not $gitIle) { KaynakZip $yeniRepo }
            if ((Test-Path -LiteralPath $repo) -and -not (Test-Path -LiteralPath (Join-Path $repo $zipIsareti))) {
                # Bizim indirmediğimiz ya da git ile alınmış bir klasör: içindekiler kaybolmasın
                $yedek = 'repo-yedek-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
                Rename-Item -LiteralPath $repo -NewName $yedek
                Write-Host "Önceki repo klasörü yedeklendi: $(Join-Path $kok $yedek)"
            }
            Yerlestir $yeniRepo $repo
            if ($gitIle) { Write-Host ('repo indirildi: ' + (git -C $repo log -1 --format='%h %s')) }
            else { Write-Host 'repo indirildi (zip olarak; her çalıştırmada yenilenir).' }
        }
    } catch {
        $hatali = $true
        Write-Host ('HATA (kaynak kod): ' + $_.Exception.Message) -ForegroundColor Red
        GizliDepoIpucu $_
        Write-Host 'VPS paketi yine de hazırlanıyor.'
    }

    # ---------- 2. VPS paketi ----------
    Baslik 'VPS paketi (public_html)'
    try {
        New-Item -ItemType Directory -Force -Path $vps | Out-Null
        $paketDizin = Join-Path $vps 'public_html'
        Toparla $paketDizin
        $yeniSurum = Join-Path $gecici 'SURUM.txt'
        PaketIndir 'SURUM.txt' $yeniSurum
        $eskiSurumDosya = Join-Path $vps 'SURUM.txt'
        $eskiSurum = if (Test-Path -LiteralPath $eskiSurumDosya) { (Get-Content -LiteralPath $eskiSurumDosya -Encoding UTF8 | Select-Object -First 1) } else { $null }
        $yeni = @(Get-Content -LiteralPath $yeniSurum -Encoding UTF8)

        if ($eskiSurum -and $eskiSurum -eq $yeni[0] -and (Test-Path -LiteralPath $paketDizin)) {
            Write-Host 'Paket değişmedi, indirilecek yeni bir şey yok.' -ForegroundColor Green
            $yeni | ForEach-Object { Write-Host "  $_" }
            Write-Host "Son paket: $paketDizin"
        } else {
            $zip = Join-Path $gecici 'public_html.zip'
            PaketIndir 'public_html.zip' $zip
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
        GizliDepoIpucu $_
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
