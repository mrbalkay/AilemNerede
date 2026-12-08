# Ailem Nerede? - Android yükleme (imza) anahtarı üretir.
#
# Çalıştırma: dosyaya sağ tıklayıp "PowerShell ile çalıştır" ya da PowerShell'de:
#   powershell -ExecutionPolicy Bypass -File android-anahtar.ps1
#
# Masaüstünde "android-anahtar" klasörü açar ve içine şunları koyar:
#   upload-keystore.jks               anahtarın kendisi (YEDEKLEYİN, kaybetmeyin)
#   SIFRE-GUVENLI-YERDE-SAKLA.txt      anahtar şifresi ve takma adı
#   ANDROID_KEYSTORE_BASE64.txt        GitHub'a girilecek metin (girdikten sonra silin)
# Şifre rastgele ve güçlü üretilir. Hiçbir şey internete gönderilmez.

$ErrorActionPreference = 'Stop'

$klasor = Join-Path ([Environment]::GetFolderPath('Desktop')) 'android-anahtar'
New-Item -ItemType Directory -Force -Path $klasor | Out-Null
$jks = Join-Path $klasor 'upload-keystore.jks'
if (Test-Path $jks) {
    Write-Host "$jks zaten var. Mevcut anahtarın üzerine yazılmaz; yenisi gerekiyorsa önce eskisini başka yere taşıyın." -ForegroundColor Red
    Read-Host 'Kapatmak için Enter'
    exit 1
}

# keytool: PATH'te, Android Studio'nun içinde ya da Temurin (adoptium.net) kurulumunda aranır
$keytool = (Get-Command keytool -ErrorAction SilentlyContinue).Source
if (-not $keytool) {
    $adaylar = @(
        "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe",
        "$env:ProgramFiles\Android\Android Studio\jre\bin\keytool.exe"
    )
    foreach ($kok in @("$env:ProgramFiles\Eclipse Adoptium", "$env:ProgramFiles\Java", "$env:ProgramFiles\Microsoft")) {
        if (Test-Path $kok) {
            $adaylar += Get-ChildItem $kok -Recurse -Filter keytool.exe -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }
        }
    }
    $keytool = $adaylar | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}
if (-not $keytool) {
    Write-Host 'keytool bulunamadı. https://adoptium.net adresinden "Temurin 17 (LTS)" Windows kurulumunu yükleyip bu betiği yeniden çalıştırın.' -ForegroundColor Red
    Read-Host 'Kapatmak için Enter'
    exit 1
}
Write-Host "keytool: $keytool"

# Güçlü rastgele şifre (karışabilecek 0/O, 1/l/I harfleri yok)
$harfler = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'.ToCharArray()
$bayt = New-Object byte[] 24
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bayt)
$sifre = -join ($bayt | ForEach-Object { $harfler[$_ % $harfler.Length] })

& $keytool -genkeypair -v -keystore $jks -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 `
    -alias upload -storepass $sifre -keypass $sifre -dname 'CN=Mehmet BALKAY, O=Ailem Nerede, C=TR'
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $jks)) {
    Write-Host 'Anahtar üretilemedi (yukarıdaki hataya bakın).' -ForegroundColor Red
    Read-Host 'Kapatmak için Enter'
    exit 1
}

$b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($jks))
Set-Content -Path (Join-Path $klasor 'ANDROID_KEYSTORE_BASE64.txt') -Value $b64 -NoNewline -Encoding ASCII
Set-Content -Path (Join-Path $klasor 'SIFRE-GUVENLI-YERDE-SAKLA.txt') -Encoding UTF8 -Value @"
Ailem Nerede? Android yükleme anahtarı
Dosya: upload-keystore.jks
Şifre (anahtar deposu ve anahtar): $sifre
Takma ad (alias): upload
Oluşturma: $(Get-Date -Format 'yyyy-MM-dd HH:mm')
"@
try { Set-Clipboard -Value $b64 } catch { }

Write-Host ''
Write-Host 'Anahtar hazır.' -ForegroundColor Green
Write-Host "Klasör: $klasor"
Write-Host ''
Write-Host 'GitHub > Settings > Secrets and variables > Actions > New repository secret ile şu 4 secret''ı girin:' -ForegroundColor Yellow
Write-Host '  ANDROID_KEYSTORE_BASE64   = ANDROID_KEYSTORE_BASE64.txt dosyasının içeriği (panoya kopyalandı, Ctrl+V)'
Write-Host "  ANDROID_KEYSTORE_PASSWORD = $sifre"
Write-Host '  ANDROID_KEY_ALIAS         = upload'
Write-Host "  ANDROID_KEY_PASSWORD      = $sifre"
Write-Host ''
Write-Host 'Sonra: upload-keystore.jks ve SIFRE-GUVENLI-YERDE-SAKLA.txt dosyalarını iki güvenli yere yedekleyin,' -ForegroundColor Yellow
Write-Host '       ANDROID_KEYSTORE_BASE64.txt dosyasını silin.' -ForegroundColor Yellow
Read-Host 'Kapatmak için Enter'
