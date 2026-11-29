# OpenRelax PC Care - PowerShell WinForms system care utility
# Modes: default = GUI | -AutoClean = headless scheduled cleanup | -SelfTest = read-only engine scan
# Test hooks (env): OPENRELAX_SMOKETEST=1|<seconds> auto-close, OPENRELAX_STRESS=<cycles> GUI stress run,
#                   OPENRELAX_TRAP_DIR=<folder> read Fotokapan data from a test folder
param(
    [switch]$AutoClean,
    [switch]$StartMinimized,
    [switch]$SelfTest,
    [switch]$TestMode,
    [string]$FixtureRoot,
    [string]$StateDir,
    [string]$VisualReportDir,
    [string]$UiAcceptanceReportDir,
    [switch]$ExitDuringWorkerTest
)

if ($AutoClean -and $SelfTest) { throw 'AutoClean and SelfTest cannot be combined.' }
if (($VisualReportDir -or $UiAcceptanceReportDir -or $ExitDuringWorkerTest) -and ($AutoClean -or $SelfTest)) { throw 'GUI test reports require GUI mode.' }

$script:AppVersion   = '2.4.0'
$script:AppEdition   = ''   # 'Preview' or similar for pre-release builds
$script:ScriptPath   = $PSCommandPath
$script:TestMode = [bool]$TestMode
if ($TestMode) {
    if (-not $FixtureRoot -or -not $StateDir) { throw 'TestMode requires FixtureRoot and StateDir.' }
    $FixtureRoot = [IO.Path]::GetFullPath($FixtureRoot)
    $StateDir = [IO.Path]::GetFullPath($StateDir)
    if (-not $StateDir.StartsWith($FixtureRoot.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Test state must be inside the fixture root.'
    }
    . (Join-Path $PSScriptRoot 'lib\OpenRelax.Core.ps1')
    Assert-TestFixture $FixtureRoot
    Assert-NoReparseAncestors $StateDir
    foreach ($reportDir in @($VisualReportDir,$UiAcceptanceReportDir)) {
        if ($reportDir) {
            if (-not (Test-PathWithin $reportDir $FixtureRoot)) { throw 'GUI test output must be inside the fixture root.' }
            Assert-NoReparseAncestors $reportDir
        }
    }
    $env:OPENRELAX_FIXTURE_ROOT = $FixtureRoot
}
if (-not $TestMode) {
    if ($StateDir) { throw 'StateDir requires TestMode.' }
    foreach ($key in 'OPENRELAX_FIXTURE_ROOT','OPENRELAX_TRAP_DIR','OPENRELAX_STRESS','OPENRELAX_STRESS_REPORT','OPENRELAX_SMOKETEST') { Remove-Item ('Env:\' + $key) -ErrorAction SilentlyContinue }
}
if (($VisualReportDir -or $UiAcceptanceReportDir) -and -not $TestMode) { throw 'GUI reports require TestMode.' }
if ($ExitDuringWorkerTest -and -not $TestMode) { throw 'Exit worker tests require TestMode.' }
$script:SettingsDir = if ($StateDir) { [IO.Path]::GetFullPath($StateDir) } else { Join-Path $env:APPDATA 'OpenRelax' }
$script:SettingsFile = Join-Path $script:SettingsDir 'settings.json'
$script:IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

#region 1. Settings and shared core
. (Join-Path $PSScriptRoot 'lib\OpenRelax.Core.ps1')
. (Join-Path $PSScriptRoot 'lib\OpenRelax.Engine.ps1')
. (Join-Path $PSScriptRoot 'lib\OpenRelax.Trap.ps1')
. (Join-Path $PSScriptRoot 'lib\OpenRelax.Sampler.ps1')
$settingsDocument = Read-SettingsDocument $script:SettingsFile
$script:Settings = $settingsDocument.Settings
$script:SettingsValid = $settingsDocument.Valid
$script:SettingsError = $settingsDocument.Error
if ($TestMode) { $script:Settings.autoBoost = $false }
#endregion

#region 2. Localization (TR / EN string table)
$script:Strings = @{
    tr = @{
        accessibleClose = 'Pencereyi kapat veya tepsiye küçült'
        accessibleMinimize = 'Pencereyi küçült'
        accessibleLog = 'Bakım işlem günlüğü'
        accessibleThreshold = 'Otomatik RAM işlemi eşiği'
        logExitPending = 'Aktif işlem ve servis geri yüklemesi tamamlanınca çıkılacak.'
        diskIncomplete = 'Analiz tamamlanamadı; erişilemeyen alanlar ve bağlantılar atlandı.'
        diskEmpty = 'Klasör boyutlarını görmek için Analiz Et düğmesini kullanın.'
        trapEmpty = 'Henüz sıçrama kaydı yok. Fotokapan açıkken eşik üstü CPU olayları burada görünür.'
        scanFailed = 'Tarama başarısız'
        scanIncomplete = 'Tarama eksik'
        nothingSelected = 'Önce bir bakım işlemi seçin.'
        optRam = 'Bakımda RAM çalışma setlerini daralt'
        optDns = 'Bakımda DNS önbelleğini temizle'
        confirmMaintenance = 'Bu işlemler uygulansın mı?'
        warnRecycle = 'Geri Dönüşüm Kutusu kalıcı boşaltılır; dosyalar geri alınamaz.'
        warnShader = 'Shader önbelleği yeniden oluşturulur; ilk açılış yavaşlayabilir.'
        warnWer = 'Hata raporları tanılama için gerekebilir.'
        warnWu = 'Windows Update servisleri geçici olarak durdurulur.'
        warnDevcache = 'Geliştirici paket önbellekleri silinir; paketler bir sonraki kurulumda yeniden indirilir.'
        logMaintenanceResult = 'Bakım: {0} · {1} dosya ({2}) · {3} atlanan · {4} hata'
        logRamResult = 'Net bellek değişimi: {0} (geçici); {1} süreç başarılı, {2} atlandı/hata.'
        navDash          = 'Panel'
        navSettings      = 'Ayarlar'
        navDisk          = 'Disk Analizi'
        ramTitle         = 'BELLEK (RAM) DURUMU'
        ramDesc          = 'Sistem bellek doluluğu ve kullanım detayları.'
        cpuTitle         = 'İŞLEMCİ (CPU) DALGASI'
        cpuDesc          = 'İşlemci Anlık Yük'
        sysTitle         = 'SİSTEM DETAYLARI'
        uptime           = 'Çalışma Süresi:'
        uptimeFmt        = '{0}g {1}s {2}d'
        procCount        = 'İşlem Sayısı:'
        junkFiles        = 'Geçici Dosya:'
        scanning         = 'Taranıyor...'
        calculating      = 'Hesaplanıyor...'
        cleanState       = 'Temiz'
        headerTitle      = 'Sistem Bakımı ve Temizlik'
        headerSub        = 'Seçili işlemleri gözden geçirin. Dosyalar yalnız onayınızdan sonra temizlenir.'
        btnOneClick      = 'Bakımı Gözden Geçir'
        btnCleaning      = 'Temizleniyor...'
        btnCleaningProgress = 'Temizleniyor · {0} dosya · {1}'
        statusAdmin      = 'Durum: Yönetici Modu'
        statusUser       = 'Durum: Kullanıcı Modu'
        statusBusy       = 'Durum: Çalışıyor...'
        autoBoost        = 'Oto RAM Boşalt:'
        limit            = 'Sınır:'
        cat_temp         = 'Geçici Dosyalar'
        cat_browser      = 'Tarayıcı Önbellekleri'
        cat_discord      = 'Discord Önbelleği'
        cat_shader       = 'GPU Shader Önbelleği'
        cat_wer          = 'Hata Raporları (WER)'
        cat_wu           = 'Windows Update Önbelleği'
        cat_gpusetup     = 'GPU Kurulum Kalıntıları'
        cat_devcache     = 'Geliştirici Önbellekleri (npm, pip, NuGet, Yarn)'
        cat_recycle      = 'Geri Dönüşüm Kutusu'
        cat_aicache       = 'AI Uygulaması Önbellekleri'
        warnAicache       = 'Yalnız seçili AI uygulamalarının yeniden oluşturulabilen önbellekleri temizlenir.'
        navTools          = 'Araçlar'
        toolsTitle        = 'BAKIM ARAÇLARI'
        toolsDuplicates   = 'Yinelenenler'
        toolsUpdates      = 'Güncellemeler'
        toolsUpdateDone   = 'WinGet güncelleme önizlemesi'
        toolsUpdateAbsent = 'Microsoft WinGet bu bilgisayarda kullanılamıyor.'
        toolsUpdateFailed = 'WinGet güncellemeleri listelerken hata verdi.'
        toolsUpdateTimed  = 'WinGet süre sınırında yanıt vermedi.'
        toolsUpdateOutput = 'WinGet güncelleme önizlemesi çıktısı'
        toolsCopyPath     = 'Yolu Kopyala'
        toolsCopyFailed   = 'Dosya yolu panoya kopyalanamadı.'
        toolsApps         = 'Uygulamalar'
        toolsStartup      = 'Başlangıç Öğeleri'
        toolsCancel       = 'Durdur'
        toolsCancelling   = 'Duruyor…'
        toolsIdle         = 'İçeriği aynı dosyaları bulun veya uygulama kayıtlarını inceleyin.'
        toolsPickFolder   = 'Taranacak klasörü seçin'
        toolsWorking      = 'Taranıyor…'
        toolsSuccess      = '{0:N0} sonuç'
        toolsPartial      = '{0:N0} sonuç · tarama eksik · {1:N0} öğe atlandı'
        toolsStopped      = '{0:N0} sonuç · tarama durduruldu'
        toolsFailed       = 'Tarama tamamlanamadı.'
        toolsList         = 'Bakım aracı sonuçları'
        toolsGroup        = 'Grup'
        toolsFile         = 'Dosya'
        toolsName         = 'Ad'
        toolsVersion      = 'Sürüm'
        toolsPublisher    = 'Yayıncı'
        toolsSource       = 'Kaynak'
        toolsScope        = 'Kapsam'
        toolsUser         = 'Kullanıcı'
        toolsMachine      = 'Bilgisayar'
        toolsStartupFolder = 'Başlangıç klasörü'
        toolsWinApps      = 'Uygulama Ayarları'
        toolsWinStartup   = 'Başlangıç Ayarları'
        toolsWinUpdate    = 'Windows Update'
        toolsSettingsFailed = 'Windows Ayarları açılamadı.'
        btnDiskFolder     = 'Klasör Seç'
        adminRequired    = '(yönetici gerekli)'
        settingsCats     = 'TEMİZLİK KATEGORİLERİ'
        settingsGeneral  = 'GENEL AYARLAR'
        settingsStats    = 'İSTATİSTİKLER'
        optCloseTray     = 'Kapatınca sistem tepsisine küçült'
        optStartup       = 'Windows ile başlat'
        optWeekly        = 'Haftalık otomatik temizlik (Pazar 12:00)'
        language         = 'Dil:'
        btnElevate       = 'Yönetici Olarak Yeniden Başlat'
        statTotal        = 'Toplam temizlenen:'
        statRuns         = 'Bakım sayısı:'
        statLast         = 'Son bakım:'
        never            = 'Henüz yok'
        diskTitle        = 'EN BÜYÜK KLASÖRLER'
        diskDesc         = 'Kullanıcı profilini analiz edin veya yerel klasör seçin.'
        diskTarget       = 'Taranan klasör: {0}'
        diskPartialTarget = 'Eksik analiz: {0}'
        btnAnalyze       = 'Analiz Et'
        analyzing        = 'Analiz...'
        colFolder        = 'Klasör'
        colSize          = 'Boyut'
        trayShow         = 'Göster'
        trayClean        = 'Bakım Yap'
        trayExit         = 'Çıkış'
        trayTrap         = 'Fotokapan'
        navTrap          = 'Fotokapan'
        trapTitle        = 'FOTOKAPAN · CPU SIÇRAMA KAYDEDİCİ'
        trapStRunning    = 'Çalışıyor'
        trapStStopped    = 'Durmuş'
        trapStMissing    = 'Kurulu değil'
        trapStUpdate     = 'Güncelleme var'
        trapDetail       = 'Son kontrol {0} · eşik %{1} · bu oturumda {2} sıçrama'
        trapDetailNone   = 'Açıkken, OpenRelax çalıştığı sürece CPU %85 üstünde kaldığında sorumluları arka planda kaydeder. Yönetici yetkisi gerekmez.'
        trapDetailLegacy = 'Eski arka plan görevi (SYSTEM) hâlâ kayıt alıyor; çift kayıt olmasın diye yerleşik kaydedici bekliyor. Eski görevi kaldırınca devralır.'
        trapStOff        = 'Kapalı'
        trapStStarting   = 'Başlatılıyor'
        trapStLegacy     = 'Eski görev çalışıyor'
        btnTrapOn        = 'Aç'
        btnTrapOff       = 'Kapat'
        logTrapOn        = 'Fotokapan açık: CPU sıçramaları arka planda kaydediliyor.'
        logTrapOff       = 'Fotokapan kapatıldı.'
        logPathRepaired  = 'Başlangıç kaydı ve haftalık görev bu klasöre yönlendirildi.'
        btnTrapInstall   = 'Kur / Güncelle'
        btnTrapRemove    = 'Eski görevi kaldır'
        btnTrapLog       = 'Klasörü aç'
        trapTopTitle     = 'EN SIK SORUMLULAR · SON 7 GÜN'
        trapRecentTitle  = 'SON SIÇRAMALAR'
        colProcess       = 'Süreç'
        colSpikes        = 'Sıçrama'
        colAvg           = 'Ort. pay'
        colLast          = 'Son'
        colTime          = 'Zaman'
        colDur           = 'Süre'
        colPeak          = 'Tepe'
        colCulprit       = 'Sorumlu'
        colNote          = 'Not'
        trapDrivers      = 'Atanamayan CPU (kesme/DPC, kapanmış süreçler)'
        trapNoteScan     = 'Defender taraması'
        trapNoteRealtime = 'Defender gerçek zamanlı'
        trapNoteScheduled = 'zamanlanmış görev'
        trapPageSummary  = 'Özet'
        trapPageRecords  = 'Kayıtlar'
        trapDiagTitle    = 'TEŞHİS · SON 7 GÜN'
        trapHoursTitle   = 'SAATE GÖRE DAĞILIM'
        btnTrapExport    = 'Raporu kaydet'
        optTrapNotify    = 'CPU sıçramalarını bildir'
        optTrapCmd       = 'Komut satırlarını kaydet (maskeli)'
        logTrapCmdChanged = 'Komut satırı kaydı hemen geçerli. Maskeleme her gizli bilgiyi yakalayamaz; kayıtlar yalnızca sizin profil klasörünüzde kalır.'
        trapBalloonTitle = 'OpenRelax · Fotokapan'
        trapBalloon      = 'CPU sıçraması {0}: {1} (%{2})'
        logTrapReportSaved = 'Rapor kaydedildi: {0}'
        trapStOutdated   = 'Güncelleme var'
        reportTitle      = 'OpenRelax Fotokapan raporu'
        reportGenerated  = 'Oluşturma: {0} · OpenRelax {1}'
        reportStatus     = 'Durum: {0} · eşik %{1}'
        reportDiagnosis  = 'Teşhis (son 7 gün)'
        reportTop        = 'En sık sorumlular'
        reportRecent     = 'Sıçramalar'
        diag_defender_scan = 'Sıçramaların %{0} kadarı Defender taramasından. Zamanlanmış ve elle başlatılan taramaları bilgisayarı kullanmadığınız saatlere alın.'
        diag_defender_rt = 'Sıçramaların %{0} kadarı Defender''ın gerçek zamanlı taramasından; en çok taranan klasör: {2}. Güvendiğiniz bir çalışma klasörüyse yalnızca o klasör için dar bir istisna düşünün.'
        diag_drivers     = 'Sıçramaların %{0} kadarında yük ölçülmüş kesme/DPC süresi: sürücü kaynaklı. Ekran kartı, ağ ve ses sürücülerini güncelleyin; LatencyMon ile hangi sürücü olduğunu doğrulayın.'
        trapDpc          = 'Sürücüler (ölçülmüş kesme/DPC)'
        diag_unattributed = 'Sıçramaların %{0} kadarında yük kaydedilen hiçbir sürece ait değil: kesmeler/DPC (sürücüler) ya da hemen kapanan süreçler olabilir. Sürücüden şüpheleniyorsanız LatencyMon ile doğrulayın.'
        diag_game        = 'Sıçramaların %{0} kadarı oyunlardan ({1}); oyun sırasında beklenen bir yük.'
        diag_devtools    = 'Sıçramaların %{0} kadarı geliştirici/AI araçlarından ({1}). Ağır derleme ve ajan görevlerini zamanlayın veya paralel iş sayısını sınırlayın; hangi betik olduğunu görmek için komut satırı kaydını açın.'
        diag_browser     = 'Sıçramaların %{0} kadarı tarayıcıdan ({1}). Ağır sekme ve uzantıları tarayıcının görev yöneticisinde (Shift+Esc) bulun.'
        diag_windows     = 'Sıçramaların %{0} kadarı Windows hizmetlerinden ({1}); güncelleme, dizinleme veya bakım görevleri olabilir.'
        diag_other       = 'Sıçramaların %{0} kadarı {1} kaynaklı.'
        diag_scheduled   = '{3} sıçrama zamanlanmış bir görevle başladı (en sık: {1}). Görev Zamanlayıcı''da çalışma saatlerini kontrol edin.'
        diag_none        = 'Son 7 günde kayıtlı sıçrama yok.'
        diagUnknownFolder = 'henüz bilinmiyor'
        trapCut          = 'kesildi'
        trapOngoing      = 'sürüyor'
        trapSec          = '{0} sn'
        trapConfirmRemove = 'Eski Fotokapan arka plan görevi (SYSTEM) kaldırılsın mı? Yönetici onayı istenir; kayıtları silinmez ve okunmaya devam eder.'
        trapNoLog        = 'Henüz fotokapan logu yok.'
        logTrapInstallStart = 'Fotokapan kuruluyor...'
        logTrapRemoveStart  = 'Fotokapan kaldırılıyor...'
        logTrapInstalled = 'Fotokapan kuruldu ve çalışıyor.'
        logTrapRemoved   = 'Fotokapan kaldırıldı (kayıtlar duruyor).'
        logTrapFailed    = 'Fotokapan işlemi başarısız (çıkış kodu {0}).'
        logTrapCancelled = 'Yönetici izni verilmedi, işlem iptal edildi.'
        logTrapNoScript  = 'fotokapan.ps1 OpenRelax klasöründe bulunamadı.'
        diskProgress     = 'Taranıyor · {0} klasör · {1}'
        diskRootFiles    = '(kök dosyalar)'
        trayBalloon      = 'OpenRelax arka planda çalışmaya devam ediyor. Çıkmak için tepsi simgesine sağ tıklayın.'
        logStart         = 'Sistem taraması başlatıldı...'
        logAdminOn       = 'Yönetici yetkileri aktif (Tam Sistem Temizliği).'
        logAdminOff      = 'Normal yetkiler ile çalışıyor (bazı sistem alanları atlanır).'
        logScanDone      = 'Tarama bitti: {0} dosya ({1}) temizlenebilir.'
        logScanAdminExtra= 'Ek {0} için yönetici yetkisi gerekiyor.'
        logCleanStart    = 'Geçici dosyalar temizleniyor...'
        logCleanDone     = 'Temizlik tamamlandı: {0} dosya silindi ({1}).'
        logRamStart      = 'Bellek (RAM) optimizasyonu başlatıldı...'
        logRamDone       = 'RAM boşaltıldı: {0} geçici olarak geri kazanıldı.'
        logRamNone       = 'Ölçülen net kullanılabilir bellek değişimi yok.'
        logRamSkipped    = 'Ön plandaki uygulama, o an çalışan ve küçük süreçler dahil {0} süreç daraltılmadı.'
        logRecycleDone   = 'Geri Dönüşüm Kutusu boşaltıldı.'
        logDnsDone       = 'DNS önbelleği temizlendi.'
        logAllDone       = 'Tüm bakım işlemleri tamamlandı!'
        logAutoBoost     = 'RAM %{0} eşiğini aştı - otomatik boşaltma yapılıyor.'
        logWuStopped     = 'Windows Update servisi geçici olarak durduruldu.'
        logWuStarted     = 'Windows Update servisi yeniden başlatıldı.'
        logMaintStart    = 'Tek Tık Bakım başlatıldı...'
        logError         = 'Hata: {0}'
        logBusy          = 'Devam eden bir işlem var, lütfen bekleyin.'
        logTaskTimeout   = 'İlerleme durdu. İşçinin iptal edilmesi bekleniyor.'
        logDiskStart     = 'Klasör boyutları hesaplanıyor...'
        logDiskDone      = 'Analiz bitti: {0} klasör tarandı.'
        logTaskCreated   = 'Haftalık temizlik görevi oluşturuldu.'
        logTaskRemoved   = 'Haftalık temizlik görevi kaldırıldı.'
        logTaskError     = 'Zamanlanmış görev işlemi başarısız: {0}'
        logStartupOn     = 'Windows başlangıcına eklendi.'
        logStartupOff    = 'Windows başlangıcından kaldırıldı.'
        logTickError     = 'İzleme hatası: {0}'
        logStats         = 'Bugüne kadar toplam {0} temizlendi ({1} bakım).'
        logCpuFail       = 'CPU ölçümü geçici olarak alınamadı. {0}'
        logElevateFail   = 'Yönetici olarak başlatma iptal edildi.'
    }
    en = @{
        accessibleClose = 'Close window or minimize to tray'
        accessibleMinimize = 'Minimize window'
        accessibleLog = 'Maintenance activity log'
        accessibleThreshold = 'Automatic RAM threshold'
        logExitPending = 'Exiting after the active operation and service restoration finish.'
        diskIncomplete = 'Analysis incomplete; inaccessible entries and links were skipped.'
        diskEmpty = 'Use Analyze to measure folder sizes.'
        trapEmpty = 'No spikes recorded yet. While the Spike Trap is on, sustained CPU spikes appear here.'
        scanFailed = 'Scan failed'
        scanIncomplete = 'Scan incomplete'
        nothingSelected = 'Select a maintenance operation first.'
        optRam = 'Trim RAM working sets during maintenance'
        optDns = 'Clear DNS cache during maintenance'
        confirmMaintenance = 'Apply these operations?'
        warnRecycle = 'The Recycle Bin will be emptied permanently; files cannot be restored.'
        warnShader = 'Shader caches rebuild; the next launch may be slower.'
        warnWer = 'Error reports may be needed for diagnostics.'
        warnWu = 'Windows Update services will be stopped temporarily.'
        warnDevcache = 'Developer package caches are removed; packages are downloaded again on the next install.'
        logMaintenanceResult = 'Maintenance: {0} · {1} files ({2}) · {3} skipped · {4} errors'
        logRamResult = 'Net memory change: {0} (temporary); {1} processes succeeded, {2} skipped/failed.'
        navDash          = 'Dashboard'
        navSettings      = 'Settings'
        navDisk          = 'Disk Analysis'
        ramTitle         = 'MEMORY (RAM) STATUS'
        ramDesc          = 'System memory load and usage details.'
        cpuTitle         = 'CPU WAVE'
        cpuDesc          = 'Current CPU Load'
        sysTitle         = 'SYSTEM DETAILS'
        uptime           = 'Uptime:'
        uptimeFmt        = '{0}d {1}h {2}m'
        procCount        = 'Processes:'
        junkFiles        = 'Junk Files:'
        scanning         = 'Scanning...'
        calculating      = 'Calculating...'
        cleanState       = 'Clean'
        headerTitle      = 'System Maintenance & Cleanup'
        headerSub        = 'Review selected operations. Files are cleaned only after your confirmation.'
        btnOneClick      = 'Review Maintenance'
        btnCleaning      = 'Cleaning...'
        btnCleaningProgress = 'Cleaning · {0} files · {1}'
        statusAdmin      = 'Status: Administrator Mode'
        statusUser       = 'Status: User Mode'
        statusBusy       = 'Status: Working...'
        autoBoost        = 'Auto RAM Boost:'
        limit            = 'Limit:'
        cat_temp         = 'Temp Files'
        cat_browser      = 'Browser Caches'
        cat_discord      = 'Discord Cache'
        cat_shader       = 'GPU Shader Cache'
        cat_wer          = 'Error Reports (WER)'
        cat_wu           = 'Windows Update Cache'
        cat_gpusetup     = 'GPU Installer Leftovers'
        cat_devcache     = 'Developer Caches (npm, pip, NuGet, Yarn)'
        cat_recycle      = 'Recycle Bin'
        cat_aicache       = 'AI App Caches'
        warnAicache       = 'Only regenerable caches from supported AI apps are cleaned.'
        navTools          = 'Tools'
        toolsTitle        = 'MAINTENANCE TOOLS'
        toolsDuplicates   = 'Duplicate Files'
        toolsUpdates      = 'App Updates'
        toolsUpdateDone   = 'WinGet update preview'
        toolsUpdateAbsent = 'Microsoft WinGet is unavailable on this computer.'
        toolsUpdateFailed = 'WinGet could not list available updates.'
        toolsUpdateTimed  = 'WinGet did not finish within the time limit.'
        toolsUpdateOutput = 'WinGet update preview output'
        toolsCopyPath     = 'Copy Path'
        toolsCopyFailed   = 'Could not copy the file path.'
        toolsApps         = 'Installed Apps'
        toolsStartup      = 'Startup Items'
        toolsCancel       = 'Stop'
        toolsCancelling   = 'Stopping…'
        toolsIdle         = 'Find files with identical contents or inspect app registrations.'
        toolsPickFolder   = 'Select a folder to scan'
        toolsWorking      = 'Scanning…'
        toolsSuccess      = '{0:N0} results'
        toolsPartial      = '{0:N0} results · incomplete scan · {1:N0} items skipped'
        toolsStopped      = '{0:N0} results · scan stopped'
        toolsFailed       = 'The scan could not be completed.'
        toolsList         = 'Maintenance tool results'
        toolsGroup        = 'Group'
        toolsFile         = 'File'
        toolsName         = 'Name'
        toolsVersion      = 'Version'
        toolsPublisher    = 'Publisher'
        toolsSource       = 'Source'
        toolsScope        = 'Scope'
        toolsUser         = 'User'
        toolsMachine      = 'Machine'
        toolsStartupFolder = 'Startup folder'
        toolsWinApps      = 'App Settings'
        toolsWinStartup   = 'Startup Settings'
        toolsWinUpdate    = 'Windows Update'
        toolsSettingsFailed = 'Windows Settings could not be opened.'
        btnDiskFolder     = 'Select Folder'
        adminRequired    = '(admin required)'
        settingsCats     = 'CLEANUP CATEGORIES'
        settingsGeneral  = 'GENERAL SETTINGS'
        settingsStats    = 'STATISTICS'
        optCloseTray     = 'Minimize to tray on close'
        optStartup       = 'Run at Windows startup'
        optWeekly        = 'Weekly automatic cleanup (Sun 12:00)'
        language         = 'Language:'
        btnElevate       = 'Restart as Administrator'
        statTotal        = 'Total cleaned:'
        statRuns         = 'Maintenance runs:'
        statLast         = 'Last cleanup:'
        never            = 'Not yet'
        diskTitle        = 'LARGEST FOLDERS'
        diskDesc         = 'Analyze your user profile or choose a local folder.'
        diskTarget       = 'Scanned folder: {0}'
        diskPartialTarget = 'Incomplete analysis: {0}'
        btnAnalyze       = 'Analyze'
        analyzing        = 'Analyzing...'
        colFolder        = 'Folder'
        colSize          = 'Size'
        trayShow         = 'Show'
        trayClean        = 'Run Maintenance'
        trayExit         = 'Exit'
        trayTrap         = 'Spike Trap'
        navTrap          = 'Spike Trap'
        trapTitle        = 'SPIKE TRAP · CPU SPIKE RECORDER'
        trapStRunning    = 'Running'
        trapStStopped    = 'Stopped'
        trapStMissing    = 'Not installed'
        trapStUpdate     = 'Update available'
        trapDetail       = 'Last check {0} · threshold {1}% · {2} spikes this session'
        trapDetailNone   = 'When on, it records the culprits in the background whenever CPU stays above 85% while OpenRelax runs. No administrator rights needed.'
        trapDetailLegacy = 'The old background task (SYSTEM) is still recording; the built-in recorder waits so spikes are not logged twice. Remove the old task and it takes over.'
        trapStOff        = 'Off'
        trapStStarting   = 'Starting'
        trapStLegacy     = 'Old task running'
        btnTrapOn        = 'Turn on'
        btnTrapOff       = 'Turn off'
        logTrapOn        = 'Spike Trap on: CPU spikes are recorded in the background.'
        logTrapOff       = 'Spike Trap turned off.'
        logPathRepaired  = 'The startup entry and weekly task now point to this folder.'
        btnTrapInstall   = 'Install / Update'
        btnTrapRemove    = 'Remove old task'
        btnTrapLog       = 'Open folder'
        trapTopTitle     = 'TOP CULPRITS · LAST 7 DAYS'
        trapRecentTitle  = 'RECENT SPIKES'
        colProcess       = 'Process'
        colSpikes        = 'Spikes'
        colAvg           = 'Avg share'
        colLast          = 'Last'
        colTime          = 'Time'
        colDur           = 'Duration'
        colPeak          = 'Peak'
        colCulprit       = 'Culprit'
        colNote          = 'Note'
        trapDrivers      = 'Unattributed CPU (interrupts/DPC, exited processes)'
        trapNoteScan     = 'Defender scan'
        trapNoteRealtime = 'Defender real-time'
        trapNoteScheduled = 'scheduled task'
        trapPageSummary  = 'Summary'
        trapPageRecords  = 'Records'
        trapDiagTitle    = 'DIAGNOSIS · LAST 7 DAYS'
        trapHoursTitle   = 'BY HOUR OF DAY'
        btnTrapExport    = 'Save report'
        optTrapNotify    = 'Notify on CPU spikes'
        optTrapCmd       = 'Record command lines (masked)'
        logTrapCmdChanged = 'Command-line recording applies immediately. Masking cannot catch every secret; records stay in your own profile folder.'
        trapBalloonTitle = 'OpenRelax · Spike Trap'
        trapBalloon      = 'CPU spike at {0}: {1} ({2}%)'
        logTrapReportSaved = 'Report saved: {0}'
        trapStOutdated   = 'Update available'
        reportTitle      = 'OpenRelax Spike Trap report'
        reportGenerated  = 'Generated {0} · OpenRelax {1}'
        reportStatus     = 'Status: {0} · threshold {1}%'
        reportDiagnosis  = 'Diagnosis (last 7 days)'
        reportTop        = 'Top culprits'
        reportRecent     = 'Spikes'
        diag_defender_scan = 'Defender scans cause about {0}% of the spikes. Move scheduled and manual scans to hours when the PC is idle.'
        diag_defender_rt = 'About {0}% come from Defender''s real-time scanning; most-scanned folder: {2}. If you trust that working folder, consider a narrow exclusion for it alone.'
        diag_drivers     = 'In about {0}% the load is measured interrupt/DPC time: a driver. Update graphics, network and audio drivers; confirm which one with LatencyMon.'
        trapDpc          = 'Drivers (measured interrupt/DPC)'
        diag_unattributed = 'In about {0}% the load belongs to no recorded process: interrupts/DPC (drivers) or processes that exited at once. If you suspect a driver, confirm with LatencyMon.'
        diag_game        = 'About {0}% come from games ({1}) - expected while playing.'
        diag_devtools    = 'About {0}% come from developer/AI tools ({1}). Schedule heavy builds and agent jobs or limit their parallelism; turn on command-line recording to see which script it is.'
        diag_browser     = 'About {0}% come from the browser ({1}). Find heavy tabs and extensions in its task manager (Shift+Esc).'
        diag_windows     = 'About {0}% come from Windows services ({1}): updates, indexing or maintenance.'
        diag_other       = 'About {0}% come from {1}.'
        diag_scheduled   = '{3} spikes started from a scheduled task (most often {1}). Check its times in Task Scheduler.'
        diag_none        = 'No spikes recorded in the last 7 days.'
        diagUnknownFolder = 'not known yet'
        trapCut          = 'cut off'
        trapOngoing      = 'ongoing'
        trapSec          = '{0} s'
        trapConfirmRemove = 'Remove the old Spike Trap background task (SYSTEM)? Administrator approval is requested; its records are kept and still read.'
        trapNoLog        = 'No Spike Trap log yet.'
        logTrapInstallStart = 'Installing Spike Trap...'
        logTrapRemoveStart  = 'Removing Spike Trap...'
        logTrapInstalled = 'Spike Trap installed and running.'
        logTrapRemoved   = 'Spike Trap removed (logs kept).'
        logTrapFailed    = 'Spike Trap action failed (exit code {0}).'
        logTrapCancelled = 'Administrator permission was not granted; cancelled.'
        logTrapNoScript  = 'fotokapan.ps1 was not found next to OpenRelax.'
        diskProgress     = 'Scanning · {0} folders · {1}'
        diskRootFiles    = '(root files)'
        trayBalloon      = 'OpenRelax keeps running in the background. Right-click the tray icon to exit.'
        logStart         = 'System scan started...'
        logAdminOn       = 'Administrator privileges active (full system cleanup).'
        logAdminOff      = 'Running without admin rights (some system areas are skipped).'
        logScanDone      = 'Scan finished: {0} files ({1}) cleanable.'
        logScanAdminExtra= 'An additional {0} requires administrator rights.'
        logCleanStart    = 'Cleaning junk files...'
        logCleanDone     = 'Cleanup finished: {0} files deleted ({1}).'
        logRamStart      = 'RAM optimization started...'
        logRamDone       = 'RAM trimmed: {0} temporarily reclaimed.'
        logRamNone       = 'No net change in measured available memory.'
        logRamSkipped    = '{0} processes were left alone (the foreground app, busy and small processes).'
        logRecycleDone   = 'Recycle Bin emptied.'
        logDnsDone       = 'DNS cache flushed.'
        logAllDone       = 'All maintenance tasks finished!'
        logAutoBoost     = 'RAM exceeded the {0}% threshold - auto boosting.'
        logWuStopped     = 'Windows Update service temporarily stopped.'
        logWuStarted     = 'Windows Update service restarted.'
        logMaintStart    = 'One-click maintenance started...'
        logError         = 'Error: {0}'
        logBusy          = 'A task is already running, please wait.'
        logTaskTimeout   = 'Progress stopped. Waiting for worker cancellation to finish.'
        logDiskStart     = 'Calculating folder sizes...'
        logDiskDone      = 'Analysis finished: {0} folders scanned.'
        logTaskCreated   = 'Weekly cleanup task registered.'
        logTaskRemoved   = 'Weekly cleanup task removed.'
        logTaskError     = 'Scheduled task operation failed: {0}'
        logStartupOn     = 'Added to Windows startup.'
        logStartupOff    = 'Removed from Windows startup.'
        logTickError     = 'Monitor error: {0}'
        logStats         = '{0} cleaned so far across {1} maintenance runs.'
        logCpuFail       = 'CPU usage is temporarily unavailable. {0}'
        logElevateFail   = 'Elevation was cancelled.'
    }
}

function T {
    param([string]$Key)
    $lang = $script:Settings.language
    $tbl = $script:Strings[$lang]
    if (-not $tbl) { $tbl = $script:Strings['tr'] }
    $v = $tbl[$Key]
    if (-not $v) { $v = $script:Strings['tr'][$Key] }
    if (-not $v) { $v = $Key }
    return $v
}
#endregion

#region 3. Cleaning engine (lib\OpenRelax.Engine.ps1 - also injected into background runspaces)
# Serialized engine source, injected into every background runspace so the
# worker and the UI share a single implementation.
$script:EngineCode = ''
foreach ($fnName in 'Format-Bytes', 'Get-AiCacheTargets', 'Get-JunkCategories', 'Test-PathWithin', 'Assert-NoReparseAncestors', 'Assert-CleanupPath', 'Get-SafeTreeEntries', 'Invoke-JunkWalk', 'Measure-JunkPaths', 'Get-RecycleBinInfo', 'Remove-JunkPaths', 'Wait-ServiceState', 'Invoke-WindowsUpdateCacheCleanup', 'Select-TrimTargets', 'Invoke-RamTrim', 'Invoke-Maintenance') {
    $script:EngineCode += "function $fnName {`n" + (Get-Command $fnName).Definition + "`n}`n"
}
# The embedded Fotokapan sampler's runspace gets only what it needs.
$script:SamplerCode = ''
foreach ($fnName in 'Protect-CommandLine', 'Test-ScheduledParent', 'Read-ProcessCpuSample', 'Measure-ProcessCpu', 'New-SpikeTracker', 'Step-SpikeTracker', 'Round-Share', 'New-SpikeRecord', 'Add-TrapRecord', 'Set-TrapHeartbeat') {
    $script:SamplerCode += "function $fnName {`n" + (Get-Command $fnName).Definition + "`n}`n"
}
#endregion

#region 4. Background task scripts (run inside worker runspaces)
# Each receives ($Sync, $Opt). Logs are queued as hashtables and rendered by the
# UI pump timer; results land in $Sync.<X>Result fields.
$script:ScanTaskCode = @'
param($Sync, $Opt)
try {
    $cats = Get-JunkCategories
    $results = @{}
    $totalSize = [long]0; $totalCount = [long]0; $lockedSize = [long]0; $partial = $false; $errors = @()
    foreach ($cat in $cats) {
        $Sync.Step = $cat.Key
        if ($cat.ContainsKey('Warnings')) { $errors += @($cat.Warnings) }
        if ($cat.Key -eq 'recycle') {
            $info = Get-RecycleBinInfo
            $results[$cat.Key] = @{ Size = $info.Size; Count = $info.Count }
            $totalSize += $info.Size; $totalCount += $info.Count
        } else {
            $m = Measure-JunkPaths -Paths $cat.Paths -IsAdmin:$Opt.IsAdmin -BudgetSec 6
            $results[$cat.Key] = @{ Size = $m.Size; Count = $m.Count }
            $totalSize += $m.Size; $totalCount += $m.Count; $lockedSize += $m.LockedSize
            if ($m.Partial) { $partial = $true }
            $errors += @($m.Errors)
        }
    }
    $Sync.ScanResult = @{ Categories = $results; TotalSize = $totalSize; FileCount = $totalCount; LockedSize = $lockedSize; Partial = $partial; Status = $(if ($errors.Count -or $partial) { 'Partial' } else { 'Success' }); Errors = @($errors) }
} catch {
    $Sync.Log.Enqueue(@{ Text = "Scan error: $($_.Exception.Message)"; Type = 'error' })
    $Sync.ScanResult = @{ Categories = @{}; TotalSize = 0; FileCount = 0; LockedSize = 0; Status = 'Failed'; Errors = @($_.Exception.Message) }
}
'@

$script:CleanTaskCode = @'
param($Sync, $Opt)
# Invoke-JunkWalk adds to CleanDone/CleanBytes as it deletes; the pump shows them live.
# Progress goes off before the result, so the pump never shows a stale count after it.
$Sync.CleanDone = [long]0; $Sync.CleanBytes = [long]0; $Sync.Cleaning = $true
try {
    $result = Invoke-Maintenance $Opt
    $Sync.Cleaning = $false
    $Sync.CleanResult = $result
} catch {
    $Sync.Cleaning = $false
    $Sync.CleanResult = @{ Bytes = 0; Count = 0; Skipped = 0; Errors = @($_.Exception.Message); Status = 'Failed'; Ram = $null }
} finally { $Sync.Cleaning = $false }
'@

$script:RamTaskCode = @'
param($Sync, $Opt)
try {
    $ram = Invoke-RamTrim
    $Sync.RamResult = $ram
} catch {
    $Sync.Log.Enqueue(@{ Text = "RAM task error: $($_.Exception.Message)"; Type = 'error' })
    $Sync.RamResult = @{ Saved = 0; Success = 0; Fail = 1 }
}
'@

$script:DiskTaskCode = @'
param($Sync, $Opt)
try {
    # One bounded read-only walk with per-folder totals instead of a walk per folder.
    # Files directly in the target get their own row (empty name, RootFiles).
    if ($Opt.Target -notmatch '^[A-Za-z]:[\\/]') { throw 'Disk analysis requires an absolute local folder.' }
    $target = [IO.Path]::GetFullPath($Opt.Target)
    $root = [IO.Path]::GetPathRoot($target)
    if ([IO.DriveInfo]::new($root).DriveType -notin @('Fixed','Removable','CDRom','Ram') -or
        $target.Substring($root.Length).Contains(':') -or -not [IO.Directory]::Exists($target)) {
        throw 'The selected local folder is unavailable.'
    }
    $Sync.DiskRunning = $true
    $w = Invoke-JunkWalk -Root $target -ByTopFolder -BudgetMs 90000
    $Sync.DiskRunning = $false
    $rows = foreach ($k in @($w.Folders.Keys)) { @{ Name = [string]$k; Size = [long]$w.Folders[$k]; Partial = [bool]$w.Partial; RootFiles = ([string]$k -eq '') } }
    $top = @($rows | Sort-Object -Property @{ Expression = { $_.Size } } -Descending | Select-Object -First 10)
    $partial = $w.Partial -or $w.Skipped -or $w.ErrorCount
    $Sync.DiskResult = @{ Target = $target; Rows = $top; Count = $w.Folders.Count; Status = $(if ($partial) { 'Partial' } else { 'Success' }); Errors = @($w.Errors); Skipped = $w.Skipped }
} catch {
    $Sync.DiskRunning = $false
    $Sync.DiskResult = @{ Target = $Opt.Target; Rows = @(); Count = 0; Status = 'Failed'; Errors = @($_.Exception.Message); Skipped = 0 }
}
'@

$script:ToolsTaskCode = @'
param($Sync, $Opt)
try {
    if ($Opt.Kind -eq 'Duplicates') {
        . (Join-Path $Opt.LibraryDir 'OpenRelax.Duplicates.ps1')
        $result = Find-OpenRelaxDuplicates -Root $Opt.Target -Cancel {
            $Sync.Beat = [DateTime]::UtcNow
            return [bool]$Sync.CancelTools
        }
    } elseif ($Opt.TestMode) {
        $result = @{ Status = 'Success'; Rows = @(); Skipped = 0; UpdateState = 'Unavailable' }
    } else {
        . (Join-Path $Opt.LibraryDir 'OpenRelax.Inventory.ps1')
        $result = if ($Opt.Kind -eq 'Updates') { Get-OpenRelaxAppUpdatePreview } else { Get-OpenRelaxInventory -Kind $Opt.Kind }
    }
} catch {
    $result = @{ Status = 'Failed'; Rows = @(); Skipped = 0 }
}
$result.Kind = $Opt.Kind
$Sync.ToolsResult = $result
'@

# Embedded Fotokapan: samples CPU while OpenRelax runs (no administrator
# rights). Calm: three Processor(_Total) counters every IntervalSec. A spike:
# a PDH snapshot of every process at its first hot sample and at capture.
# Stops within ~200 ms of $Sync.TrapStop; an open spike gets its end record.
$script:TrapSamplerCode = @'
param($Sync, $Opt)
try { [System.Threading.Thread]::CurrentThread.Priority = [System.Threading.ThreadPriority]::AboveNormal } catch {}
$interval = [Math]::Max(1, [int]$Opt.IntervalSec)
$cores = [Environment]::ProcessorCount
$total = $null; $dpc = $null; $irq = $null
$state = New-SpikeTracker ([int]$Opt.Threshold) ([int]$Opt.SustainSec) $interval
$burst = $null; $hotSum = 0.0; $hotCount = 0; $dpcSum = 0.0; $irqSum = 0.0
$lastBeat = [datetime]::MinValue; $lastCpu = 0.0
function Write-SamplerBeat {
    Set-TrapHeartbeat $Opt.Dir ([ordered]@{ t = (Get-Date).ToString('s'); cpu = [int]$lastCpu; spikes = $state.Spikes; inSpike = $state.InSpike
        threshold = [int]$Opt.Threshold; version = [string]$Opt.Version; mode = 'embedded'; pid = $PID })
}
function Get-SpikeProcesses($Rows) {
    # Names, parents and command lines of the top processes and their parents.
    $info = @{}
    $ids = @($Rows | Select-Object -First 5 | ForEach-Object { [int]$_.Pid })
    foreach ($round in 1..2) {
        $want = @($ids | Where-Object { $_ -gt 0 -and -not $info.ContainsKey($_) })
        if (-not $want.Count) { break }
        $filter = ($want | ForEach-Object { 'ProcessId=' + $_ }) -join ' OR '
        foreach ($w in @(Get-CimInstance Win32_Process -Filter $filter -Property ProcessId, ParentProcessId, Name, CommandLine -ErrorAction SilentlyContinue)) {
            $info[[int]$w.ProcessId] = @{ Name = [string]$w.Name; ParentPid = [int]$w.ParentProcessId; CommandLine = [string]$w.CommandLine }
        }
        $ids = @($info.Values | ForEach-Object { [int]$_.ParentPid })
    }
    return $info
}
function Get-DefenderMode($Rows) {
    $busy = @($Rows | Select-Object -First 3 | Where-Object { $_.Instance -like 'MsMpEng*' -and $_.Pct -ge 10 })
    if (-not $busy.Count) { return $null }
    # On-demand scans log 1000 on start and 1001/1002 on end; a pending 1000 means a scan.
    try {
        $e = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Windows Defender/Operational'; Id = 1000, 1001, 1002 } -MaxEvents 1 -ErrorAction Stop
        if ($e.Id -eq 1000) { return 'scan' }
    } catch {}
    return 'realtime'
}
function Write-SpikeCapture([string]$Kind) {
    $after = Read-ProcessCpuSample
    $rows = @(Measure-ProcessCpu $script:burst $after $cores)
    $avgTotal = $lastCpu; if ($script:hotCount) { $avgTotal = $script:hotSum / $script:hotCount }
    $avgDpc = 0.0; $avgIrq = 0.0
    if ($script:hotCount) { $avgDpc = $script:dpcSum / $script:hotCount; $avgIrq = $script:irqSum / $script:hotCount }
    Set-Variable -Name RecordCommandLines -Scope Global -Value ([bool]$Sync.TrapRecordCmd)
    $record = New-SpikeRecord $Kind $script:burst.At ($after.At - $script:burst.At).TotalSeconds $avgTotal $rows (Get-SpikeProcesses $rows) $avgDpc $avgIrq
    $record.defender = Get-DefenderMode $rows
    Add-TrapRecord $Opt.Dir $record
    # The next capture of a long spike measures from here.
    $script:burst = $after; $script:hotSum = 0.0; $script:hotCount = 0; $script:dpcSum = 0.0; $script:irqSum = 0.0
}
try {
    $total = New-Object System.Diagnostics.PerformanceCounter('Processor', '% Processor Time', '_Total')
    $dpc = New-Object System.Diagnostics.PerformanceCounter('Processor', '% DPC Time', '_Total')
    $irq = New-Object System.Diagnostics.PerformanceCounter('Processor', '% Interrupt Time', '_Total')
    [void]$total.NextValue(); [void]$dpc.NextValue(); [void]$irq.NextValue()
    [void](Read-ProcessCpuSample)   # the first PDH read of a session is slow; warm it up before a spike needs it
    Add-TrapRecord $Opt.Dir ([ordered]@{ t = (Get-Date).ToString('s'); kind = 'monitor'; version = [string]$Opt.Version; threshold = [int]$Opt.Threshold; pid = $PID; mode = 'embedded' })
    $next = (Get-Date).AddSeconds($interval)
    while (-not $Sync.TrapStop) {
        Start-Sleep -Milliseconds 200
        $now = Get-Date
        if ($now -lt $next) { continue }
        $next = $now.AddSeconds($interval)
        try {
            $lastCpu = [Math]::Min(100, [double]$total.NextValue())
            $d = [double]$dpc.NextValue(); $i = [double]$irq.NextValue()
            $Sync.TrapBeat = [DateTime]::UtcNow
            $action = Step-SpikeTracker $state $lastCpu $now
            switch ($action) {
                'arm'     { $script:burst = Read-ProcessCpuSample; $script:hotSum = $lastCpu; $script:hotCount = 1; $script:dpcSum = $d; $script:irqSum = $i }
                'start'   { $script:hotSum += $lastCpu; $script:hotCount++; $script:dpcSum += $d; $script:irqSum += $i; Write-SpikeCapture 'start' }
                'ongoing' { Write-SpikeCapture 'ongoing' }
                'end'     { Add-TrapRecord $Opt.Dir ([ordered]@{ t = $now.ToString('s'); kind = 'end'; durationSec = [int]($now - $state.SpikeStart).TotalSeconds; peak = [int][Math]::Round($state.Peak) }); $script:burst = $null }
                default {
                    if ($state.InSpike) { $script:hotSum += $lastCpu; $script:hotCount++; $script:dpcSum += $d; $script:irqSum += $i }
                    elseif ($state.Above -gt 0) { $script:hotSum += $lastCpu; $script:hotCount++; $script:dpcSum += $d; $script:irqSum += $i }
                    else { $script:burst = $null }
                }
            }
            if (($now - $lastBeat).TotalSeconds -ge 60) { $lastBeat = $now; Write-SamplerBeat }
        } catch {
            $Sync.TrapError = $_.Exception.Message
        }
    }
} catch {
    $Sync.TrapError = $_.Exception.Message
} finally {
    try {
        if ($state.InSpike) {
            $now = Get-Date
            Add-TrapRecord $Opt.Dir ([ordered]@{ t = $now.ToString('s'); kind = 'end'; durationSec = [int]($now - $state.SpikeStart).TotalSeconds; peak = [int][Math]::Round($state.Peak); stopped = $true })
            $state.InSpike = $false
        }
        Write-SamplerBeat
    } catch { $Sync.TrapError = $_.Exception.Message }
    foreach ($c in @($total, $dpc, $irq)) { if ($c) { $c.Dispose() } }
}
'@
#endregion

#region 5. Windows integration helpers (startup entry, weekly scheduled task)
$script:PsExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Get-StartupCommand { return "`"$script:PsExe`" -STA -WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$script:ScriptPath`" -StartMinimized" }
function Get-WeeklyTaskArguments { return "-WindowStyle Hidden -NoProfile -ExecutionPolicy Bypass -File `"$script:ScriptPath`" -AutoClean" }

# A moved or reinstalled copy re-points the startup entry and the weekly task
# at itself when they start a script that no longer exists (or nothing is
# registered although the setting is on). A second copy that is merely opened
# - a development checkout - leaves a working entry alone.
function Test-IntegrationNeedsRepair([string]$Registered, [string]$Expected) {
    if (-not $Registered) { return $true }
    if (Test-IntegrationCommand $Registered $Expected) { return $false }
    $script = Get-IntegrationScriptPath $Registered
    return (-not $script -or -not (Test-Path -LiteralPath $script -PathType Leaf))
}

function Repair-IntegrationPaths {
    if ($script:TestMode) { return @() }
    $repaired = @()
    if ($script:Settings.runAtStartup) {
        try {
            $runKey = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction Stop
            $current = ''
            if ($runKey.PSObject.Properties['OpenRelax']) { $current = [string]$runKey.OpenRelax }
            if (Test-IntegrationNeedsRepair $current (Get-StartupCommand)) {
                if ((Set-StartupEntry $true).Ok) { $repaired += 'startup' }
            }
        } catch {}
    }
    if ($script:Settings.weeklyClean) {
        try {
            $task = @(Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object { $_.TaskName -eq 'OpenRelax Weekly Clean' }) | Select-Object -First 1
            $arguments = ''
            if ($task) { $arguments = [string]$task.Actions[0].Arguments }
            if (Test-IntegrationNeedsRepair $arguments (Get-WeeklyTaskArguments)) {
                if ((Set-WeeklyTask $true).Ok) { $repaired += 'weekly' }
            }
        } catch {}
    }
    return $repaired
}

function Set-StartupEntry {
    param([bool]$Enable)
    if ($script:TestMode) { return @{ Ok = $false; Error = 'System integration is disabled in TestMode.' } }
    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    try {
        if ($Enable) {
            $cmd = Get-StartupCommand
            Set-ItemProperty -Path $runKey -Name 'OpenRelax' -Value $cmd -ErrorAction Stop
            return @{ Ok = $true; Key = 'logStartupOn' }
        } else {
            if ((Test-Path -LiteralPath $runKey) -and (Get-ItemProperty -LiteralPath $runKey -ErrorAction Stop).PSObject.Properties['OpenRelax']) { Remove-ItemProperty -LiteralPath $runKey -Name 'OpenRelax' -ErrorAction Stop }
            return @{ Ok = $true; Key = 'logStartupOff' }
        }
    } catch {
        return @{ Ok = $false; Error = $_.Exception.Message }
    }
}

function Set-WeeklyTask {
    param([bool]$Enable)
    if ($script:TestMode) { return @{ Ok = $false; Error = 'System integration is disabled in TestMode.' } }
    $taskName = 'OpenRelax Weekly Clean'
    try {
        if ($Enable) {
            $action = New-ScheduledTaskAction -Execute $script:PsExe -Argument (Get-WeeklyTaskArguments)
            $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '12:00'
            Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Force -ErrorAction Stop | Out-Null
            return @{ Ok = $true; Key = 'logTaskCreated' }
        } else {
            if (@(Get-ScheduledTask -TaskPath '\' -ErrorAction Stop | Where-Object { $_.TaskName -eq $taskName }).Count) { Unregister-ScheduledTask -TaskName $taskName -TaskPath '\' -Confirm:$false -ErrorAction Stop }
            return @{ Ok = $true; Key = 'logTaskRemoved' }
        }
    } catch {
        return @{ Ok = $false; Error = $_.Exception.Message }
    }
}
#endregion

#region 5b. Fotokapan (CPU spike trap) integration
# Since 2.4 Fotokapan runs inside OpenRelax ($script:TrapSamplerCode) while the
# app is open, without administrator rights, and writes durum.json and
# spikes-YYYY-MM.jsonl to the user's profile. Before 2.4 it was a SYSTEM
# scheduled task (fotokapan.ps1) writing to ProgramData; that task is only
# detected and offered for removal, and its records are still read.
$script:TrapTaskName = 'OpenRelax Fotokapan'
$script:TrapRoot     = Join-Path $env:ProgramData 'OpenRelax\Fotokapan'
$script:TrapDir      = Join-Path $script:SettingsDir 'Fotokapan'
# Records of the former SYSTEM task: 2.3 wrote to logs\, 2.2.x to the root.
$script:TrapLegacyDir = $(if ($script:TestMode) { @() } else { @((Join-Path $script:TrapRoot 'logs'), $script:TrapRoot) })
# Test hook: tests point the view and the sampler at a synthetic data set.
if ($env:OPENRELAX_TRAP_DIR) { $script:TrapDir = $env:OPENRELAX_TRAP_DIR; $script:TrapLegacyDir = @() }
$script:TrapScript   = Join-Path (Split-Path -Parent $script:ScriptPath) 'fotokapan.ps1'
$script:TrapCache    = @{}
$script:TrapRunner   = $null

# Whether the former SYSTEM task still exists and runs. A standard user may not
# be allowed to read the task; then a fresh legacy heartbeat decides.
function Get-LegacyTrapTask {
    $result = @{ Found = $false; Running = $false }
    if ($script:TestMode) { return $result }
    $known = $true
    try {
        $svc = New-Object -ComObject Schedule.Service
        $svc.Connect()
        $task = $svc.GetFolder('\').GetTask($script:TrapTaskName)
        $result.Found = $true
        $result.Running = ($task.State -eq 4)   # TASK_STATE_RUNNING
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($task)
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($svc)
    } catch {
        # 0x80070002 = no such task.
        $hr = $_.Exception.HResult
        if ($_.Exception.InnerException) { $hr = $_.Exception.InnerException.HResult }
        if ($hr -ne -2147024894) { $known = $false }
    }
    if (-not $known) {
        foreach ($dir in $script:TrapLegacyDir) {
            $beat = Join-Path $dir 'durum.json'
            if (-not (Test-Path -LiteralPath $beat)) { continue }
            try {
                $b = (Read-SharedText $beat) | ConvertFrom-Json
                $t = [datetime]::ParseExact([string]$b.t, 's', [System.Globalization.CultureInfo]::InvariantCulture)
                if (((Get-Date) - $t).TotalSeconds -lt 180) { $result.Found = $true; $result.Running = $true }
            } catch {}
        }
    }
    return $result
}

# Installed = switched on; Running = the sampler runspace is alive and its
# heartbeat is fresh. Report and UI keys stay those of 2.3.
function Get-TrapState {
    param([string]$Dir = $script:TrapDir)
    $st = @{ Installed = [bool]$script:Settings.trapEnabled; Running = $false; Outdated = $false; Beat = $null; Threshold = 85; Spikes = 0
        LegacyTask = $false; LegacyRunning = $false }
    $beatFile = Join-Path $Dir 'durum.json'
    if (Test-Path -LiteralPath $beatFile) {
        try {
            $b = (Read-SharedText $beatFile) | ConvertFrom-Json
            $st.Beat = [datetime]::ParseExact([string]$b.t, 's', [System.Globalization.CultureInfo]::InvariantCulture)
            $st.Threshold = [int]$b.threshold
            $st.Spikes = [int]$b.spikes
        } catch {}
    }
    $alive = [bool]($script:TrapRunner -and -not $script:TrapRunner.Handle.IsCompleted)
    $beat = $script:Sync.TrapBeat
    $fresh = [bool]($beat -and ([DateTime]::UtcNow - [DateTime]$beat).TotalSeconds -lt 180)
    $st.Running = $alive -and $fresh
    $legacy = Get-LegacyTrapTask
    $st.LegacyTask = $legacy.Found
    $st.LegacyRunning = $legacy.Running
    return $st
}

# Starts the embedded sampler unless it is switched off or the former SYSTEM
# task still records (two recorders would log every spike twice).
function Start-TrapSampler {
    if ($script:TrapRunner -and -not $script:TrapRunner.Handle.IsCompleted) { return $true }
    if (-not $script:Settings.trapEnabled) { return $false }
    if ((Get-LegacyTrapTask).Running) { return $false }
    $script:Sync.TrapStop = $false
    $script:Sync.TrapError = ''
    $script:Sync.TrapBeat = [DateTime]::UtcNow
    $script:Sync.TrapRecordCmd = [bool]$script:Settings.trapRecordCommandLines
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = [System.Threading.ApartmentState]::MTA
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($script:SamplerCode)
    [void]$ps.AddStatement().AddScript($script:TrapSamplerCode).AddArgument($script:Sync).AddArgument(@{ Dir = $script:TrapDir; Threshold = 85; SustainSec = 4; IntervalSec = 2; Version = $script:AppVersion })
    $script:TrapRunner = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke() }
    return $true
}

# Asks the sampler to stop and waits at most $WaitMs; a sampler that does not
# stop in time is abandoned to process exit rather than blocking the UI.
function Stop-TrapSampler([int]$WaitMs = 3000) {
    $runner = $script:TrapRunner
    if (-not $runner) { return }
    $script:TrapRunner = $null
    $script:Sync.TrapStop = $true
    if ($runner.Handle.AsyncWaitHandle.WaitOne($WaitMs)) {
        try { [void]$runner.PS.EndInvoke($runner.Handle) } catch {}
        try { $runner.PS.Dispose() } catch {}
        try { $runner.RS.Dispose() } catch {}
    } else {
        try { [void]$runner.PS.BeginStop($null, $null) } catch {}
    }
}

#endregion

#region 6. Headless modes (-AutoClean / -SelfTest) - no GUI is loaded
if ($AutoClean) {
    if (-not $script:SettingsValid) { Write-Error ('AutoClean stopped: ' + $script:SettingsError); exit 1 }
    $keys = @($script:Settings.categories.Keys | Where-Object { $script:Settings.categories[$_] })
    $result = Invoke-Maintenance @{ Keys = $keys; IsAdmin = $script:IsAdmin; Headless = $true; Confirmed = $false; TrimRam = $false; ClearDns = $false }
    try {
        if ($result.Status -ne 'Failed') { Update-MaintenanceStats $result.Bytes }
        $line = '{0} AutoClean: status={1}; files={2}; bytes={3}; skipped={4}; errors={5}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $result.Status, $result.Count, $result.Bytes, $result.Skipped, ($result.Errors -join '; ')
        Add-Content -LiteralPath (Join-Path $script:SettingsDir 'autoclean.log') -Value $line -Encoding UTF8 -ErrorAction Stop
        Write-Output $line
    } catch { Write-Error ('AutoClean state could not be saved: ' + $_.Exception.Message); exit 1 }
    if ($result.Status -eq 'Failed') { exit 1 }
    if ($result.Status -eq 'Partial') { exit 2 }
    exit 0
}

if ($SelfTest) {
    Write-Host ("OpenRelax v$script:AppVersion $script:AppEdition".TrimEnd() + " self-test (read-only scan)")
    Write-Host "Admin: $script:IsAdmin | Settings: $script:SettingsFile"
    $scanIssues = @(); $scanPartial = $false
    $grandSize = [long]0; $grandCount = [long]0; $grandLocked = [long]0
    foreach ($cat in (Get-JunkCategories)) {
        if ($cat.ContainsKey('Warnings')) { $scanIssues += @($cat.Warnings) }
        if ($cat.Key -eq 'recycle') {
            $info = Get-RecycleBinInfo
            Write-Host ("  {0,-10} {1,10}  ({2} items)" -f $cat.Key, (Format-Bytes $info.Size), $info.Count)
            $grandSize += $info.Size; $grandCount += $info.Count
        } else {
            $m = Measure-JunkPaths -Paths $cat.Paths -IsAdmin:$script:IsAdmin -BudgetSec 6
            $note = ''
            $scanIssues += @($m.Errors)
            if ($m.Partial) { $scanPartial = $true; $note = ' [partial: 6s budget hit, size is a lower bound]' }
            Write-Host ("  {0,-10} {1,10}  ({2} files, {3} paths, locked {4}){5}" -f $cat.Key, (Format-Bytes $m.Size), $m.Count, @($cat.Paths).Count, (Format-Bytes $m.LockedSize), $note)
            $grandSize += $m.Size; $grandCount += $m.Count; $grandLocked += $m.LockedSize
        }
    }
    Write-Host "Total cleanable: $(Format-Bytes $grandSize) in $grandCount files (admin-locked: $(Format-Bytes $grandLocked))"
    $ts = Get-TrapState
    $beat = 'none'
    if ($ts.Beat) { $beat = $ts.Beat.ToString('yyyy-MM-dd HH:mm:ss') }
    Write-Host ("Fotokapan: enabled={0} legacyTask={1} legacyRunning={2} heartbeat={3} threshold={4}" -f $ts.Installed, $ts.LegacyTask, $ts.LegacyRunning, $beat, $ts.Threshold)
    $episodes = Get-TrapEpisodes (Read-TrapRecords -LegacyDir $script:TrapLegacyDir)
    Write-Host ("  spikes in the last 7 days: {0}" -f $episodes.Count)
    foreach ($c in (Get-TrapCulprits $episodes | Select-Object -First 3)) {
        Write-Host ("  culprit {0,-28} x{1,-4} avg {2:N0}%" -f $c.Name, $c.Count, ($c.Sum / $c.Count))
    }
    if ($scanIssues.Count -or $scanPartial) {
        foreach ($issue in $scanIssues) { Write-Warning $issue }
        Write-Warning 'Self-test incomplete: rejected/unreadable targets or scan budget reached.'
        exit 2
    }
    Write-Host "Self-test OK"
    exit 0
}
#endregion

#region 7. GUI bootstrap
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$script:GuiMutex = Get-SettingsMutex $script:SettingsFile -Scope 'GUI'
$script:OwnGuiMutex = $false
try { $script:OwnGuiMutex = $script:GuiMutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $script:OwnGuiMutex = $true }
if (-not $script:OwnGuiMutex) {
    [void][Windows.Forms.MessageBox]::Show('OpenRelax is already open. Use its window or system tray icon.', 'OpenRelax')
    $script:GuiMutex.Dispose()
    exit 2
}

# Request GDI scaling without changing the fixed pixel layout. A host may have
# already selected its DPI context; retain the actual result for diagnostics.
$script:DpiInitialization = @{ Requested = 'UnawareGdiScaled'; Attempted = $false; Success = $false; Win32Error = $null; Error = $null }
if (-not ([System.Management.Automation.PSTypeName]'OpenRelax.DpiHelper').Type) {
    try {
        Add-Type -Namespace OpenRelax -Name DpiHelper -MemberDefinition @'
[DllImport("user32.dll", SetLastError=true)]
[return: MarshalAs(UnmanagedType.Bool)]
public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
[DllImport("user32.dll")]
public static extern IntPtr GetWindowDpiAwarenessContext(IntPtr hwnd);
[DllImport("user32.dll")]
public static extern IntPtr GetThreadDpiAwarenessContext();
[DllImport("user32.dll")]
public static extern int GetAwarenessFromDpiAwarenessContext(IntPtr value);
[DllImport("user32.dll")]
[return: MarshalAs(UnmanagedType.Bool)]
public static extern bool AreDpiAwarenessContextsEqual(IntPtr first, IntPtr second);
[DllImport("user32.dll")]
public static extern uint GetDpiForWindow(IntPtr hwnd);
'@ -ErrorAction Stop
    } catch { $script:DpiInitialization.Error = $_.Exception.Message }
}
try {
    if (([System.Management.Automation.PSTypeName]'OpenRelax.DpiHelper').Type) {
        $script:DpiInitialization.Attempted = $true
        $script:DpiInitialization.Success = [OpenRelax.DpiHelper]::SetProcessDpiAwarenessContext([IntPtr]::new(-5))
        if (-not $script:DpiInitialization.Success) { $script:DpiInitialization.Win32Error = [Runtime.InteropServices.Marshal]::GetLastWin32Error() }
    }
} catch { $script:DpiInitialization.Error = $_.Exception.Message }

function Get-WindowDpiDiagnostics([IntPtr]$Handle) {
    $windowContext = [OpenRelax.DpiHelper]::GetWindowDpiAwarenessContext($Handle)
    $threadContext = [OpenRelax.DpiHelper]::GetThreadDpiAwarenessContext()
    $windowAwareness = [OpenRelax.DpiHelper]::GetAwarenessFromDpiAwarenessContext($windowContext)
    $mode = switch ($windowAwareness) { 0 { 'Unaware' }; 1 { 'SystemAware' }; 2 { 'PerMonitor' }; default { 'Invalid' } }
    if ([OpenRelax.DpiHelper]::AreDpiAwarenessContextsEqual($windowContext,[IntPtr]::new(-5))) { $mode = 'UnawareGdiScaled' }
    elseif ([OpenRelax.DpiHelper]::AreDpiAwarenessContextsEqual($windowContext,[IntPtr]::new(-4))) { $mode = 'PerMonitorV2' }
    return @{ Initialization = $script:DpiInitialization; WindowMode = $mode; WindowAwareness = $windowAwareness; ThreadAwareness = [OpenRelax.DpiHelper]::GetAwarenessFromDpiAwarenessContext($threadContext); WindowDpi = [int][OpenRelax.DpiHelper]::GetDpiForWindow($Handle); SessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId }
}

# Native Windows API helpers - a compile failure here is fatal, so surface it
if (-not ([System.Management.Automation.PSTypeName]'Win32Helper').Type) {
    $apiSource = @"
    using System;
    using System.Runtime.InteropServices;

    public class Win32Helper {
        [DllImport("psapi.dll", SetLastError = true)]
        public static extern bool EmptyWorkingSet(IntPtr hProcess);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        public struct MEMORYSTATUSEX {
            public uint dwLength;
            public uint dwMemoryLoad;
            public ulong ullTotalPhys;
            public ulong ullAvailPhys;
            public ulong ullTotalPageFile;
            public ulong ullAvailPageFile;
            public ulong ullTotalVirtual;
            public ulong ullAvailVirtual;
            public ulong ullAvailExtendedVirtual;
            public void Init() {
                this.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
            }
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

        [DllImport("kernel32.dll")]
        public static extern ulong GetTickCount64();

        [DllImport("kernel32.dll")]
        public static extern ushort GetActiveProcessorGroupCount();

        [StructLayout(LayoutKind.Sequential)]
        public struct CpuTimes {
            public long Idle, Kernel, User;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetSystemTimes(out long idle, out long kernel, out long user);

        public static CpuTimes ReadSystemCpuTimes() {
            CpuTimes times = new CpuTimes();
            if (!GetSystemTimes(out times.Idle, out times.Kernel, out times.User)) {
                throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
            }
            return times;
        }

        public static MEMORYSTATUSEX GetMemoryStatus() {
            MEMORYSTATUSEX memStatus = new MEMORYSTATUSEX();
            memStatus.Init();
            return GlobalMemoryStatusEx(ref memStatus) ? memStatus : default(MEMORYSTATUSEX);
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct RECT { public int Left, Top, Right, Bottom; }
        [DllImport("user32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GetClientRect(IntPtr window, out RECT rect);
        public static int GetClientWidth(IntPtr window) {
            RECT rect;
            return GetClientRect(window, out rect) ? rect.Right - rect.Left : 0;
        }

        public static TimeSpan GetSystemUptime() {
            return TimeSpan.FromMilliseconds(GetTickCount64());
        }

        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();

        [DllImport("user32.dll")]
        public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);

        // The app the user is looking at (a game, a call): RAM trimming leaves it alone.
        public static uint GetForegroundProcessId() {
            uint pid;
            GetWindowThreadProcessId(GetForegroundWindow(), out pid);
            return pid;
        }
    }
"@
    try {
        Add-Type -TypeDefinition $apiSource -ErrorAction Stop
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Native API helper failed to compile:`n$($_.Exception.Message)", "OpenRelax") | Out-Null
        exit 1
    }
}

# Shared state between the UI thread and worker runspaces
$script:Sync = [hashtable]::Synchronized(@{})
$script:Sync.Log = [System.Collections.Queue]::Synchronized((New-Object System.Collections.Queue))
$script:Sync.Busy = $false
$script:Sync.Beat = [DateTime]::UtcNow
$script:Sync.ScanResult = $null
$script:Sync.CleanResult = $null
$script:Sync.RamResult = $null
$script:Sync.DiskResult = $null
$script:DiskTarget = $null
$script:LastDiskResult = $null
$script:Sync.ToolsResult = $null
$script:Sync.CancelTools = $false
$script:ToolsKind = $null
$script:LastToolsResult = $null
$script:Tasks = New-Object System.Collections.ArrayList

# UI state
$script:cpuHistory = [System.Collections.Generic.List[int]]::new()
$script:pulse = $false
$script:ramLoad = $null
$script:TickCount = 0
$script:TickErrorShown = $false
$script:LastBoost = [DateTime]::MinValue
$script:BoostArmed = $true
$script:ReallyExit = $false
$script:ExitRequested = $false
$script:BalloonShown = $false
$script:UILoading = $true
$script:CatSizes = @{}
$script:CatChecks = @{}
$script:CatAdminOnly = @{}

# App icon drawn at runtime: gradient donut on the brand colors
$iconBmp = New-Object System.Drawing.Bitmap(32, 32)
$ig = [System.Drawing.Graphics]::FromImage($iconBmp)
$ig.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$iconRect = New-Object System.Drawing.Rectangle(2, 2, 28, 28)
$iconBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($iconRect, [System.Drawing.ColorTranslator]::FromHtml('#3B82F6'), [System.Drawing.ColorTranslator]::FromHtml('#EC4899'), 45.0)
$ig.FillEllipse($iconBrush, $iconRect)
$iconInner = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml('#0B0F19'))
$ig.FillEllipse($iconInner, 10, 10, 12, 12)
$iconBrush.Dispose(); $iconInner.Dispose(); $ig.Dispose()
$script:AppIcon = [System.Drawing.Icon]::FromHandle($iconBmp.GetHicon())
#endregion

#region 8. UI helper functions
function Set-RoundedRegion {
    param($control, $radius)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $arcRect = New-Object System.Drawing.Rectangle(0, 0, $radius, $radius)
    $path.AddArc($arcRect, 180, 90)
    $arcRect.X = $control.Width - $radius
    $path.AddArc($arcRect, 270, 90)
    $arcRect.Y = $control.Height - $radius
    $path.AddArc($arcRect, 0, 90)
    $arcRect.X = 0
    $path.AddArc($arcRect, 90, 90)
    $path.CloseAllFigures()
    $previousRegion = $control.Region
    $control.Region = New-Object System.Drawing.Region($path)
    $path.Dispose()
    if ($previousRegion) { $previousRegion.Dispose() }
}

$global:cardHoverStates = @{}

function Create-Card {
    param($parent, $location, $size)
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = $location
    $card.Size = $size
    $card.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#161F30')
    $parent.Controls.Add($card)
    Set-RoundedRegion $card 16

    $card.add_Paint({
        param($sender, $e)
        $cardName = $sender.GetHashCode().ToString()
        $isHovered = $global:cardHoverStates[$cardName] -eq $true
        $borderColor = if ($isHovered) { '#3B82F6' } else { '#1E293B' }
        $pen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml($borderColor), 1.5)
        $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $radius = 16
        $arcRect = New-Object System.Drawing.Rectangle(0, 0, $radius, $radius)
        $path.AddArc($arcRect, 180, 90)
        $arcRect.X = $sender.Width - $radius - 1
        $path.AddArc($arcRect, 270, 90)
        $arcRect.Y = $sender.Height - $radius - 1
        $path.AddArc($arcRect, 0, 90)
        $arcRect.X = 0
        $path.AddArc($arcRect, 90, 90)
        $path.CloseAllFigures()

        $e.Graphics.DrawPath($pen, $path)
        $pen.Dispose()
        $path.Dispose()
    })
    return $card
}

function Register-CardHover {
    param($card)
    $cardName = $card.GetHashCode().ToString()
    $global:cardHoverStates[$cardName] = $false

    $hoverEnter = {
        $global:cardHoverStates[$cardName] = $true
        $card.Invalidate()
    }.GetNewClosure()

    $hoverLeave = {
        $clientPos = $card.PointToClient([System.Windows.Forms.Cursor]::Position)
        if (-not $card.ClientRectangle.Contains($clientPos)) {
            $global:cardHoverStates[$cardName] = $false
            $card.Invalidate()
        }
    }.GetNewClosure()

    $card.add_MouseEnter($hoverEnter)
    $card.add_MouseLeave($hoverLeave)
    foreach ($ctrl in $card.Controls) {
        $ctrl.add_MouseEnter($hoverEnter)
        $ctrl.add_MouseLeave($hoverLeave)
    }
}
#endregion

#region 9. Main form and title bar
$form = New-Object System.Windows.Forms.Form
$form.Text = "OpenRelax PC Care"
$form.Size = New-Object System.Drawing.Size(680, 590)
$form.AutoScroll = $true
$form.AutoScrollMinSize = New-Object Drawing.Size(680,590)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.Icon = $script:AppIcon
$form.KeyPreview = $true
$form.GetType().GetProperty("DoubleBuffered", [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic).SetValue($form, $true, $null)

$form.add_Paint({
    param($sender, $e)
    $pen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#3B82F6'), 1.5)
    $e.Graphics.DrawRectangle($pen, 0, 0, $sender.Width - 1, $sender.Height - 1)
    $pen.Dispose()
})

$titleBar = New-Object System.Windows.Forms.Panel
$titleBar.Size = New-Object System.Drawing.Size(680, 42)
$titleBar.Location = New-Object System.Drawing.Point(0, 0)
$titleBar.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0F172A')
$form.Controls.Add($titleBar)

$titleBar.add_Paint({
    param($sender, $e)
    $pen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#1E293B'), 1)
    $e.Graphics.DrawLine($pen, 0, $sender.Height - 1, $sender.Width, $sender.Height - 1)
    $pen.Dispose()
})

$script:drag = $false
$script:mousePos = $null

$titleBar.add_MouseDown({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:drag = $true
        $script:mousePos = [System.Windows.Forms.Cursor]::Position
    }
})
$titleBar.add_MouseMove({
    param($sender, $e)
    if ($script:drag) {
        $diffX = [System.Windows.Forms.Cursor]::Position.X - $script:mousePos.X
        $diffY = [System.Windows.Forms.Cursor]::Position.Y - $script:mousePos.Y
        $form.Left = $form.Left + $diffX
        $form.Top = $form.Top + $diffY
        $script:mousePos = [System.Windows.Forms.Cursor]::Position
    }
})
$titleBar.add_MouseUp({
    $script:drag = $false
})

$logoDot = New-Object System.Windows.Forms.Panel
$logoDot.Size = New-Object System.Drawing.Size(8, 8)
$logoDot.Location = New-Object System.Drawing.Point(15, 17)
$logoDot.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#10B981')
$titleBar.Controls.Add($logoDot)
Set-RoundedRegion $logoDot 8

$titleLabel = New-Object System.Windows.Forms.Label
$titleLabel.Text = "OpenRelax PC Care v$script:AppVersion $script:AppEdition".TrimEnd()
$titleLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$titleLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$titleLabel.Location = New-Object System.Drawing.Point(30, 11)
$titleLabel.AutoSize = $true
$titleBar.Controls.Add($titleLabel)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Size = New-Object System.Drawing.Size(42, 42)
$btnClose.Location = New-Object System.Drawing.Point(638, 0)
$btnClose.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnClose.FlatAppearance.BorderSize = 0
$btnClose.Text = "X"
$btnClose.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnClose.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$btnClose.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnClose.add_MouseEnter({ $btnClose.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#EF4444'); $btnClose.ForeColor = [System.Drawing.Color]::White })
$btnClose.add_MouseLeave({ $btnClose.BackColor = [System.Drawing.Color]::Transparent; $btnClose.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8') })
$titleBar.Controls.Add($btnClose)

$btnMin = New-Object System.Windows.Forms.Button
$btnMin.Size = New-Object System.Drawing.Size(42, 42)
$btnMin.Location = New-Object System.Drawing.Point(596, 0)
$btnMin.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnMin.FlatAppearance.BorderSize = 0
$btnMin.Text = "-"
$btnMin.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$btnMin.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$btnMin.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnMin.add_MouseEnter({ $btnMin.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#334155'); $btnMin.ForeColor = [System.Drawing.Color]::White })
$btnMin.add_MouseLeave({ $btnMin.BackColor = [System.Drawing.Color]::Transparent; $btnMin.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8') })
$btnMin.add_Click({ $form.WindowState = [System.Windows.Forms.FormWindowState]::Minimized })
$titleBar.Controls.Add($btnMin)
#endregion

#region 10. Navigation strip and view containers
$navPanel = New-Object System.Windows.Forms.Panel
$navPanel.Size = New-Object System.Drawing.Size(680, 36)
$navPanel.Location = New-Object System.Drawing.Point(0, 42)
$navPanel.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$form.Controls.Add($navPanel)

$navPanel.add_Paint({
    param($sender, $e)
    $pen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#1E293B'), 1)
    $e.Graphics.DrawLine($pen, 0, $sender.Height - 1, $sender.Width, $sender.Height - 1)
    $pen.Dispose()
})

$btnNavDash = New-Object System.Windows.Forms.Button
$btnNavSettings = New-Object System.Windows.Forms.Button
$btnNavDisk = New-Object System.Windows.Forms.Button
$btnNavTrap = New-Object System.Windows.Forms.Button
$btnNavTools = New-Object System.Windows.Forms.Button
$navButtons = @($btnNavDash, $btnNavSettings, $btnNavDisk, $btnNavTrap, $btnNavTools)
$navTags = @('dash', 'settings', 'disk', 'trap', 'tools')
$navX = 18
for ($i = 0; $i -lt $navButtons.Count; $i++) {
    $b = $navButtons[$i]
    $b.Size = New-Object System.Drawing.Size(104, 30)
    $b.Location = New-Object System.Drawing.Point($navX, 3)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.Tag = $navTags[$i]
    $navPanel.Controls.Add($b)
    Set-RoundedRegion $b 8
    $navX += 110
}

$contentHost = New-Object System.Windows.Forms.Panel
$contentHost.Size = New-Object System.Drawing.Size(644, 482)
$contentHost.Location = New-Object System.Drawing.Point(18, 86)
$contentHost.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$form.Controls.Add($contentHost)

$viewDash = New-Object System.Windows.Forms.Panel
$viewDash.Size = New-Object System.Drawing.Size(644, 482)
$viewDash.Location = New-Object System.Drawing.Point(0, 0)
$viewDash.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$contentHost.Controls.Add($viewDash)

$viewSettings = New-Object System.Windows.Forms.Panel
$viewSettings.Size = New-Object System.Drawing.Size(644, 482)
$viewSettings.Location = New-Object System.Drawing.Point(0, 0)
$viewSettings.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$viewSettings.Visible = $false
$contentHost.Controls.Add($viewSettings)

$viewDisk = New-Object System.Windows.Forms.Panel
$viewDisk.Size = New-Object System.Drawing.Size(644, 482)
$viewDisk.Location = New-Object System.Drawing.Point(0, 0)
$viewDisk.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$viewDisk.Visible = $false
$contentHost.Controls.Add($viewDisk)

$viewTrap = New-Object System.Windows.Forms.Panel
$viewTrap.Size = New-Object System.Drawing.Size(644, 482)
$viewTrap.Location = New-Object System.Drawing.Point(0, 0)
$viewTrap.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$viewTrap.Visible = $false
$contentHost.Controls.Add($viewTrap)

$viewTools = [Windows.Forms.Panel]::new()
$viewTools.Size = $viewTrap.Size
$viewTools.BackColor = $viewTrap.BackColor
$viewTools.Visible = $false
$contentHost.Controls.Add($viewTools)

function Show-View {
    param([string]$Name)
    $script:ActiveView = $Name
    $viewDash.Visible = ($Name -eq 'dash')
    $viewSettings.Visible = ($Name -eq 'settings')
    $viewDisk.Visible = ($Name -eq 'disk')
    $viewTrap.Visible = ($Name -eq 'trap')
    $viewTools.Visible = ($Name -eq 'tools')
    if ($Name -eq 'trap') { Update-TrapView }
    foreach ($b in $navButtons) {
        if ($b.Tag -eq $Name) {
            $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
            $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#161F30')
        } else {
            $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
            $b.BackColor = [System.Drawing.Color]::Transparent
        }
    }
}

$script:NavClickHandler = {
    param($sender, $e)
    Show-View $sender.Tag
}
$btnNavDash.add_Click($script:NavClickHandler)
$btnNavSettings.add_Click($script:NavClickHandler)
$btnNavDisk.add_Click($script:NavClickHandler)
$btnNavTrap.add_Click($script:NavClickHandler)
$btnNavTools.add_Click($script:NavClickHandler)
#endregion

#region 11. Dashboard view - left column (RAM, CPU, system cards)
$leftContainer = New-Object System.Windows.Forms.Panel
$leftContainer.Size = New-Object System.Drawing.Size(260, 470)
$leftContainer.Location = New-Object System.Drawing.Point(0, 4)
$leftContainer.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$viewDash.Controls.Add($leftContainer)

# -- CARD 1: RAM (Donut Chart) --
$ramCard = Create-Card $leftContainer (New-Object System.Drawing.Point(0, 0)) (New-Object System.Drawing.Size(260, 105))

$ramTitle = New-Object System.Windows.Forms.Label
$ramTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$ramTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$ramTitle.Location = New-Object System.Drawing.Point(12, 10)
$ramTitle.AutoSize = $true
$ramCard.Controls.Add($ramTitle)

$ramDescLabel = New-Object System.Windows.Forms.Label
$ramDescLabel.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Regular)
$ramDescLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$ramDescLabel.Location = New-Object System.Drawing.Point(12, 30)
$ramDescLabel.Size = New-Object System.Drawing.Size(145, 30)
$ramCard.Controls.Add($ramDescLabel)

$ramDetailsLabel = New-Object System.Windows.Forms.Label
$ramDetailsLabel.Text = '-'
$ramDetailsLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$ramDetailsLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#3B82F6')
$ramDetailsLabel.Location = New-Object System.Drawing.Point(12, 65)
$ramDetailsLabel.Size = New-Object System.Drawing.Size(145, 20)
$ramCard.Controls.Add($ramDetailsLabel)

$ramPercentLabel = New-Object System.Windows.Forms.Label
$ramPercentLabel.Text = '-'
$ramPercentLabel.Font = New-Object System.Drawing.Font("Segoe UI", 11.5, [System.Drawing.FontStyle]::Bold)
$ramPercentLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$ramPercentLabel.BackColor = [System.Drawing.Color]::Transparent
$ramPercentLabel.Location = New-Object System.Drawing.Point(165, 15)
$ramPercentLabel.Size = New-Object System.Drawing.Size(75, 75)
$ramPercentLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$ramCard.Controls.Add($ramPercentLabel)

$ramCard.add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    $rect = New-Object System.Drawing.Rectangle(165, 15, 75, 75)
    $trackPen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#0B0F19'), 7)
    $g.DrawEllipse($trackPen, $rect)

    $sweepAngle = [float](360 * ([Math]::Min([Math]::Max([int]$script:ramLoad, 0), 100) / 100))
    if ($sweepAngle -gt 0) {
        $color1 = [System.Drawing.ColorTranslator]::FromHtml('#3B82F6')
        $color2 = [System.Drawing.ColorTranslator]::FromHtml('#EC4899')
        $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $color1, $color2, 45.0)
        $valuePen = New-Object System.Drawing.Pen($brush, 7)
        $valuePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $valuePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $g.DrawArc($valuePen, $rect, -90, $sweepAngle)
        $valuePen.Dispose()
        $brush.Dispose()
    }
    $trackPen.Dispose()
})
Register-CardHover $ramCard

# -- CARD 2: CPU (Real-Time Line Graph) --
$cpuCard = Create-Card $leftContainer (New-Object System.Drawing.Point(0, 120)) (New-Object System.Drawing.Size(260, 105))

$cpuTitle = New-Object System.Windows.Forms.Label
$cpuTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$cpuTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$cpuTitle.Location = New-Object System.Drawing.Point(12, 10)
$cpuTitle.AutoSize = $true
$cpuCard.Controls.Add($cpuTitle)

$cpuPercentLabel = New-Object System.Windows.Forms.Label
$cpuPercentLabel.Text = '-'
$cpuPercentLabel.Font = New-Object System.Drawing.Font("Segoe UI", 15, [System.Drawing.FontStyle]::Bold)
$cpuPercentLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#8B5CF6')
$cpuPercentLabel.Location = New-Object System.Drawing.Point(10, 32)
$cpuPercentLabel.AutoSize = $true
$cpuCard.Controls.Add($cpuPercentLabel)

$cpuDetailsLabel = New-Object System.Windows.Forms.Label
$cpuDetailsLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Regular)
$cpuDetailsLabel.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$cpuDetailsLabel.Location = New-Object System.Drawing.Point(12, 65)
$cpuDetailsLabel.Size = New-Object System.Drawing.Size(85, 30)
$cpuCard.Controls.Add($cpuDetailsLabel)

$cpuCard.add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    $gridPen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#0B0F19'), 1)
    $g.DrawLine($gridPen, 110, 48, 245, 48)
    $g.DrawLine($gridPen, 110, 66, 245, 66)

    if ($script:cpuHistory.Count -gt 1) {
        $path = New-Object System.Drawing.Drawing2D.GraphicsPath
        $stepX = 135 / 19

        $points = New-Object System.Collections.Generic.List[System.Drawing.PointF]
        for ($i = 0; $i -lt $script:cpuHistory.Count; $i++) {
            $px = 110 + ($i * $stepX)
            $py = 85 - ($script:cpuHistory[$i] / 100 * 50)
            $points.Add((New-Object System.Drawing.PointF($px, $py)))
        }

        $firstX = 110
        $lastX = 110 + (($script:cpuHistory.Count - 1) * $stepX)
        $points.Add((New-Object System.Drawing.PointF($lastX, 85)))
        $points.Add((New-Object System.Drawing.PointF($firstX, 85)))

        $path.AddLines($points.ToArray())
        $path.CloseAllFigures()

        $gradRect = New-Object System.Drawing.Rectangle(110, 35, 135, 50)
        $colorTop = [System.Drawing.Color]::FromArgb(80, 139, 92, 246)
        $colorBottom = [System.Drawing.Color]::FromArgb(0, 139, 92, 246)
        $fillBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($gradRect, $colorTop, $colorBottom, 90.0)
        $g.FillPath($fillBrush, $path)

        $graphPen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#8B5CF6'), 2)
        for ($i = 0; $i -lt ($script:cpuHistory.Count - 1); $i++) {
            $x1 = 110 + ($i * $stepX)
            $y1 = 85 - ($script:cpuHistory[$i] / 100 * 50)
            $x2 = 110 + (($i + 1) * $stepX)
            $y2 = 85 - ($script:cpuHistory[$i + 1] / 100 * 50)
            $g.DrawLine($graphPen, $x1, $y1, $x2, $y2)
        }

        $graphPen.Dispose()
        $fillBrush.Dispose()
        $path.Dispose()
    }
    $gridPen.Dispose()
})
Register-CardHover $cpuCard

# -- CARD 3: SYSTEM INFO --
$sysCard = Create-Card $leftContainer (New-Object System.Drawing.Point(0, 240)) (New-Object System.Drawing.Size(260, 135))

$sysTitle = New-Object System.Windows.Forms.Label
$sysTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$sysTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$sysTitle.Location = New-Object System.Drawing.Point(12, 10)
$sysTitle.AutoSize = $true
$sysCard.Controls.Add($sysTitle)

$lblUptimeName = New-Object System.Windows.Forms.Label
$lblUptimeName.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblUptimeName.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblUptimeName.Location = New-Object System.Drawing.Point(12, 35)
$lblUptimeName.AutoSize = $true
$sysCard.Controls.Add($lblUptimeName)

$lblUptimeVal = New-Object System.Windows.Forms.Label
$lblUptimeVal.Text = "-"
$lblUptimeVal.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblUptimeVal.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$lblUptimeVal.Location = New-Object System.Drawing.Point(120, 35)
$lblUptimeVal.Size = New-Object System.Drawing.Size(128, 20)
$lblUptimeVal.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$sysCard.Controls.Add($lblUptimeVal)

$lblProcName = New-Object System.Windows.Forms.Label
$lblProcName.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblProcName.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblProcName.Location = New-Object System.Drawing.Point(12, 65)
$lblProcName.AutoSize = $true
$sysCard.Controls.Add($lblProcName)

$lblProcVal = New-Object System.Windows.Forms.Label
$lblProcVal.Text = "-"
$lblProcVal.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblProcVal.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$lblProcVal.Location = New-Object System.Drawing.Point(120, 65)
$lblProcVal.Size = New-Object System.Drawing.Size(128, 20)
$lblProcVal.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$sysCard.Controls.Add($lblProcVal)

$lblJunkName = New-Object System.Windows.Forms.Label
$lblJunkName.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblJunkName.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblJunkName.Location = New-Object System.Drawing.Point(12, 95)
$lblJunkName.AutoSize = $true
$sysCard.Controls.Add($lblJunkName)

$lblJunkVal = New-Object System.Windows.Forms.Label
$lblJunkVal.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblJunkVal.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$lblJunkVal.Location = New-Object System.Drawing.Point(120, 95)
$lblJunkVal.Size = New-Object System.Drawing.Size(128, 20)
$lblJunkVal.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$sysCard.Controls.Add($lblJunkVal)

Register-CardHover $sysCard
#endregion

#region 12. Dashboard view - right column (header, action button, log, footer)
$rightContainer = New-Object System.Windows.Forms.Panel
$rightContainer.Size = New-Object System.Drawing.Size(368, 470)
$rightContainer.Location = New-Object System.Drawing.Point(276, 4)
$rightContainer.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$viewDash.Controls.Add($rightContainer)

$headerTitle = New-Object System.Windows.Forms.Label
$headerTitle.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$headerTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$headerTitle.Location = New-Object System.Drawing.Point(0, 0)
$headerTitle.AutoSize = $true
$rightContainer.Controls.Add($headerTitle)

$headerSub = New-Object System.Windows.Forms.Label
$headerSub.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$headerSub.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$headerSub.Location = New-Object System.Drawing.Point(0, 26)
$headerSub.Size = New-Object System.Drawing.Size(368, 36)
$rightContainer.Controls.Add($headerSub)

$btnOneClick = New-Object System.Windows.Forms.Button
$btnOneClick.Size = New-Object System.Drawing.Size(368, 46)
$btnOneClick.Location = New-Object System.Drawing.Point(0, 68)
$btnOneClick.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnOneClick.FlatAppearance.BorderSize = 0
$btnOneClick.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
$btnOneClick.Cursor = [System.Windows.Forms.Cursors]::Hand
$rightContainer.Controls.Add($btnOneClick)
Set-RoundedRegion $btnOneClick 8

$btnOneClick.add_MouseEnter({ $btnOneClick.Invalidate() })
$btnOneClick.add_MouseLeave({ $btnOneClick.Invalidate() })
$btnOneClick.add_MouseDown({ $btnOneClick.Invalidate() })
$btnOneClick.add_MouseUp({ $btnOneClick.Invalidate() })
$btnOneClick.add_GotFocus({ $btnOneClick.Invalidate() })
$btnOneClick.add_LostFocus({ $btnOneClick.Invalidate() })

$btnOneClick.add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

    $color1 = [System.Drawing.ColorTranslator]::FromHtml('#7C3AED')
    $color2 = [System.Drawing.ColorTranslator]::FromHtml('#EC4899')

    if (-not $sender.Enabled) {
        $color1 = [System.Drawing.ColorTranslator]::FromHtml('#3B1D5A')
        $color2 = [System.Drawing.ColorTranslator]::FromHtml('#5B1D45')
    } elseif ($sender.Capture -and $sender.ClientRectangle.Contains($sender.PointToClient([System.Windows.Forms.Cursor]::Position))) {
        $color1 = [System.Drawing.ColorTranslator]::FromHtml('#6D28D9')
        $color2 = [System.Drawing.ColorTranslator]::FromHtml('#DB2777')
    } elseif ($sender.ClientRectangle.Contains($sender.PointToClient([System.Windows.Forms.Cursor]::Position))) {
        $color1 = [System.Drawing.ColorTranslator]::FromHtml('#8B5CF6')
        $color2 = [System.Drawing.ColorTranslator]::FromHtml('#F472B6')
    }

    $brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($sender.ClientRectangle, $color1, $color2, 0.0)

    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $radius = 8
    $arcRect = New-Object System.Drawing.Rectangle(0, 0, $radius, $radius)
    $path.AddArc($arcRect, 180, 90)
    $arcRect.X = $sender.Width - $radius - 1
    $path.AddArc($arcRect, 270, 90)
    $arcRect.Y = $sender.Height - $radius - 1
    $path.AddArc($arcRect, 0, 90)
    $arcRect.X = 0
    $path.AddArc($arcRect, 90, 90)
    $path.CloseAllFigures()

    $g.FillPath($brush, $path)

    $textBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    $sf = New-Object System.Drawing.StringFormat
    $sf.Alignment = [System.Drawing.StringAlignment]::Center
    $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
    $g.DrawString($sender.Text, $sender.Font, $textBrush, (New-Object System.Drawing.RectangleF(0, 0, $sender.Width, $sender.Height)), $sf)
    if ($sender.Focused) {
        [Windows.Forms.ControlPaint]::DrawFocusRectangle($g,[Drawing.Rectangle]::new(6,6,$sender.Width - 12,$sender.Height - 12),[Drawing.Color]::White,$color1)
    }

    $brush.Dispose()
    $path.Dispose()
    $textBrush.Dispose()
    $sf.Dispose()
})

$logPanel = New-Object System.Windows.Forms.Panel
$logPanel.Size = New-Object System.Drawing.Size(368, 220)
$logPanel.Location = New-Object System.Drawing.Point(0, 125)
$logPanel.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#070A13')
$rightContainer.Controls.Add($logPanel)
Set-RoundedRegion $logPanel 10

$logPanel.add_Paint({
    param($sender, $e)
    $pen = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#1E293B'), 1)
    $e.Graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $radius = 10
    $arcRect = New-Object System.Drawing.Rectangle(0, 0, $radius, $radius)
    $path.AddArc($arcRect, 180, 90)
    $arcRect.X = $sender.Width - $radius - 1
    $path.AddArc($arcRect, 270, 90)
    $arcRect.Y = $sender.Height - $radius - 1
    $path.AddArc($arcRect, 0, 90)
    $arcRect.X = 0
    $path.AddArc($arcRect, 90, 90)
    $path.CloseAllFigures()
    $e.Graphics.DrawPath($pen, $path)
    $pen.Dispose()
    $path.Dispose()
})

$logBox = New-Object System.Windows.Forms.RichTextBox
$logBox.Location = New-Object System.Drawing.Point(8, 8)
$logBox.Size = New-Object System.Drawing.Size(352, 204)
$logBox.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#070A13')
$logBox.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#10B981')
$logBox.BorderStyle = [System.Windows.Forms.BorderStyle]::None
$logBox.Font = New-Object System.Drawing.Font("Consolas", 8.5)
$logBox.ReadOnly = $true
$logPanel.Controls.Add($logBox)

# Footer: status, auto-boost switch, threshold selector
$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblStatus.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblStatus.Location = New-Object System.Drawing.Point(0, 362)
$lblStatus.Size = New-Object System.Drawing.Size(368, 24)
$rightContainer.Controls.Add($lblStatus)

$lblAuto = New-Object System.Windows.Forms.Label
$lblAuto.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblAuto.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblAuto.Location = New-Object System.Drawing.Point(0, 397)
$lblAuto.Size = New-Object System.Drawing.Size(208, 24)
$lblAuto.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$rightContainer.Controls.Add($lblAuto)

$switchPanel = New-Object System.Windows.Forms.CheckBox
$switchPanel.Size = New-Object System.Drawing.Size(22, 24)
$switchPanel.Location = New-Object System.Drawing.Point(214, 393)
$switchPanel.BackColor = [Drawing.Color]::Transparent
$switchPanel.ForeColor = [Drawing.Color]::White
$switchPanel.TabStop = $true
$switchPanel.AccessibleName = 'Automatic RAM working set trimming'
$switchPanel.Checked = [bool]$script:Settings.autoBoost
$rightContainer.Controls.Add($switchPanel)
$switchPanel.add_CheckedChanged({
    if ($script:UILoading) { return }
    $old = [bool]$script:Settings.autoBoost
    $script:Settings.autoBoost = $switchPanel.Checked
    if (-not (Save-Settings)) { $script:Settings.autoBoost = $old; $script:UILoading = $true; try { $switchPanel.Checked = $old } finally { $script:UILoading = $false } }
    $cmbLimit.Enabled = $switchPanel.Checked
})

$lblLimit = New-Object System.Windows.Forms.Label
$lblLimit.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblLimit.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblLimit.Location = New-Object System.Drawing.Point(256, 397)
$lblLimit.Size = New-Object System.Drawing.Size(46, 20)
$lblLimit.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$rightContainer.Controls.Add($lblLimit)

$cmbLimit = New-Object System.Windows.Forms.ComboBox
$cmbLimit.Location = New-Object System.Drawing.Point(306, 393)
$cmbLimit.Size = New-Object System.Drawing.Size(60, 22)
$cmbLimit.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#161F30')
$cmbLimit.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$cmbLimit.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$cmbLimit.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$cmbLimit.Font = New-Object System.Drawing.Font("Segoe UI", 9)
foreach ($v in 70, 75, 80, 85, 90) { [void]$cmbLimit.Items.Add("%$v") }
$limitIdx = [Array]::IndexOf(@(70, 75, 80, 85, 90), [int]$script:Settings.autoBoostLimit)
if ($limitIdx -lt 0) { $limitIdx = 3 }
$cmbLimit.SelectedIndex = $limitIdx
$rightContainer.Controls.Add($cmbLimit)
$cmbLimit.Enabled = $switchPanel.Checked

$cmbLimit.add_SelectedIndexChanged({
    if ($script:UILoading) { return }
    $old = [int]$script:Settings.autoBoostLimit
    $script:Settings.autoBoostLimit = [int]($cmbLimit.SelectedItem -replace '%', '')
    if (-not (Save-Settings)) { $script:Settings.autoBoostLimit = $old; $script:UILoading = $true; try { $cmbLimit.SelectedIndex = [Array]::IndexOf(@(70,75,80,85,90),$old) } finally { $script:UILoading = $false } }
})
#endregion

#region 13. Settings view
$catCard = Create-Card $viewSettings (New-Object System.Drawing.Point(0, 4)) (New-Object System.Drawing.Size(316, 470))

$catTitle = New-Object System.Windows.Forms.Label
$catTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$catTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$catTitle.Location = New-Object System.Drawing.Point(12, 10)
$catTitle.AutoSize = $true
$catCard.Controls.Add($catTitle)

# Category checkboxes: created in a top-level loop, wired through a single
# shared handler; per-checkbox data travels via .Tag (safe in PS event scope).
$script:CategoryChangedHandler = {
    param($sender, $e)
    if ($script:UILoading) { return }
    $old = [bool]$script:Settings.categories[$sender.Tag]
    $script:Settings.categories[$sender.Tag] = $sender.Checked
    if (-not (Save-Settings)) { $script:Settings.categories[$sender.Tag] = $old; $script:UILoading = $true; try { $sender.Checked = $old } finally { $script:UILoading = $false } }
}

$catKeys = @('temp', 'browser', 'discord', 'shader', 'wer', 'wu', 'gpusetup', 'devcache', 'aicache', 'recycle')
$catY = 38
foreach ($catKey in $catKeys) {
    $chk = New-Object System.Windows.Forms.CheckBox
    $chk.Location = New-Object System.Drawing.Point(14, $catY)
    $chk.Size = New-Object System.Drawing.Size(288, 30)
    $chk.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $chk.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#CBD5E1')
    $chk.BackColor = [System.Drawing.Color]::Transparent
    $chk.Tag = $catKey
    $chk.Checked = [bool]$script:Settings.categories[$catKey]
    $chk.add_CheckedChanged($script:CategoryChangedHandler)
    $catCard.Controls.Add($chk)
    $script:CatChecks[$catKey] = $chk
    $catY += 42
}
Register-CardHover $catCard

# Which categories consist purely of admin-only paths (for UI hints)
foreach ($cat in (Get-JunkCategories)) {
    $allAdmin = $false
    if (@($cat.Paths).Count -gt 0) {
        $allAdmin = $true
        foreach ($p in $cat.Paths) { if (-not $p.Admin) { $allAdmin = $false } }
    }
    $script:CatAdminOnly[$cat.Key] = $allAdmin
}

$genCard = Create-Card $viewSettings (New-Object System.Drawing.Point(332, 4)) (New-Object System.Drawing.Size(312, 300))

$genTitle = New-Object System.Windows.Forms.Label
$genTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$genTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$genTitle.Location = New-Object System.Drawing.Point(12, 10)
$genTitle.AutoSize = $true
$genCard.Controls.Add($genTitle)

$script:OptionChangedHandler = {
    param($sender, $e)
    if ($script:UILoading) { return }
    $mapping = @{ tray = 'closeToTray'; startup = 'runAtStartup'; weekly = 'weeklyClean'; ram = 'trimRam'; dns = 'clearDns' }
    $key = $mapping[$sender.Tag]
    $old = [bool]$script:Settings[$key]
    $operation = @{ Ok = $true }; $systemChanged = $false
    if ($sender.Tag -eq 'startup') { $operation = Set-StartupEntry $sender.Checked }
    if ($sender.Tag -eq 'weekly') { $operation = Set-WeeklyTask $sender.Checked }
    if ($operation.Ok) {
        $systemChanged = ($sender.Tag -in @('startup','weekly'))
        $script:Settings[$key] = $sender.Checked
        $operation.Ok = Save-Settings
        if (-not $operation.Ok) { $operation.Error = $script:SettingsError }
    }
    if (-not $operation.Ok) {
        $script:Settings[$key] = $old
        if ($systemChanged -and $sender.Tag -eq 'startup') { $rollback = Set-StartupEntry $old }
        if ($systemChanged -and $sender.Tag -eq 'weekly') { $rollback = Set-WeeklyTask $old }
        if ($systemChanged -and -not $rollback.Ok) { Write-Log ('Preference rollback failed: ' + $rollback.Error) 'error' }
        $script:UILoading = $true
        try { $sender.Checked = $old } finally { $script:UILoading = $false }
        Write-Log ([string]::Format((T 'logError'), $operation.Error)) 'error'
    } elseif ($operation.Key) { Write-Log (T $operation.Key) 'success' }
}

$chkTray = New-Object System.Windows.Forms.CheckBox
$chkTray.Location = New-Object System.Drawing.Point(14, 38)
$chkTray.Size = New-Object System.Drawing.Size(284, 22)
$chkTray.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$chkTray.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#CBD5E1')
$chkTray.BackColor = [System.Drawing.Color]::Transparent
$chkTray.Tag = 'tray'
$chkTray.Checked = [bool]$script:Settings.closeToTray
$chkTray.add_CheckedChanged($script:OptionChangedHandler)
$genCard.Controls.Add($chkTray)

$chkStartup = New-Object System.Windows.Forms.CheckBox
$chkStartup.Location = New-Object System.Drawing.Point(14, 68)
$chkStartup.Size = New-Object System.Drawing.Size(284, 22)
$chkStartup.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$chkStartup.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#CBD5E1')
$chkStartup.BackColor = [System.Drawing.Color]::Transparent
$chkStartup.Tag = 'startup'
$chkStartup.Checked = [bool]$script:Settings.runAtStartup
$chkStartup.add_CheckedChanged($script:OptionChangedHandler)
$genCard.Controls.Add($chkStartup)

$chkWeekly = New-Object System.Windows.Forms.CheckBox
$chkWeekly.Location = New-Object System.Drawing.Point(14, 98)
$chkWeekly.Size = New-Object System.Drawing.Size(284, 22)
$chkWeekly.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$chkWeekly.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#CBD5E1')
$chkWeekly.BackColor = [System.Drawing.Color]::Transparent
$chkWeekly.Tag = 'weekly'
$chkWeekly.Checked = [bool]$script:Settings.weeklyClean
$chkWeekly.add_CheckedChanged($script:OptionChangedHandler)
$genCard.Controls.Add($chkWeekly)

$lblLang = New-Object System.Windows.Forms.Label
$lblLang.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblLang.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblLang.Location = New-Object System.Drawing.Point(14, 198)
$lblLang.Size = New-Object System.Drawing.Size(90, 20)
$genCard.Controls.Add($lblLang)

$cmbLang = New-Object System.Windows.Forms.ComboBox
$cmbLang.Location = New-Object System.Drawing.Point(110, 195)
$cmbLang.Size = New-Object System.Drawing.Size(120, 22)
$cmbLang.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#161F30')
$cmbLang.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$cmbLang.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$cmbLang.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
$cmbLang.Font = New-Object System.Drawing.Font("Segoe UI", 9)
[void]$cmbLang.Items.Add('Türkçe')
[void]$cmbLang.Items.Add('English')
if ($script:Settings.language -eq 'en') { $cmbLang.SelectedIndex = 1 } else { $cmbLang.SelectedIndex = 0 }
$genCard.Controls.Add($cmbLang)

$cmbLang.add_SelectedIndexChanged({
    if ($script:UILoading) { return }
    $old = $script:Settings.language
    if ($cmbLang.SelectedIndex -eq 1) { $script:Settings.language = 'en' } else { $script:Settings.language = 'tr' }
    if (-not (Save-Settings)) { $script:Settings.language = $old }
    Apply-Language
})

$btnElevate = New-Object System.Windows.Forms.Button
$btnElevate.Size = New-Object System.Drawing.Size(284, 34)
$btnElevate.Location = New-Object System.Drawing.Point(14, 240)
$btnElevate.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnElevate.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#3B82F6')
$btnElevate.FlatAppearance.BorderSize = 1
$btnElevate.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$btnElevate.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#3B82F6')
$btnElevate.BackColor = [System.Drawing.Color]::Transparent
$btnElevate.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnElevate.Visible = (-not $script:IsAdmin)
$genCard.Controls.Add($btnElevate)

$btnElevate.Enabled = (-not $script:TestMode)
$btnElevate.add_Click({
    if ($script:TestMode) { return }
    try {
        # Hidden like launch.bat: closing a stray console window would kill the app
        Start-Process -FilePath $script:PsExe -ArgumentList @('-STA', '-WindowStyle', 'Hidden', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script:ScriptPath`"") -Verb RunAs
        $script:ReallyExit = $true
        $form.Close()
    } catch {
        Write-Log (T 'logElevateFail') 'warn'
    }
})

$chkRam = New-Object System.Windows.Forms.CheckBox
$chkDns = New-Object System.Windows.Forms.CheckBox
foreach ($settingControl in @($chkRam,$chkDns)) {
    $settingControl.Size = New-Object Drawing.Size(284, 28)
    $settingControl.Font = New-Object Drawing.Font('Segoe UI', 9)
    $settingControl.ForeColor = [Drawing.ColorTranslator]::FromHtml('#CBD5E1')
    $settingControl.BackColor = [Drawing.Color]::Transparent
    $settingControl.add_CheckedChanged($script:OptionChangedHandler)
    $genCard.Controls.Add($settingControl)
}
$chkRam.Tag = 'ram'; $chkRam.Location = New-Object Drawing.Point(14,128); $chkRam.Checked = $script:Settings.trimRam
$chkDns.Tag = 'dns'; $chkDns.Location = New-Object Drawing.Point(14,160); $chkDns.Checked = $script:Settings.clearDns
Register-CardHover $genCard

$statCard = Create-Card $viewSettings (New-Object System.Drawing.Point(332, 316)) (New-Object System.Drawing.Size(312, 154))

$statTitle = New-Object System.Windows.Forms.Label
$statTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$statTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$statTitle.Location = New-Object System.Drawing.Point(12, 10)
$statTitle.AutoSize = $true
$statCard.Controls.Add($statTitle)

$lblStatTotalName = New-Object System.Windows.Forms.Label
$lblStatTotalName.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblStatTotalName.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblStatTotalName.Location = New-Object System.Drawing.Point(12, 40)
$lblStatTotalName.AutoSize = $true
$statCard.Controls.Add($lblStatTotalName)

$lblStatTotalVal = New-Object System.Windows.Forms.Label
$lblStatTotalVal.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblStatTotalVal.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#10B981')
$lblStatTotalVal.Location = New-Object System.Drawing.Point(160, 40)
$lblStatTotalVal.Size = New-Object System.Drawing.Size(140, 20)
$lblStatTotalVal.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$statCard.Controls.Add($lblStatTotalVal)

$lblStatRunsName = New-Object System.Windows.Forms.Label
$lblStatRunsName.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblStatRunsName.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblStatRunsName.Location = New-Object System.Drawing.Point(12, 70)
$lblStatRunsName.AutoSize = $true
$statCard.Controls.Add($lblStatRunsName)

$lblStatRunsVal = New-Object System.Windows.Forms.Label
$lblStatRunsVal.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblStatRunsVal.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$lblStatRunsVal.Location = New-Object System.Drawing.Point(160, 70)
$lblStatRunsVal.Size = New-Object System.Drawing.Size(140, 20)
$lblStatRunsVal.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$statCard.Controls.Add($lblStatRunsVal)

$lblStatLastName = New-Object System.Windows.Forms.Label
$lblStatLastName.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lblStatLastName.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$lblStatLastName.Location = New-Object System.Drawing.Point(12, 100)
$lblStatLastName.AutoSize = $true
$statCard.Controls.Add($lblStatLastName)

$lblStatLastVal = New-Object System.Windows.Forms.Label
$lblStatLastVal.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblStatLastVal.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
$lblStatLastVal.Location = New-Object System.Drawing.Point(160, 100)
$lblStatLastVal.Size = New-Object System.Drawing.Size(140, 20)
$lblStatLastVal.TextAlign = [System.Drawing.ContentAlignment]::TopRight
$statCard.Controls.Add($lblStatLastVal)

Register-CardHover $statCard
#endregion

function Fit-ListColumns($List) {
    if (-not $List.Columns.Count) { return }
    $width = $List.ClientSize.Width
    if ($List.IsHandleCreated) { $nativeWidth = [Win32Helper]::GetClientWidth($List.Handle); if ($nativeWidth -gt 0) { $width = $nativeWidth } }
    $used = 0
    for ($i = 0; $i -lt ($List.Columns.Count - 1); $i++) { $used += $List.Columns[$i].Width }
    $last = $List.Columns[$List.Columns.Count - 1]
    $newWidth = [Math]::Max(60,$width - $used)
    if ($last.Width -ne $newWidth) { $last.Width = $newWidth }
}
function Set-ListTheme($List) {
    $List.OwnerDraw = $true
    $List.add_ClientSizeChanged({ param($sender,$e) Fit-ListColumns $sender })
    Fit-ListColumns $List
    $List.add_DrawColumnHeader({ param($sender,$e)
        $brush = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#161F30'))
        try { $e.Graphics.FillRectangle($brush,$e.Bounds); [Windows.Forms.TextRenderer]::DrawText($e.Graphics,$e.Header.Text,$sender.Font,$e.Bounds,[Drawing.ColorTranslator]::FromHtml('#E2E8F0'),[Windows.Forms.TextFormatFlags]'Left,VerticalCenter,EndEllipsis') } finally { $brush.Dispose() }
    })
    $List.add_DrawItem({ param($sender,$e) $e.DrawDefault = $true })
    $List.add_DrawSubItem({ param($sender,$e) $e.DrawDefault = $true })
}
function New-EmptyState($Parent,$Y,$Height) {
    $label = [Windows.Forms.Label]::new()
    $label.Location = [Drawing.Point]::new(24,$Y)
    $label.Size = [Drawing.Size]::new(596,$Height)
    $label.Font = [Drawing.Font]::new('Segoe UI',9)
    $label.ForeColor = [Drawing.ColorTranslator]::FromHtml('#94A3B8')
    $label.BackColor = [Drawing.ColorTranslator]::FromHtml('#0B0F19')
    $label.TextAlign = [Drawing.ContentAlignment]::MiddleCenter
    $Parent.Controls.Add($label)
    $label.BringToFront()
    return $label
}

#region 14. Disk analysis view
$diskCard = Create-Card $viewDisk (New-Object System.Drawing.Point(0, 4)) (New-Object System.Drawing.Size(644, 400))

$diskTitle = New-Object System.Windows.Forms.Label
$diskTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$diskTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$diskTitle.Location = New-Object System.Drawing.Point(12, 10)
$diskTitle.AutoSize = $true
$diskCard.Controls.Add($diskTitle)

$diskDesc = New-Object System.Windows.Forms.Label
$diskDesc.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$diskDesc.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
$diskDesc.Location = New-Object System.Drawing.Point(12, 30)
$diskDesc.Size = New-Object System.Drawing.Size(330, 30)
$diskDesc.AutoEllipsis = $true
$diskCard.Controls.Add($diskDesc)

$btnAnalyze = New-Object System.Windows.Forms.Button
$btnAnalyze.Size = New-Object System.Drawing.Size(130, 32)
$btnAnalyze.Location = New-Object System.Drawing.Point(500, 14)
$btnAnalyze.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnAnalyze.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#3B82F6')
$btnAnalyze.FlatAppearance.BorderSize = 1
$btnAnalyze.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$btnAnalyze.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#3B82F6')
$btnAnalyze.BackColor = [System.Drawing.Color]::Transparent
$btnAnalyze.Cursor = [System.Windows.Forms.Cursors]::Hand
$diskCard.Controls.Add($btnAnalyze)

$btnDiskFolder = [Windows.Forms.Button]::new()
$btnDiskFolder.Size = $btnAnalyze.Size
$btnDiskFolder.Location = [Drawing.Point]::new(358,14)
$btnDiskFolder.FlatStyle = $btnAnalyze.FlatStyle
$btnDiskFolder.FlatAppearance.BorderColor = $btnAnalyze.FlatAppearance.BorderColor
$btnDiskFolder.Font = $btnAnalyze.Font
$btnDiskFolder.ForeColor = $btnAnalyze.ForeColor
$btnDiskFolder.Cursor = $btnAnalyze.Cursor
$diskCard.Controls.Add($btnDiskFolder)

$lvDisk = New-Object System.Windows.Forms.ListView
$lvDisk.Location = New-Object System.Drawing.Point(12, 64)
$lvDisk.Size = New-Object System.Drawing.Size(620, 322)
$lvDisk.View = [System.Windows.Forms.View]::Details
$lvDisk.FullRowSelect = $true
$lvDisk.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
$lvDisk.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#E2E8F0')
$lvDisk.BorderStyle = [System.Windows.Forms.BorderStyle]::None
$lvDisk.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$lvDisk.HeaderStyle = [System.Windows.Forms.ColumnHeaderStyle]::Nonclickable
[void]$lvDisk.Columns.Add('Folder', 450)
[void]$lvDisk.Columns.Add('Size', 140)
$diskCard.Controls.Add($lvDisk)
Set-ListTheme $lvDisk
$lblDiskEmpty = New-EmptyState $diskCard 116 100

Register-CardHover $diskCard
#endregion

#region 14b. Fotokapan (spike trap) view
function New-ViewLabel($Parent, $X, $Y, $Size, $Bold, $Color) {
    $l = New-Object System.Windows.Forms.Label
    $style = [System.Drawing.FontStyle]::Regular
    if ($Bold) { $style = [System.Drawing.FontStyle]::Bold }
    $l.Font = New-Object System.Drawing.Font("Segoe UI", $Size, $style)
    $l.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($Color)
    $l.Location = New-Object System.Drawing.Point($X, $Y)
    $l.AutoSize = $true
    $Parent.Controls.Add($l)
    return $l
}

function New-ViewButton($Parent, $X, $Y, $Color) {
    $b = New-Object System.Windows.Forms.Button
    $b.Size = New-Object System.Drawing.Size(104, 30)
    $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml($Color)
    $b.FlatAppearance.BorderSize = 1
    $b.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($Color)
    $b.BackColor = [System.Drawing.Color]::Transparent
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $Parent.Controls.Add($b)
    return $b
}

function New-ViewList($Parent, $X, $Y, $W, $H, [int[]]$Widths) {
    $lv = New-Object System.Windows.Forms.ListView
    $lv.Location = New-Object System.Drawing.Point($X, $Y)
    $lv.Size = New-Object System.Drawing.Size($W, $H)
    $lv.View = [System.Windows.Forms.View]::Details
    $lv.FullRowSelect = $true
    $lv.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
    $lv.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#E2E8F0')
    $lv.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $lv.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lv.HeaderStyle = [System.Windows.Forms.ColumnHeaderStyle]::Nonclickable
    foreach ($w in $Widths) { [void]$lv.Columns.Add('', $w) }
    $Parent.Controls.Add($lv)
    Set-ListTheme $lv
    return $lv
}

$trapCard = Create-Card $viewTrap (New-Object System.Drawing.Point(0, 4)) (New-Object System.Drawing.Size(644, 124))
$trapTitle = New-ViewLabel $trapCard 12 10 9 $true '#94A3B8'
$lblTrapState = New-ViewLabel $trapCard 12 26 13 $true '#94A3B8'
$lblTrapDetail = New-ViewLabel $trapCard 12 56 9 $false '#94A3B8'
$lblTrapDetail.AutoSize = $false
$lblTrapDetail.Size = New-Object System.Drawing.Size(284, 36)
$btnTrapInstall = New-ViewButton $trapCard 304 56 '#3B82F6'
$btnTrapRemove = New-ViewButton $trapCard 416 56 '#F87171'
$btnTrapLog = New-ViewButton $trapCard 528 56 '#94A3B8'

# Fotokapan preferences sit with the trap they configure. Changing command-line
# recording takes effect at the next Install / Update.
$script:TrapOptionChangedHandler = {
    param($sender, $e)
    if ($script:UILoading) { return }
    $key = [string]$sender.Tag
    $old = [bool]$script:Settings[$key]
    $script:Settings[$key] = $sender.Checked
    if (-not (Save-Settings)) {
        $script:Settings[$key] = $old
        $script:UILoading = $true
        try { $sender.Checked = $old } finally { $script:UILoading = $false }
        return
    }
    if ($key -eq 'trapRecordCommandLines') { $script:Sync.TrapRecordCmd = [bool]$sender.Checked; Write-Log (T 'logTrapCmdChanged') 'warn' }
}
$chkTrapNotify = New-Object System.Windows.Forms.CheckBox
$chkTrapCmd = New-Object System.Windows.Forms.CheckBox
foreach ($trapOption in @($chkTrapNotify, $chkTrapCmd)) {
    $trapOption.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $trapOption.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#CBD5E1')
    $trapOption.BackColor = [System.Drawing.Color]::Transparent
    $trapOption.add_CheckedChanged($script:TrapOptionChangedHandler)
    $trapCard.Controls.Add($trapOption)
}
$chkTrapNotify.Tag = 'trapNotify'; $chkTrapNotify.Location = New-Object System.Drawing.Point(14, 96); $chkTrapNotify.Size = New-Object System.Drawing.Size(250, 22)
$chkTrapCmd.Tag = 'trapRecordCommandLines'; $chkTrapCmd.Location = New-Object System.Drawing.Point(270, 96); $chkTrapCmd.Size = New-Object System.Drawing.Size(362, 22)
$script:UILoading = $true
try { $chkTrapNotify.Checked = [bool]$script:Settings.trapNotify; $chkTrapCmd.Checked = [bool]$script:Settings.trapRecordCommandLines } finally { $script:UILoading = $false }

function New-TrapPageButton($X, [string]$Page) {
    $b = New-Object System.Windows.Forms.Button
    $b.Size = New-Object System.Drawing.Size(80, 24)
    $b.Location = New-Object System.Drawing.Point($X, 8)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 0
    $b.Font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.Tag = $Page
    $trapCard.Controls.Add($b)
    return $b
}
$btnTrapPageSummary = New-TrapPageButton 468 'summary'
$btnTrapPageRecords = New-TrapPageButton 552 'records'
Register-CardHover $trapCard

function New-TrapPage {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point(0, 134)
    $p.Size = New-Object System.Drawing.Size(644, 344)
    $p.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#0B0F19')
    $viewTrap.Controls.Add($p)
    return $p
}
$trapPageSummary = New-TrapPage
$trapPageRecords = New-TrapPage
$trapPageRecords.Visible = $false

# Summary page: full-width diagnosis (advice texts can run to ~200 characters),
# then the culprit table with the hour-of-day distribution beside it.
$trapDiagCard = Create-Card $trapPageSummary (New-Object System.Drawing.Point(0, 0)) (New-Object System.Drawing.Size(644, 150))
$trapDiagTitle = New-ViewLabel $trapDiagCard 12 8 9 $true '#94A3B8'
$lblTrapDiag = @()
foreach ($i in 0..2) {
    $l = New-ViewLabel $trapDiagCard 12 (28 + $i * 40) 8.5 $false '#CBD5E1'
    $l.AutoSize = $false
    $l.Size = New-Object System.Drawing.Size(620, 38)
    $lblTrapDiag += $l
}
Register-CardHover $trapDiagCard

$trapTopCard = Create-Card $trapPageSummary (New-Object System.Drawing.Point(0, 156)) (New-Object System.Drawing.Size(644, 186))
$trapTopTitle = New-ViewLabel $trapTopCard 12 8 9 $true '#94A3B8'
$lvTrapTop = New-ViewList $trapTopCard 12 28 392 150 @(160, 60, 75, 80)
$lblTrapTopEmpty = New-EmptyState $trapTopCard 70 60
$lblTrapTopEmpty.Width = 368
$trapHoursTitle = New-ViewLabel $trapTopCard 416 8 9 $true '#94A3B8'
$pnlTrapHours = New-Object System.Windows.Forms.Panel
$pnlTrapHours.Location = New-Object System.Drawing.Point(416, 28)
$pnlTrapHours.Size = New-Object System.Drawing.Size(216, 150)
$pnlTrapHours.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#161F30')
$pnlTrapHours.AccessibleRole = [System.Windows.Forms.AccessibleRole]::Chart
$trapTopCard.Controls.Add($pnlTrapHours)
$script:TrapHours = New-Object int[] 24
# 24 bars, the busiest hour in amber; every GDI object is disposed per paint
$pnlTrapHours.add_Paint({
    param($sender, $e)
    $h = $script:TrapHours
    $max = ($h | Measure-Object -Maximum).Maximum
    $chartH = $sender.Height - 16
    $barW = [Math]::Floor($sender.Width / 24)
    $bar = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#3B82F6'))
    $peak = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#F59E0B'))
    $axis = New-Object System.Drawing.SolidBrush ([System.Drawing.ColorTranslator]::FromHtml('#94A3B8'))
    $font = New-Object System.Drawing.Font('Segoe UI', 7)
    try {
        for ($i = 0; $i -lt 24; $i++) {
            $x = $i * $barW
            if ($max -gt 0 -and $h[$i] -gt 0) {
                $bh = [Math]::Max(2, [int]($chartH * $h[$i] / $max))
                $brush = $bar
                if ($h[$i] -eq $max) { $brush = $peak }
                $e.Graphics.FillRectangle($brush, $x + 1, $chartH - $bh, $barW - 2, $bh)
            }
            if (($i % 6) -eq 0) { $e.Graphics.DrawString(('{0:D2}' -f $i), $font, $axis, [single]$x, [single]($chartH + 2)) }
        }
    } finally {
        $bar.Dispose(); $peak.Dispose(); $axis.Dispose(); $font.Dispose()
    }
})
Register-CardHover $trapTopCard

# Records page: every spike of the last 7 days and the report export
$trapRecentCard = Create-Card $trapPageRecords (New-Object System.Drawing.Point(0, 0)) (New-Object System.Drawing.Size(644, 342))
$trapRecentTitle = New-ViewLabel $trapRecentCard 12 10 9 $true '#94A3B8'
$btnTrapExport = New-ViewButton $trapRecentCard 512 4 '#3B82F6'
$btnTrapExport.Size = New-Object System.Drawing.Size(120, 28)
$lvTrapRecent = New-ViewList $trapRecentCard 12 38 620 296 @(110, 64, 56, 230, 140)
$lblTrapRecentEmpty = New-EmptyState $trapRecentCard 140 60
Register-CardHover $trapRecentCard

function Show-TrapPage([string]$Page) {
    $script:TrapPage = $Page
    $trapPageSummary.Visible = ($Page -eq 'summary')
    $trapPageRecords.Visible = ($Page -eq 'records')
    foreach ($b in $btnTrapPageSummary, $btnTrapPageRecords) {
        if ($b.Tag -eq $Page) {
            $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#F8FAFC')
            $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1E293B')
        } else {
            $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
            $b.BackColor = [System.Drawing.Color]::Transparent
        }
    }
}
$script:TrapPageClick = {
    param($sender, $e)
    Show-TrapPage $sender.Tag
}
$btnTrapPageSummary.add_Click($script:TrapPageClick)
$btnTrapPageRecords.add_Click($script:TrapPageClick)
Show-TrapPage 'summary'

$script:TrapDiagColors = @{
    defender = '#F59E0B'; unattributed = '#F87171'; drivers = '#FB7185'; game = '#A78BFA'; devtools = '#38BDF8'
    browser = '#34D399'; windows = '#94A3B8'; scheduled = '#FBBF24'; other = '#CBD5E1'
}

$script:TrapProc = $null
$script:TrapLastState = $null
$script:TrapSig = $null

function Set-TrapStateLabel($St) {
    $detail = (T 'trapDetailNone')
    if ($St.LegacyRunning)       { $key = 'trapStLegacy';   $color = '#F59E0B'; $detail = (T 'trapDetailLegacy') }
    elseif (-not $St.Installed)  { $key = 'trapStOff';      $color = '#94A3B8' }
    elseif ($St.Running)         { $key = 'trapStRunning';  $color = '#10B981' }
    else                         { $key = 'trapStStarting'; $color = '#3B82F6' }
    $lblTrapState.Text = (T $key)
    $lblTrapState.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($color)
    if ($St.Installed -and $St.Running -and $St.Beat) {
        $detail = [string]::Format((T 'trapDetail'), $St.Beat.ToString('HH:mm:ss'), $St.Threshold, $St.Spikes)
    }
    $lblTrapDetail.Text = $detail
}

function Update-TrapButtons {
    $idle = -not $script:TrapProc
    $st = $script:TrapLastState
    $btnTrapInstall.Text = $(if ($script:Settings.trapEnabled) { T 'btnTrapOff' } else { T 'btnTrapOn' })
    $btnTrapInstall.Enabled = $idle
    $btnTrapRemove.Visible = [bool]($st -and $st.LegacyTask)
    $btnTrapRemove.Enabled = $idle
}

# The on/off switch: saves the preference and starts or stops the sampler.
function Set-TrapEnabled([bool]$Enabled) {
    $old = [bool]$script:Settings.trapEnabled
    $script:Settings.trapEnabled = $Enabled
    if (-not (Save-Settings)) { $script:Settings.trapEnabled = $old; return }
    if ($Enabled) {
        if (Start-TrapSampler) { Write-Log (T 'logTrapOn') 'success' }
        elseif ((Get-LegacyTrapTask).Running) { Write-Log (T 'trapDetailLegacy') 'warn' }
    } else {
        Stop-TrapSampler
        Write-Log (T 'logTrapOff') 'info'
    }
    $script:TrapSig = $null
    Update-TrapView
}

function Update-TrapContent($Episodes, $St) {
    # Diagnosis: the three largest findings, coloured by category
    $findings = @(Get-TrapDiagnosis $Episodes)
    $script:TrapFindingCount = $findings.Count
    for ($i = 0; $i -lt 3; $i++) {
        $l = $lblTrapDiag[$i]
        if ($i -lt $findings.Count) {
            $l.Text = [char]0x2022 + ' ' + (Format-TrapFinding $findings[$i])
            $l.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($script:TrapDiagColors[[string]$findings[$i].Category])
        } elseif ($i -eq 0) {
            $l.Text = (T 'diag_none')
            $l.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
        } else {
            $l.Text = ''
        }
    }
    $script:TrapHours = Get-TrapHourHistogram $Episodes
    $pnlTrapHours.Invalidate()

    $lvTrapTop.BeginUpdate()
    $lvTrapTop.Items.Clear()
    foreach ($c in (Get-TrapCulprits $Episodes | Select-Object -First 8)) {
        $item = New-Object System.Windows.Forms.ListViewItem((Get-TrapCulpritText $c.Name))
        [void]$item.SubItems.Add([string]$c.Count)
        [void]$item.SubItems.Add(('{0:N0}%' -f ($c.Sum / $c.Count)))
        [void]$item.SubItems.Add((ConvertFrom-TrapTime $c.Last).ToString('dd.MM HH:mm'))
        [void]$lvTrapTop.Items.Add($item)
    }
    $lvTrapTop.EndUpdate()
    Fit-ListColumns $lvTrapTop
    $lblTrapTopEmpty.Visible = ($lvTrapTop.Items.Count -eq 0)

    $lvTrapRecent.BeginUpdate()
    $lvTrapRecent.Items.Clear()
    for ($i = $Episodes.Count - 1; $i -ge 0; $i--) {
        $ep = $Episodes[$i]
        $c = Get-TrapCulprit $ep.Start
        if ($null -ne $ep.Duration) { $dur = [string]::Format((T 'trapSec'), $ep.Duration) }
        elseif ($ep.Cut -or -not $St.Running) { $dur = (T 'trapCut') }
        else { $dur = (T 'trapOngoing') }
        $peak = ''
        if ($null -ne $ep.Peak) { $peak = '{0}%' -f $ep.Peak }
        $notes = @()
        if ($ep.Defender -eq 'scan') { $notes += (T 'trapNoteScan') }
        elseif ($ep.Defender -eq 'realtime') { $notes += (T 'trapNoteRealtime') }
        $top0 = @($ep.Start.top | Where-Object { $_ }) | Select-Object -First 1
        if (Test-TrapScheduled $top0) { $notes += (T 'trapNoteScheduled') }
        $item = New-Object System.Windows.Forms.ListViewItem((ConvertFrom-TrapTime $ep.Start.t).ToString('dd.MM HH:mm:ss'))
        [void]$item.SubItems.Add($dur)
        [void]$item.SubItems.Add($peak)
        [void]$item.SubItems.Add(('{0}  {1:N0}%' -f (Get-TrapCulpritText $c.Name), $c.Pct))
        [void]$item.SubItems.Add(($notes -join ', '))
        [void]$lvTrapRecent.Items.Add($item)
    }
    $lvTrapRecent.EndUpdate()
    Fit-ListColumns $lvTrapRecent
    $lblTrapRecentEmpty.Visible = ($lvTrapRecent.Items.Count -eq 0)
}

function Update-TrapView {
    try {
        $st = Get-TrapState
        $script:TrapLastState = $st
        Set-TrapStateLabel $st
        $records = Read-TrapRecords -LegacyDir $script:TrapLegacyDir
        # Rebuild the lists only when the data, the language or the state changed.
        $last = ''
        if ($records.Count) { $last = [string]$records[$records.Count - 1].t }
        $sig = '{0}|{1}|{2}|{3}' -f $records.Count, $last, $script:Settings.language, $st.Running
        if ($sig -ne $script:TrapSig) {
            $script:TrapSig = $sig
            Update-TrapContent (Get-TrapEpisodes $records) $st
        }
        Update-TrapButtons
    } catch {
        if (-not $script:TrapErrorShown) {
            $script:TrapErrorShown = $true
            Write-Log ([string]::Format((T 'logError'), $_.Exception.Message)) 'error'
        }
    }
}

function Start-TrapAction([string]$Mode) {
    if ($script:TestMode) { return }
    if ($script:TrapProc) { Write-Log (T 'logBusy') 'warn'; return }
    if (-not (Test-Path -LiteralPath $script:TrapScript)) { Write-Log (T 'logTrapNoScript') 'error'; return }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"{0}"' -f $script:TrapScript), ('-' + $Mode))
    if ($Mode -eq 'Install') { $argList += @('-ReaderSid',[Security.Principal.WindowsIdentity]::GetCurrent().User.Value) }
    if ($Mode -eq 'Install' -and $script:Settings.trapRecordCommandLines) { $argList += '-RecordCommandLines' }
    $sp = @{ FilePath = $script:PsExe; ArgumentList = $argList; PassThru = $true; WindowStyle = 'Hidden' }
    # Registering a SYSTEM task needs elevation: ask through UAC when not admin.
    if (-not $script:IsAdmin) { $sp.Verb = 'RunAs' }
    try {
        $script:TrapProc = Start-Process @sp
        $script:TrapMode = $Mode
        $script:TrapStarted = Get-Date
        if ($Mode -eq 'Install') { Write-Log (T 'logTrapInstallStart') 'info' } else { Write-Log (T 'logTrapRemoveStart') 'info' }
    } catch {
        $script:TrapProc = $null
        if ($_.Exception.Message -match 'cancel|iptal') { Write-Log (T 'logTrapCancelled') 'warn' }
        else { Write-Log ([string]::Format((T 'logError'), $_.Exception.Message)) 'error' }
    }
    Update-TrapButtons
}

# Polled by the pump timer: reports how the install/uninstall run ended.
function Complete-TrapAction {
    $done = $false; $code = $null
    try {
        if ($script:TrapProc.HasExited) { $done = $true; $code = $script:TrapProc.ExitCode }
    } catch {
        # No access to the elevated process: give it time, then just refresh.
        $done = ((Get-Date) - $script:TrapStarted).TotalSeconds -gt 20
    }
    if (-not $done) { return }
    if ($code -eq 0) {
        if ($script:TrapMode -eq 'Install') { Write-Log (T 'logTrapInstalled') 'success' } else { Write-Log (T 'logTrapRemoved') 'success' }
    } elseif ($null -ne $code) {
        Write-Log ([string]::Format((T 'logTrapFailed'), $code)) 'error'
    }
    try { $script:TrapProc.Dispose() } catch {}
    $script:TrapProc = $null
    $script:TrapSig = $null
    # With the old SYSTEM task gone the embedded recorder takes over.
    if ($script:TrapMode -eq 'Uninstall') { [void](Start-TrapSampler) }
    Update-TrapView
}

$btnTrapInstall.add_Click({ Set-TrapEnabled (-not [bool]$script:Settings.trapEnabled) })
$btnTrapRemove.add_Click({
    $answer = [System.Windows.Forms.MessageBox]::Show((T 'trapConfirmRemove'), 'OpenRelax',
        [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) { Start-TrapAction 'Uninstall' }
})
$btnTrapLog.add_Click({
    # The embedded recorder keeps its records next to the settings: open that folder.
    [void][IO.Directory]::CreateDirectory($script:TrapDir)
    Start-Process explorer.exe -ArgumentList ('"{0}"' -f $script:TrapDir)
})

# Writes the 7-day diagnosis as Markdown (Documents\OpenRelax, or the given folder) and returns its path.
function Export-TrapReport([string]$Folder) {
    $text = Format-TrapReport (Get-TrapState) (Get-TrapEpisodes (Read-TrapRecords -LegacyDir $script:TrapLegacyDir))
    if ($Folder) { return (Save-TrapReport $text $Folder) }
    return (Save-TrapReport $text)
}
$btnTrapExport.add_Click({
    try {
        $path = Export-TrapReport
        Write-Log ([string]::Format((T 'logTrapReportSaved'), $path)) 'success'
        # .md may have no associated app: fall back to Notepad
        try { Start-Process -FilePath $path } catch { Start-Process notepad.exe -ArgumentList ('"{0}"' -f $path) }
    } catch {
        Write-Log ([string]::Format((T 'logError'), $_.Exception.Message)) 'error'
    }
})

$script:TrapNotifiedT = $null
$script:TrapNotifiedAt = [datetime]::MinValue
$script:BalloonIsTrap = $false

# Called by the monitoring timer every 30 s while trapNotify is on.
function Invoke-TrapNotify {
    if ($script:TestMode -or -not $script:Settings.trapNotify) { return }
    try {
        $n = Get-TrapNotification (Read-TrapRecords -Days 1 -LegacyDir $script:TrapLegacyDir) $script:TrapNotifiedT $script:TrapNotifiedAt (Get-Date)
        $script:TrapNotifiedT = $n.LastT
        if (-not $n.Show) { return }
        $script:TrapNotifiedAt = Get-Date
        $c = Get-TrapCulprit $n.Record
        $script:BalloonIsTrap = $true
        $notifyIcon.BalloonTipTitle = (T 'trapBalloonTitle')
        $notifyIcon.BalloonTipText = [string]::Format((T 'trapBalloon'), (ConvertFrom-TrapTime $n.Record.t).ToString('HH:mm'), (Get-TrapCulpritText $c.Name), ('{0:N0}' -f $c.Pct))
        $notifyIcon.ShowBalloonTip(5000)
    } catch {
        if (-not $script:TrapNotifyErrorShown) {
            $script:TrapNotifyErrorShown = $true
            Write-Log ([string]::Format((T 'logError'), $_.Exception.Message)) 'error'
        }
    }
}
#endregion

#region 14c. Maintenance tools
$toolsCard = Create-Card $viewTools ([Drawing.Point]::new(0,4)) ([Drawing.Size]::new(644,470))
$toolsTitle = New-ViewLabel $toolsCard 12 10 9 $true '#94A3B8'
$btnToolsDuplicates = New-ViewButton $toolsCard 12 34 '#60A5FA'
$btnToolsApps = New-ViewButton $toolsCard 144 34 '#60A5FA'
$btnToolsStartup = New-ViewButton $toolsCard 276 34 '#60A5FA'
$btnToolsUpdates = New-ViewButton $toolsCard 408 34 '#60A5FA'
$btnToolsCancel = New-ViewButton $toolsCard 540 34 '#FCA5A5'
$btnToolsCancel.Width = 92
$btnToolsCancel.Enabled = $false
$toolsScanButtons = @($btnToolsDuplicates,$btnToolsApps,$btnToolsStartup,$btnToolsUpdates)
$toolsKinds = @('Duplicates','Apps','Startup','Updates')
for ($i = 0; $i -lt $toolsScanButtons.Count; $i++) {
    $toolsScanButtons[$i].Width = 126
    $toolsScanButtons[$i].Tag = $toolsKinds[$i]
    $toolsScanButtons[$i].Add_Click({
        param($sender, $e)
        Start-ToolsScan $sender.Tag
    })
}
$btnToolsCancel.Add_Click({
    $script:Sync.CancelTools = $true
    $btnToolsCancel.Enabled = $false
    Update-ToolsStatus
})

$toolsStatus = New-ViewLabel $toolsCard 12 77 9 $false '#CBD5E1'
$lvTools = New-ViewList $toolsCard 12 104 620 304 @(72,100,440)
$lvTools.MultiSelect = $false
$lvTools.ShowItemToolTips = $true
$txtToolUpdates = [Windows.Forms.TextBox]::new()
$txtToolUpdates.Location = $lvTools.Location
$txtToolUpdates.Size = $lvTools.Size
$txtToolUpdates.Multiline = $true
$txtToolUpdates.ReadOnly = $true
$txtToolUpdates.WordWrap = $false
$txtToolUpdates.ScrollBars = [Windows.Forms.ScrollBars]::Both
$txtToolUpdates.Font = [Drawing.Font]::new('Consolas',9)
$txtToolUpdates.BackColor = $lvTools.BackColor
$txtToolUpdates.ForeColor = $lvTools.ForeColor
$txtToolUpdates.Visible = $false
$toolsCard.Controls.Add($txtToolUpdates)

$btnToolsCopyPath = New-ViewButton $toolsCard 540 424 '#94A3B8'
$btnToolsCopyPath.Width = 92
$btnToolsCopyPath.Enabled = $false
$lvTools.Add_SelectedIndexChanged({
    $btnToolsCopyPath.Enabled = ($script:LastToolsResult.Kind -eq 'Duplicates' -and $lvTools.SelectedItems.Count -eq 1)
})
$btnToolsCopyPath.Add_Click({
    if ($script:LastToolsResult.Kind -ne 'Duplicates' -or $lvTools.SelectedItems.Count -ne 1) { return }
    try { [Windows.Forms.Clipboard]::SetText([string]$lvTools.SelectedItems[0].Tag) }
    catch { $toolsStatus.Text = T 'toolsCopyFailed' }
})

$btnToolsWinApps = New-ViewButton $toolsCard 12 424 '#94A3B8'
$btnToolsWinStartup = New-ViewButton $toolsCard 180 424 '#94A3B8'
$btnToolsWinUpdate = New-ViewButton $toolsCard 348 424 '#94A3B8'
$toolsWindowsButtons = @($btnToolsWinApps,$btnToolsWinStartup,$btnToolsWinUpdate)
$toolsWindowsPages = @('ms-settings:appsfeatures','ms-settings:startupapps','ms-settings:windowsupdate')
for ($i = 0; $i -lt $toolsWindowsButtons.Count; $i++) {
    $toolsWindowsButtons[$i].Width = 156
    $toolsWindowsButtons[$i].Tag = $toolsWindowsPages[$i]
    $toolsWindowsButtons[$i].Enabled = -not $script:TestMode
    $toolsWindowsButtons[$i].Add_Click({
        param($sender, $e)
        if ($script:TestMode) { return }
        try { Start-Process -FilePath ([string]$sender.Tag) -ErrorAction Stop }
        catch { $toolsStatus.Text = T 'toolsSettingsFailed' }
    })
}

function Select-AnalysisFolder {
    if ($script:TestMode) { return $FixtureRoot }
    $dialog = [Windows.Forms.FolderBrowserDialog]::new()
    try {
        $dialog.Description = T 'toolsPickFolder'
        $dialog.ShowNewFolderButton = $false
        $documents = [Environment]::GetFolderPath('MyDocuments')
        if ($documents) { $dialog.SelectedPath = $documents }
        if ($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) { return $dialog.SelectedPath }
    } finally { $dialog.Dispose() }
}

function Set-ToolsColumns([string]$Kind) {
    $labels = switch ($Kind) {
        'Apps' { 'toolsName','toolsVersion','toolsPublisher','toolsScope' }
        'Startup' { 'toolsName','toolsSource','toolsScope' }
        default { 'toolsGroup','toolsFile','colSize','colFolder' }
    }
    $widths = switch ($Kind) {
        'Apps' { 252,96,164,95 }
        'Startup' { 300,196,95 }
        default { 56,180,78,292 }
    }
    $lvTools.Columns.Clear()
    for ($i = 0; $i -lt $labels.Count; $i++) {
        [void]$lvTools.Columns.Add((T $labels[$i]), $widths[$i])
    }
    Fit-ListColumns $lvTools
}

function Update-ToolsStatus {
    $btnToolsCancel.Text = if ($script:Sync.CancelTools) { T 'toolsCancelling' } else { T 'toolsCancel' }
    $btnToolsCancel.AccessibleName = $btnToolsCancel.Text
    $r = $script:LastToolsResult
    $toolsStatus.Text = if ($script:ToolsKind) { T 'toolsWorking' }
        elseif (-not $r) { T 'toolsIdle' }
        elseif ($r.Kind -eq 'Updates') {
            switch ($r.UpdateState) {
                'Available' { if ($r.Status -eq 'Success') { T 'toolsUpdateDone' } else { T 'toolsUpdateFailed' } }
                'Unavailable' { T 'toolsUpdateAbsent' }
                'Timeout' { T 'toolsUpdateTimed' }
                default { T 'toolsUpdateFailed' }
            }
        }
        elseif ($r.Cancelled) { (T 'toolsStopped') -f $r.Rows.Count }
        elseif ($r.Status -eq 'Failed') { T 'toolsFailed' }
        elseif ($r.Status -eq 'Partial') { (T 'toolsPartial') -f $r.Rows.Count,$r.Skipped }
        else { (T 'toolsSuccess') -f $r.Rows.Count }
}

function Show-ToolsRows {
    $r = $script:LastToolsResult
    $kind = if ($script:ToolsKind) { $script:ToolsKind } elseif ($r) { $r.Kind }
    $lvTools.Visible = ($kind -ne 'Updates')
    $txtToolUpdates.Visible = ($kind -eq 'Updates')
    $txtToolUpdates.Text = [string]$r.UpdateOutput
    $btnToolsCopyPath.Enabled = $false
    foreach ($button in $toolsScanButtons) {
        $button.BackColor = if ($button.Tag -eq $kind) { [Drawing.ColorTranslator]::FromHtml('#1E3047') }
            else { [Drawing.Color]::Transparent }
    }
    $lvTools.BeginUpdate()
    try {
        $lvTools.Items.Clear()
        Set-ToolsColumns $kind
        foreach ($row in $r.Rows) {
            switch ($kind) {
                'Apps' {
                    $values = @($row.Name,$row.Version,$row.Publisher,(T ('tools' + $row.Scope)))
                }
                'Startup' {
                    $source = if ($row.Source -eq 'Startup Folder') { T 'toolsStartupFolder' } else { $row.Source }
                    $values = @($row.Name,$source,(T ('tools' + $row.Scope)))
                }
                default {
                    $values = @($row.Group,[IO.Path]::GetFileName($row.Path),(Format-Bytes $row.Size),[IO.Path]::GetDirectoryName($row.Path))
                }
            }
            $item = [Windows.Forms.ListViewItem]::new([string[]]$values)
            if ($kind -eq 'Duplicates') { $item.Tag = $row.Path; $item.ToolTipText = $row.Path }
            else { $item.ToolTipText = $row.Name }
            [void]$lvTools.Items.Add($item)
        }
        Fit-ListColumns $lvTools
    } finally { $lvTools.EndUpdate() }
    Update-ToolsStatus
}

function Start-ToolsScan([string]$Kind) {
    if ($script:Sync.Busy) { $toolsStatus.Text = T 'logBusy'; return }
    $target = $null
    if ($Kind -eq 'Duplicates') {
        $target = Select-AnalysisFolder
        if (-not $target) { return }
    }
    if ($script:Sync.Busy -or $script:ExitRequested) { return }
    $script:LastToolsResult = $null
    $script:ToolsKind = $Kind
    $script:Sync.CancelTools = $false
    foreach ($button in $toolsScanButtons) { $button.Enabled = $false }
    $btnToolsCancel.Enabled = ($Kind -eq 'Duplicates')
    Show-ToolsRows
    try {
        Start-EngineTask $script:ToolsTaskCode @{
            Kind = $Kind; Target = $target; TestMode = $script:TestMode
            LibraryDir = (Join-Path $PSScriptRoot 'lib')
        }
        Update-Status
    } catch { Complete-ToolsScan @{ Kind = $Kind; Status = 'Failed'; Rows = @(); Skipped = 0 } }
}

function Complete-ToolsScan($Result) {
    $script:LastToolsResult = $Result
    $script:ToolsKind = $null
    $script:Sync.CancelTools = $false
    $script:Sync.Busy = $false
    $btnToolsCancel.Enabled = $false
    foreach ($button in $toolsScanButtons) { $button.Enabled = $true }
    Show-ToolsRows
    Update-Status
}
#endregion

#region 15. System tray icon
$notifyIcon = New-Object System.Windows.Forms.NotifyIcon
$notifyIcon.Icon = $script:AppIcon
$notifyIcon.Text = "OpenRelax PC Care"
$notifyIcon.Visible = $true

$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$miShow = $trayMenu.Items.Add("Show")
$miTrap = $trayMenu.Items.Add("Spike Trap")
$miClean = $trayMenu.Items.Add("Clean")
[void]$trayMenu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
$miExit = $trayMenu.Items.Add("Exit")
$notifyIcon.ContextMenuStrip = $trayMenu

function Show-MainWindow {
    $form.Show()
    $form.WindowState = [System.Windows.Forms.FormWindowState]::Normal
    $form.Activate()
}

function Hide-ToTray {
    $form.Hide()
    if (-not $script:BalloonShown) {
        $script:BalloonShown = $true
        $script:BalloonIsTrap = $false
        $notifyIcon.BalloonTipTitle = "OpenRelax"
        $notifyIcon.BalloonTipText = (T 'trayBalloon')
        $notifyIcon.ShowBalloonTip(2500)
    }
}

$notifyIcon.add_DoubleClick({ Show-MainWindow })
# A spike balloon opens the Fotokapan tab; the tray-minimize balloon just the window.
$notifyIcon.add_BalloonTipClicked({
    Show-MainWindow
    if ($script:BalloonIsTrap) { Show-View 'trap'; Show-TrapPage 'records' }
    $script:BalloonIsTrap = $false
})
$miShow.add_Click({ Show-MainWindow })
$miTrap.add_Click({ Show-MainWindow; Show-View 'trap' })
$miClean.add_Click({ Show-MainWindow; $btnOneClick.PerformClick() })
$miExit.add_Click({
    $script:ReallyExit = $true
    $form.Close()
})

$btnClose.add_Click({
    if ($script:Settings.closeToTray) {
        Hide-ToTray
    } else {
        $script:ReallyExit = $true
        $form.Close()
    }
})

$form.add_KeyDown({
    param($sender, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) {
        if ($script:Settings.closeToTray) { Hide-ToTray }
        else { $script:ReallyExit = $true; $form.Close() }
    }
})
#endregion

#region 16. Logging
function Write-Log {
    param(
        [string]$Message,
        [string]$Type = "info"
    )
    if ($Type -eq 'error') { $script:LogErrors++; $script:LastErrorText = $Message }
    $timestamp = Get-Date -Format "HH:mm:ss"

    $logAction = {
        # Keep the log bounded so long sessions do not grow memory forever
        if ($logBox.Text.Length -gt 100000) { $logBox.Clear() }

        $logBox.SelectionStart = $logBox.Text.Length
        $logBox.SelectionLength = 0
        $logBox.SelectionColor = [System.Drawing.ColorTranslator]::FromHtml('#94A3B8')
        $logBox.AppendText("[$timestamp] ")

        $prefix = "[i] "
        $prefixColor = '#06B6D4'
        switch ($Type) {
            "success" { $prefix = "[OK] "; $prefixColor = '#10B981' }
            "warn"    { $prefix = "[!] ";  $prefixColor = '#F59E0B' }
            "error"   { $prefix = "[X] ";  $prefixColor = '#EF4444' }
        }
        $logBox.SelectionStart = $logBox.Text.Length
        $logBox.SelectionColor = [System.Drawing.ColorTranslator]::FromHtml($prefixColor)
        $logBox.AppendText($prefix)

        $logBox.SelectionStart = $logBox.Text.Length
        $logBox.SelectionColor = [System.Drawing.ColorTranslator]::FromHtml('#E2E8F0')
        $logBox.AppendText("$Message`n")

        $logBox.SelectionStart = $logBox.Text.Length
        $logBox.ScrollToCaret()
    }

    if ($form.IsHandleCreated -and $form.InvokeRequired) {
        $form.BeginInvoke([Action]($logAction.GetNewClosure())) | Out-Null
    } else {
        & $logAction
    }
}
#endregion

#region 17. Background task runner and completion handlers
function Start-EngineTask {
    param([string]$TaskCode, [hashtable]$Opt)
    # MTA: this worker never touches WinForms controls or COM, so it doesn't
    # need an STA message queue. ThreadOptions stays at its default (a fresh
    # thread per invocation): with ReuseThread the pipeline never started on
    # this machine - every scan/clean/disk/RAM task hung until the watchdog
    # gave up (reproduced 3/3; Default 2/2 fine), and each runspace runs a
    # single pipeline anyway.
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = [System.Threading.ApartmentState]::MTA
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($script:EngineCode)
    [void]$ps.AddStatement().AddScript($TaskCode).AddArgument($script:Sync).AddArgument($Opt)
    $handle = $ps.BeginInvoke()
    $script:Sync.Busy = $true
    $script:Sync.Beat = [DateTime]::UtcNow
    [void]$script:Tasks.Add(@{ PS = $ps; RS = $rs; Handle = $handle; TimedOut = $false })
}

function Update-Status {
    if ($script:Sync.Busy) { $lblStatus.Text = (T 'statusBusy') }
    elseif ($script:IsAdmin) { $lblStatus.Text = (T 'statusAdmin') }
    else { $lblStatus.Text = (T 'statusUser') }
}

function Update-StatsUI {
    $lblStatTotalVal.Text = Format-Bytes ([long]$script:Settings.stats.totalCleanedBytes)
    $lblStatRunsVal.Text = ([int]$script:Settings.stats.totalRuns).ToString()
    if ($script:Settings.stats.lastClean) { $lblStatLastVal.Text = $script:Settings.stats.lastClean }
    else { $lblStatLastVal.Text = (T 'never') }
}

function Update-CategoryTexts {
    foreach ($key in @($script:CatChecks.Keys)) {
        $chk = $script:CatChecks[$key]
        $txt = T ("cat_" + $key)
        if ($script:CatAdminOnly[$key] -and -not $script:IsAdmin) {
            $txt = "$txt " + (T 'adminRequired')
        }
        if ($script:CatSizes.ContainsKey($key)) {
            $sz = [long]$script:CatSizes[$key]
            if ($sz -gt 0) { $txt = "$txt  -  $(Format-Bytes $sz)" }
        }
        $chk.Text = $txt
    }
}

function Start-ScanTask {
    $script:Sync.Busy = $true
    $lblJunkVal.Text = (T 'calculating')
    Update-Status
    Start-EngineTask $script:ScanTaskCode @{ IsAdmin = $script:IsAdmin }
}

function Complete-Scan {
    param($r)
    $script:CatSizes = @{}
    $script:LastScanResult = $r
    foreach ($k in $r.Categories.Keys) { $script:CatSizes[$k] = $r.Categories[$k].Size }
    if ($r.TotalSize -gt 0) {
        $lblJunkVal.Text = Format-Bytes ([long]$r.TotalSize)
        # Time-capped scan: the real total is at least this much
        if ($r.Partial) { $lblJunkVal.Text = '≥ ' + $lblJunkVal.Text }
    }
    elseif ($r.Status -eq 'Failed') { $lblJunkVal.Text = (T 'scanFailed') }
    elseif ($r.Status -eq 'Partial') { $lblJunkVal.Text = (T 'scanIncomplete') }
    else { $lblJunkVal.Text = (T 'cleanState') }
    foreach ($scanError in $r.Errors) { Write-Log $scanError 'warn' }
    Write-Log ([string]::Format((T 'logScanDone'), $r.FileCount, (Format-Bytes ([long]$r.TotalSize)))) 'info'
    if ($r.LockedSize -gt 0) {
        Write-Log ([string]::Format((T 'logScanAdminExtra'), (Format-Bytes ([long]$r.LockedSize)))) 'warn'
    }
    Update-CategoryTexts
    $script:Sync.Busy = $false
    $btnOneClick.Enabled = $true
    $btnOneClick.Text = (T 'btnOneClick')
    $btnOneClick.Invalidate()
    Update-Status
}

function Complete-Clean {
    param($r)
    $level = if ($r.Status -eq 'Success') { 'success' } elseif ($r.Status -eq 'Partial') { 'warn' } else { 'error' }
    try {
        if ($r.Status -ne 'Failed') { Update-MaintenanceStats ([long]$r.Bytes); Update-StatsUI }
    } catch { Write-Log ('Settings could not be saved: ' + $_.Exception.Message) 'error'; $level = 'error' }
    Write-Log ([string]::Format((T 'logMaintenanceResult'), $r.Status, $r.Count, (Format-Bytes ([long]$r.Bytes)), $r.Skipped, $r.Errors.Count)) $level
    foreach ($maintenanceError in $r.Errors) { Write-Log $maintenanceError 'error' }
    if ($r.Ram) { Write-Log ([string]::Format((T 'logRamResult'), (Format-Bytes ([long]$r.Ram.Saved)), $r.Ram.Success, $r.Ram.Fail)) 'info' }
    if ($r.Ram -and $r.Ram.Skipped) { Write-Log ([string]::Format((T 'logRamSkipped'), $r.Ram.Skipped)) 'info' }
    if (-not $script:ExitRequested) {
        Start-EngineTask $script:ScanTaskCode @{ IsAdmin = $script:IsAdmin }
        $lblJunkVal.Text = (T 'calculating')
    }
}

function Complete-Ram {
    param($r)
    Write-Log ([string]::Format((T 'logRamResult'), (Format-Bytes ([long]$r.Saved)), $r.Success, $r.Fail)) 'info'
    if ($r.Skipped) { Write-Log ([string]::Format((T 'logRamSkipped'), $r.Skipped)) 'info' }
    $script:Sync.Busy = $false
    Update-Status
}

function Update-DiskText {
    $r = $script:LastDiskResult
    $diskDesc.Text = if (-not $r) { T 'diskDesc' }
        elseif ($r.Status -eq 'Success') { (T 'diskTarget') -f $r.Target }
        elseif ($r.Status -eq 'Partial') { (T 'diskPartialTarget') -f $r.Target }
        else { T 'diskIncomplete' }
    $lblDiskEmpty.Text = if ($r -and $r.Status -ne 'Success') { T 'diskIncomplete' } else { T 'diskEmpty' }
}

function Complete-Disk {
    param($r)
    $script:Sync.DiskRunning = $false; $script:Sync.WalkInfo = $null
    $script:DiskTarget = $null
    $script:LastDiskResult = $r
    Update-DiskText
    $lvDisk.Items.Clear()
    foreach ($row in $r.Rows) {
        $name = [string]$row.Name
        if ($row.ContainsKey('RootFiles') -and $row.RootFiles) { $name = (T 'diskRootFiles') }
        $item = New-Object System.Windows.Forms.ListViewItem($name)
        $sizeText = Format-Bytes ([long]$row.Size)
        if ($row.Partial) { $sizeText = '≥ ' + $sizeText }
        [void]$item.SubItems.Add($sizeText)
        [void]$lvDisk.Items.Add($item)
    }
    Fit-ListColumns $lvDisk
    $lblDiskEmpty.Visible = ($lvDisk.Items.Count -eq 0)
    if ($r.Status -eq 'Success') { Write-Log ([string]::Format((T 'logDiskDone'), $r.Count)) 'success' }
    else { Write-Log (T 'diskIncomplete') 'warn' }
    foreach ($issue in $r.Errors) { Write-Log $issue 'error' }
    $btnAnalyze.Enabled = $true
    $btnDiskFolder.Enabled = $true
    $btnAnalyze.Text = (T 'btnAnalyze')
    $script:Sync.Busy = $false
    Update-Status
}

# Smoke-test support: auto-closes the app shortly after startup. Rooted at
# script scope - a locally-scoped WinForms Timer can be garbage-collected
# mid-run and would then never fire.
$script:SmokeTimer = New-Object System.Windows.Forms.Timer
$script:SmokeTimer.Interval = 4000
$smokeSec = 0
if ([int]::TryParse([string]$env:OPENRELAX_SMOKETEST, [ref]$smokeSec) -and $smokeSec -gt 4) {
    $script:SmokeTimer.Interval = $smokeSec * 1000
}
$script:SmokeTimer.add_Tick({
    $script:SmokeTimer.Stop()
    $script:ReallyExit = $true
    $form.Close()
})

# GUI stress support (tests\gui-stress.ps1). OPENRELAX_STRESS=<cycles> drives
# the real handlers through the live message loop - nav clicks over every
# view, language re-apply (in memory only), junk scans in the worker,
# Fotokapan refreshes - and samples memory and handle/GDI/USER object counts
# once per cycle. Nothing is cleaned and no setting is saved. The JSON report
# goes to OPENRELAX_STRESS_REPORT, Fotokapan view snapshots next to it.
$script:StressCycles = 0
[void][int]::TryParse([string]$env:OPENRELAX_STRESS, [ref]$script:StressCycles)
if ($script:StressCycles -gt 0) {
    Add-Type -Namespace OpenRelax -Name StressApi -MemberDefinition @'
[DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr hProcess, uint uiFlags);
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdcBlt, uint nFlags);
'@
    $script:StressReport = [string]$env:OPENRELAX_STRESS_REPORT
    $script:StressSamples = New-Object System.Collections.ArrayList
    $script:StressErrors = New-Object System.Collections.ArrayList
    $script:StressStep = 0
    $script:StressScans = 0
    $script:StressLanguage = $script:Settings.language
    $script:StressClock = [System.Diagnostics.Stopwatch]::StartNew()
    # Never trim other apps' working sets during a test run (in memory only).
    $script:Settings.autoBoost = $false

    function Save-StressSnapshot([string]$Name) {
        if (-not $script:StressReport) { return }
        $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $hdc = $g.GetHdc()
        try { [void][OpenRelax.StressApi]::PrintWindow($form.Handle, $hdc, 2) }
        finally { $g.ReleaseHdc($hdc); $g.Dispose() }
        $bmp.Save((Join-Path (Split-Path -Parent $script:StressReport) $Name), [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
    }

    function Add-StressSample([int]$Cycle) {
        $me = [System.Diagnostics.Process]::GetCurrentProcess()
        [void]$script:StressSamples.Add([ordered]@{
            cycle = $Cycle; sec = [Math]::Round($script:StressClock.Elapsed.TotalSeconds, 1)
            privateMB = [Math]::Round($me.PrivateMemorySize64 / 1MB, 1); handles = $me.HandleCount
            gdi = [int][OpenRelax.StressApi]::GetGuiResources($me.Handle, 0)
            user = [int][OpenRelax.StressApi]::GetGuiResources($me.Handle, 1)
            tasks = $script:Tasks.Count; step = [string]$script:Sync.Step
            beatAgeSec = [Math]::Round(([DateTime]::UtcNow - [DateTime]$script:Sync.Beat).TotalSeconds, 1)
        })
        $me.Dispose()
    }

    $script:StressTimer = New-Object System.Windows.Forms.Timer
    $script:StressTimer.Interval = 250
    $script:StressTimer.add_Tick({
        try {
            $s = $script:StressStep++
            $cycle = [int][Math]::Floor($s / 4)
            if ($cycle -lt $script:StressCycles) {
                $navButtons[$s % 4].PerformClick()
                if (($s % 4) -eq 3) {
                    # The Fotokapan view is up: snapshot it once per language, render
                    # both pages and export the report once into the test folder.
                    if ($cycle -lt 2) { Save-StressSnapshot ('stress-trap-{0}.png' -f $script:Settings.language) }
                    if (($cycle % 2) -eq 0) { Show-TrapPage 'records' } else { Show-TrapPage 'summary' }
                    $script:StressTrapPages = [int]$script:StressTrapPages + 1
                    if ($cycle -eq 0 -and $script:StressReport) { $script:StressTrapReport = Export-TrapReport (Split-Path -Parent $script:StressReport) }
                    if ($script:Settings.language -eq 'en') { $script:Settings.language = 'tr' } else { $script:Settings.language = 'en' }
                    Apply-Language
                    if (-not $script:Sync.Busy -and ($cycle % 3) -eq 0) { Start-ScanTask; $script:StressScans++ }
                    Add-StressSample $cycle
                }
            } elseif (-not $script:Sync.Busy -or $script:StressClock.Elapsed.TotalMinutes -gt 10) {
                $script:StressTimer.Stop()
                $script:Settings.language = $script:StressLanguage
                Apply-Language
                Add-StressSample $script:StressCycles
                $report = [ordered]@{
                    version = "$script:AppVersion $script:AppEdition"; cycles = $script:StressCycles; scans = $script:StressScans
                    seconds = [Math]::Round($script:StressClock.Elapsed.TotalSeconds, 1); busyAtEnd = [bool]$script:Sync.Busy
                    logErrors = [int]$script:LogErrors; lastError = [string]$script:LastErrorText; tickError = [bool]$script:TickErrorShown
                    lastScanStatus = $(if ($script:LastScanResult) { $script:LastScanResult.Status } else { '' })
                    errors = $script:StressErrors.ToArray(); samples = $script:StressSamples.ToArray()
                    trapFindings = [int]$script:TrapFindingCount; trapPageSwitches = [int]$script:StressTrapPages
                    trapRecordRows = [int]$lvTrapRecent.Items.Count; trapReport = [string]$script:StressTrapReport
                }
                if ($script:StressReport) { ConvertTo-Json -InputObject $report -Depth 5 | Set-Content -LiteralPath $script:StressReport -Encoding UTF8 }
                $script:ReallyExit = $true
                $form.Close()
            }
        } catch {
            [void]$script:StressErrors.Add($_.Exception.Message)
        }
    })
}

# Pump timer: drains worker logs, applies results, disposes finished runspaces
$pump = New-Object System.Windows.Forms.Timer
$pump.Interval = 250
$pump.add_Tick({
    try {
        while ($script:Sync.Log.Count -gt 0) {
            $entry = $script:Sync.Log.Dequeue()
            $msg = ''
            if ($entry.ContainsKey('Text')) {
                $msg = $entry.Text
            } else {
                $fmt = T $entry.Key
                if ($entry.ContainsKey('Args')) { $msg = [string]::Format($fmt, [object[]]$entry.Args) }
                else { $msg = $fmt }
            }
            Write-Log $msg $entry.Type
        }

        for ($i = $script:Tasks.Count - 1; $i -ge 0; $i--) {
            $t = $script:Tasks[$i]
            if ($t.Handle.IsCompleted) {
                try { [void]$t.PS.EndInvoke($t.Handle) } catch {
                    Write-Log ([string]::Format((T 'logError'), $_.Exception.Message)) 'error'
                }
                try { $t.PS.Dispose() } catch {}
                try { $t.RS.Dispose() } catch {}
                $script:Tasks.RemoveAt($i)
                if ($t.TimedOut) {
                    $script:Sync.Busy = $false; $script:Sync.Cleaning = $false
                    $script:Sync.ScanResult = $null; $script:Sync.CleanResult = $null; $script:Sync.RamResult = $null; $script:Sync.DiskResult = $null
                    $btnOneClick.Enabled = $true; $btnOneClick.Text = (T 'btnOneClick')
                    $btnAnalyze.Enabled = $true; $btnAnalyze.Text = (T 'btnAnalyze')
                    $btnDiskFolder.Enabled = $true
                    if ($script:DiskTarget) {
                        Complete-Disk @{ Target = $script:DiskTarget; Status = 'Failed'; Rows = @(); Errors = @() }
                    }
                    $script:Sync.ToolsResult = $null
                    Update-Status
                }
                if ($script:ToolsKind -and -not $script:Sync.ToolsResult -and $script:Tasks.Count -eq 0) {
                    Complete-ToolsScan @{ Kind = $script:ToolsKind; Status = 'Failed'; Rows = @(); Skipped = 0 }
                }
            } elseif (-not $t.TimedOut -and ([DateTime]::UtcNow - [DateTime]$script:Sync.Beat).TotalSeconds -gt 60) {
                # Watchdog: workers post a progress beat to $Sync.Beat every
                # 500 files. Long runs are legitimate (cleaning a %TEMP% with
                # hundreds of thousands of folders takes minutes), so only a
                # worker that made no progress for 60s - blocked in native
                # I/O, where even the debugger cannot break in - is abandoned
                # and the UI remains busy until cancellation actually completes. BeginStop is async on
                # purpose: Stop()/Dispose() could block just as badly if the
                # thread is genuinely stuck.
                # Name where it stalled: the category or the last folder with progress
                Write-Log ('{0} [{1}]' -f (T 'logTaskTimeout'), $script:Sync.Step) 'error'
                try { [void]$t.PS.BeginStop($null, $null) } catch {}
                $t.TimedOut = $true
                $btnOneClick.Enabled = $false
                $btnAnalyze.Enabled = $false
            }
        }

        if ($script:Sync.Cleaning) {
            $txt = [string]::Format((T 'btnCleaningProgress'), ([long]$script:Sync.CleanDone).ToString('N0'), (Format-Bytes ([long]$script:Sync.CleanBytes)))
            if ($btnOneClick.Text -ne $txt) { $btnOneClick.Text = $txt }
        }
        $dp = $script:Sync.WalkInfo
        if ($script:Sync.DiskRunning -and $dp) {
            $txt = [string]::Format((T 'diskProgress'), ([long]$dp[0]).ToString('N0'), $dp[1])
            if ($diskDesc.Text -ne $txt) { $diskDesc.Text = $txt }
        }
        if ($script:TrapProc) { Complete-TrapAction }

        $cancelling = @($script:Tasks | Where-Object { $_.TimedOut }).Count -gt 0
        if (-not $cancelling) {
        if ($script:Sync.ScanResult)  { $r = $script:Sync.ScanResult;  $script:Sync.ScanResult = $null;  Complete-Scan $r }
        if ($script:Sync.CleanResult) { $r = $script:Sync.CleanResult; $script:Sync.CleanResult = $null; Complete-Clean $r }
        if ($script:Sync.RamResult)   { $r = $script:Sync.RamResult;   $script:Sync.RamResult = $null;   Complete-Ram $r }
        if ($script:Sync.DiskResult)  { $r = $script:Sync.DiskResult;  $script:Sync.DiskResult = $null;  Complete-Disk $r }
        if ($script:Sync.ToolsResult -and $script:Tasks.Count -eq 0) { $r = $script:Sync.ToolsResult; $script:Sync.ToolsResult = $null; Complete-ToolsScan $r }
        }
        if ($script:ExitRequested -and $script:Tasks.Count -eq 0) { $form.Close() }
    } catch { Write-Log ([string]::Format((T 'logError'), $_.Exception.Message)) 'error' }
})
#endregion

#region 18. Action handlers
$btnOneClick.add_Click({
    if ($script:Sync.Busy) {
        Write-Log (T 'logBusy') 'warn'
        return
    }
    $selected = @($script:Settings.categories.Keys | Where-Object { $script:Settings.categories[$_] })
    if (-not $selected.Count -and -not $script:Settings.trimRam -and -not $script:Settings.clearDns) { Write-Log (T 'nothingSelected') 'warn'; return }
    $names = @($selected | ForEach-Object { T ('cat_' + $_) })
    if ($script:Settings.trimRam) { $names += T 'optRam' }
    if ($script:Settings.clearDns) { $names += T 'optDns' }
    $message = (T 'confirmMaintenance') + "`r`n`r`n" + ($names -join "`r`n")
    if ($selected -contains 'recycle') { $message += "`r`n`r`n" + (T 'warnRecycle') }
    if ($selected -contains 'shader') { $message += "`r`n" + (T 'warnShader') }
    if ($selected -contains 'wer') { $message += "`r`n" + (T 'warnWer') }
    if ($selected -contains 'wu') { $message += "`r`n" + (T 'warnWu') }
    if ($selected -contains 'devcache') { $message += "`r`n" + (T 'warnDevcache') }
    if ($selected -contains 'aicache') { $message += "`r`n" + (T 'warnAicache') }
    $answer = [Windows.Forms.MessageBox]::Show($form, $message, 'OpenRelax', [Windows.Forms.MessageBoxButtons]::OKCancel, [Windows.Forms.MessageBoxIcon]::Warning, [Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($answer -ne [Windows.Forms.DialogResult]::OK) { return }
    $script:Sync.Busy = $true
    $btnOneClick.Enabled = $false
    $btnOneClick.Text = (T 'btnCleaning')
    $btnOneClick.Invalidate()
    Update-Status
    Write-Log (T 'logMaintStart') 'info'
    $keys = @()
    foreach ($k in $script:Settings.categories.Keys) {
        if ($script:Settings.categories[$k]) { $keys += $k }
    }
    Start-EngineTask $script:CleanTaskCode @{ IsAdmin = $script:IsAdmin; Keys = $keys; Confirmed = $true; Headless = $false; TrimRam = $script:Settings.trimRam; ClearDns = $script:Settings.clearDns }
})

function Start-DiskAnalysis([string]$Target) {
    if ($script:Sync.Busy -or $script:ExitRequested) { Write-Log (T 'logBusy') 'warn'; return }
    $btnAnalyze.Enabled = $false
    $btnDiskFolder.Enabled = $false
    $script:DiskTarget = $Target
    $btnAnalyze.Text = T 'analyzing'
    Write-Log (T 'logDiskStart') 'info'
    try {
        Start-EngineTask $script:DiskTaskCode @{ Target = $Target }
        Update-Status
    } catch {
        Complete-Disk @{ Target = $Target; Status = 'Failed'; Rows = @(); Errors = @($_.Exception.Message) }
    }
}
$btnAnalyze.add_Click({
    $target = if ($script:TestMode) { $FixtureRoot } else { $env:USERPROFILE }
    Start-DiskAnalysis $target
})
$btnDiskFolder.add_Click({
    if ($script:Sync.Busy) { Write-Log (T 'logBusy') 'warn'; return }
    $target = Select-AnalysisFolder
    if ($target) { Start-DiskAnalysis $target }
})
#endregion

#region 19. Localization apply
function Apply-Language {
    $lblTrapTopEmpty.Text = T 'trapEmpty'
    $lblTrapRecentEmpty.Text = T 'trapEmpty'
    if ($script:LastScanResult -and $script:LastScanResult.TotalSize -eq 0) {
        $lblJunkVal.Text = if ($script:LastScanResult.Status -eq 'Failed') { T 'scanFailed' } elseif ($script:LastScanResult.Status -eq 'Partial') { T 'scanIncomplete' } else { T 'cleanState' }
    }
    $chkRam.Text = T 'optRam'; $chkDns.Text = T 'optDns'
    $switchPanel.AccessibleName = T 'autoBoost'
    $btnClose.AccessibleName = T 'accessibleClose'
    $btnMin.AccessibleName = T 'accessibleMinimize'
    $logBox.AccessibleName = T 'accessibleLog'
    $cmbLimit.AccessibleName = T 'accessibleThreshold'
    $cmbLang.AccessibleName = T 'language'
    $lvDisk.AccessibleName = T 'diskTitle'
    $lvTrapTop.AccessibleName = T 'trapTopTitle'
    $lvTrapRecent.AccessibleName = T 'trapRecentTitle'
    $pnlTrapHours.AccessibleName = T 'trapHoursTitle'
    $chkTrapNotify.AccessibleName = T 'optTrapNotify'
    $chkTrapCmd.AccessibleName = T 'optTrapCmd'
    $btnTrapExport.AccessibleName = T 'btnTrapExport'
    $btnTrapPageSummary.AccessibleName = T 'trapPageSummary'
    $btnTrapPageRecords.AccessibleName = T 'trapPageRecords'
    $script:UILoading = $true
    try { $cmbLang.SelectedIndex = if ($script:Settings.language -eq 'en') { 1 } else { 0 } } finally { $script:UILoading = $false }

    $btnNavDash.Text = (T 'navDash')
    $btnNavSettings.Text = (T 'navSettings')
    $btnNavDisk.Text = (T 'navDisk')
    $ramTitle.Text = (T 'ramTitle')
    $ramDescLabel.Text = (T 'ramDesc')
    $cpuTitle.Text = (T 'cpuTitle')
    $cpuDetailsLabel.Text = (T 'cpuDesc')
    $sysTitle.Text = (T 'sysTitle')
    $lblUptimeName.Text = (T 'uptime')
    $lblProcName.Text = (T 'procCount')
    $lblJunkName.Text = (T 'junkFiles')
    $headerTitle.Text = (T 'headerTitle')
    $headerSub.Text = (T 'headerSub')
    if (-not $script:Sync.Busy) {
        $btnOneClick.Text = (T 'btnOneClick')
        $btnOneClick.Invalidate()
    }
    $lblAuto.Text = (T 'autoBoost')
    $lblLimit.Text = (T 'limit')
    $catTitle.Text = (T 'settingsCats')
    $genTitle.Text = (T 'settingsGeneral')
    $statTitle.Text = (T 'settingsStats')
    $chkTray.Text = (T 'optCloseTray')
    $chkStartup.Text = (T 'optStartup')
    $chkWeekly.Text = (T 'optWeekly')
    $lblLang.Text = (T 'language')
    $btnElevate.Text = (T 'btnElevate')
    $lblStatTotalName.Text = (T 'statTotal')
    $lblStatRunsName.Text = (T 'statRuns')
    $lblStatLastName.Text = (T 'statLast')
    $diskTitle.Text = (T 'diskTitle')
    Update-DiskText
    if ($btnAnalyze.Enabled) { $btnAnalyze.Text = (T 'btnAnalyze') }
    $lvDisk.Columns[0].Text = (T 'colFolder')
    $lvDisk.Columns[1].Text = (T 'colSize')
    $miShow.Text = (T 'trayShow')
    $miTrap.Text = (T 'trayTrap')
    $miClean.Text = (T 'trayClean')
    $miExit.Text = (T 'trayExit')
    $btnNavTrap.Text = (T 'navTrap')
    $btnNavTools.Text = T 'navTools'
    $btnNavTools.AccessibleName = $btnNavTools.Text
    $btnDiskFolder.Text = T 'btnDiskFolder'
    $btnDiskFolder.AccessibleName = $btnDiskFolder.Text
    $toolsTitle.Text = T 'toolsTitle'
    $lvTools.AccessibleName = T 'toolsList'
    $txtToolUpdates.AccessibleName = T 'toolsUpdateOutput'
    $btnToolsCopyPath.Text = T 'toolsCopyPath'
    $btnToolsCopyPath.AccessibleName = $btnToolsCopyPath.Text
    for ($i = 0; $i -lt $toolsScanButtons.Count; $i++) {
        $toolsScanButtons[$i].Text = T ('tools' + $toolsKinds[$i])
        $toolsScanButtons[$i].AccessibleName = $toolsScanButtons[$i].Text
    }
    foreach ($entry in @(@($btnToolsWinApps,'toolsWinApps'), @($btnToolsWinStartup,'toolsWinStartup'), @($btnToolsWinUpdate,'toolsWinUpdate'))) {
        $entry[0].Text = T $entry[1]
        $entry[0].AccessibleName = $entry[0].Text
    }
    Show-ToolsRows
    $trapTitle.Text = (T 'trapTitle')
    $trapTopTitle.Text = (T 'trapTopTitle')
    $trapRecentTitle.Text = (T 'trapRecentTitle')
    Update-TrapButtons
    $btnTrapRemove.Text = (T 'btnTrapRemove')
    $btnTrapLog.Text = (T 'btnTrapLog')
    $btnTrapExport.Text = (T 'btnTrapExport')
    $btnTrapPageSummary.Text = (T 'trapPageSummary')
    $btnTrapPageRecords.Text = (T 'trapPageRecords')
    $trapDiagTitle.Text = (T 'trapDiagTitle')
    $trapHoursTitle.Text = (T 'trapHoursTitle')
    $chkTrapNotify.Text = (T 'optTrapNotify')
    $chkTrapCmd.Text = (T 'optTrapCmd')
    $i = 0
    foreach ($k in 'colProcess', 'colSpikes', 'colAvg', 'colLast') { $lvTrapTop.Columns[$i++].Text = (T $k) }
    $i = 0
    foreach ($k in 'colTime', 'colDur', 'colPeak', 'colCulprit', 'colNote') { $lvTrapRecent.Columns[$i++].Text = (T $k) }
    if ($script:TrapLastState) { Set-TrapStateLabel $script:TrapLastState }
    $script:TrapSig = $null
    if ($script:ActiveView -eq 'trap') { Update-TrapView }
    Update-CategoryTexts
    Update-StatsUI
    Update-Status
}
#endregion

#region 20. Monitoring timer
$script:cpuCounter = $null
$script:PreviousCpuTimes = $null
$script:CpuReadWarningShown = $false
# GetSystemTimes covers only the calling thread's group on multi-group PCs.
$script:UseSystemCpuTimes = ([Win32Helper]::GetActiveProcessorGroupCount() -eq 1)

function Read-DashboardCpuPercent {
    if ($script:UseSystemCpuTimes) {
        $current = [Win32Helper]::ReadSystemCpuTimes()
        $percent = Measure-SystemCpuPercent $script:PreviousCpuTimes $current
        $script:PreviousCpuTimes = $current
        return $percent
    }

    if (-not $script:cpuCounter) {
        $script:cpuCounter = [Diagnostics.PerformanceCounter]::new('Processor Information', '% Processor Time', '_Total')
        [void]$script:cpuCounter.NextValue()
        return $null
    }
    return $script:cpuCounter.NextValue()
}

function Update-DashboardMonitor {
    try {
        try { $memStatus = [Win32Helper]::GetMemoryStatus() } catch { $memStatus = $null }
        if ($null -ne $memStatus -and $memStatus.ullTotalPhys -gt 0 -and $memStatus.ullAvailPhys -le $memStatus.ullTotalPhys) {
            $totalGB = [Math]::Round($memStatus.ullTotalPhys / 1GB, 1)
            $usedGB = [Math]::Round(($memStatus.ullTotalPhys - $memStatus.ullAvailPhys) / 1GB, 1)
            $script:ramLoad = [int]$memStatus.dwMemoryLoad

            $ramPercentLabel.Text = "$($script:ramLoad)%"
            $ramDetailsLabel.Text = "$usedGB GB / $totalGB GB"
        } else {
            $script:ramLoad = $null
            $ramPercentLabel.Text = '-'
            $ramDetailsLabel.Text = '-'
        }
        $ramCard.Invalidate()

        $cpuVal = $null
        try {
            $cpuVal = Read-DashboardCpuPercent
            $script:CpuReadWarningShown = $false
        } catch {
            $script:PreviousCpuTimes = $null
            if ($script:cpuCounter) {
                try { $script:cpuCounter.Dispose() } catch {}
                $script:cpuCounter = $null
            }
            if (-not $script:CpuReadWarningShown) {
                $script:CpuReadWarningShown = $true
                Write-Log ((T 'logCpuFail') -f $_.Exception.Message) 'warn'
            }
        }
        if ($null -eq $cpuVal -or [double]::IsNaN($cpuVal) -or [double]::IsInfinity($cpuVal)) {
            $cpuPercentLabel.Text = '-'
            $script:cpuHistory.Clear()
        } else {
            $cpuVal = [Math]::Round([Math]::Max(0, [Math]::Min(100, [double]$cpuVal)))
            $cpuPercentLabel.Text = "$cpuVal%"
            $script:cpuHistory.Add([int]$cpuVal)
            if ($script:cpuHistory.Count -gt 20) { $script:cpuHistory.RemoveAt(0) }
        }
        $cpuCard.Invalidate()

        $uptime = [Win32Helper]::GetSystemUptime()
        $lblUptimeVal.Text = [string]::Format((T 'uptimeFmt'), $uptime.Days, $uptime.Hours, $uptime.Minutes)

        $script:TickCount++
        if (($script:TickCount % 3) -eq 0) {
            $lblProcVal.Text = ([System.Diagnostics.Process]::GetProcesses().Length).ToString()
        }
        if ($script:ActiveView -eq 'trap' -and $form.Visible -and ($script:TickCount % 10) -eq 0) {
            Update-TrapView
        }
        if (($script:TickCount % 30) -eq 0) { Invoke-TrapNotify }

        if ($script:pulse) {
            $logoDot.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#059669')
        } else {
            $logoDot.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#10B981')
        }
        $script:pulse = -not $script:pulse

        # Auto-boost with cooldown (5 min) + hysteresis (re-arm 5 points below limit)
        $limitVal = [int]$script:Settings.autoBoostLimit
        if ($script:Settings.autoBoost -and -not $script:ExitRequested -and $null -ne $script:ramLoad) {
            if ($script:ramLoad -ge $limitVal) {
                $cooldownOk = ((Get-Date) - $script:LastBoost).TotalSeconds -ge 300
                if ($script:BoostArmed -and $cooldownOk -and -not $script:Sync.Busy) {
                    $script:LastBoost = Get-Date
                    $script:BoostArmed = $false
                    $script:Sync.Busy = $true
                    Write-Log ([string]::Format((T 'logAutoBoost'), $limitVal)) 'warn'
                    Start-EngineTask $script:RamTaskCode @{}
                }
            } elseif ($script:ramLoad -le ($limitVal - 5)) {
                $script:BoostArmed = $true
            }
        }
    } catch {
        if (-not $script:TickErrorShown) {
            $script:TickErrorShown = $true
            Write-Log ([string]::Format((T 'logTickError'), $_.Exception.Message)) 'error'
        }
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1000
$timer.add_Tick({ Update-DashboardMonitor })
#endregion

#region 21. Form lifecycle
$form.add_FormClosing({
    param($sender, $e)
    if ($script:Settings.closeToTray -and -not $script:ReallyExit) {
        $e.Cancel = $true
        Hide-ToTray
        return
    }
    if ($script:Tasks.Count -gt 0) {
        $e.Cancel = $true
        if (-not $script:ExitRequested) { Write-Log (T 'logExitPending') 'warn' }
        $script:ExitRequested = $true
        if ($script:ToolsKind -eq 'Duplicates') { $script:Sync.CancelTools = $true }
        $script:ReallyExit = $true
        return
    }
    try { $timer.Stop() } catch {}
    try { $pump.Stop() } catch {}
    # The embedded recorder closes an open spike and writes its last heartbeat.
    Stop-TrapSampler 3000
    # Ask running workers to stop asynchronously - a synchronous Stop() here
    # could block the UI thread mid-close; the process exit below reclaims
    # everything regardless.
    foreach ($t in @($script:Tasks)) {
        try { [void]$t.PS.BeginStop($null, $null) } catch {}
    }
    $script:Tasks.Clear()
    if ($script:cpuCounter) { try { $script:cpuCounter.Dispose() } catch {} }
    try { $notifyIcon.Visible = $false; $notifyIcon.Dispose() } catch {}
})

$form.add_Load({
    Write-Log (T 'logStart') 'info'
    if (@(Repair-IntegrationPaths).Count) { Write-Log (T 'logPathRepaired') 'success' }
    if (-not $script:SettingsValid -and $settingsDocument.Exists) { Write-Log ('Settings were rejected; safe defaults are active: ' + $script:SettingsError) 'error' }

    if ($script:IsAdmin) {
        Write-Log (T 'logAdminOn') 'success'
    } else {
        Write-Log (T 'logAdminOff') 'warn'
    }
    if ([long]$script:Settings.stats.totalRuns -gt 0) {
        Write-Log ([string]::Format((T 'logStats'), (Format-Bytes ([long]$script:Settings.stats.totalCleanedBytes)), $script:Settings.stats.totalRuns)) 'info'
    }
    Update-Status

    $timer.Start()
    $pump.Start()
    Start-ScanTask
    if (Start-TrapSampler) { Write-Log (T 'logTrapOn') 'info' }
    elseif ($script:Settings.trapEnabled -and (Get-LegacyTrapTask).Running) { Write-Log (T 'trapDetailLegacy') 'warn' }

    if ($env:OPENRELAX_SMOKETEST) {
        $script:SmokeTimer.Start()
    }
    if ($script:StressCycles -gt 0) {
        $script:StressTimer.Start()
    }
})

$form.add_Shown({
    $workingArea = [Windows.Forms.Screen]::FromControl($form).WorkingArea
    $form.Size = New-Object Drawing.Size([Math]::Min(680,$workingArea.Width),[Math]::Min(590,$workingArea.Height))
    $form.Location = New-Object Drawing.Point(($workingArea.Left + [Math]::Max(0,[int](($workingArea.Width-$form.Width)/2))),($workingArea.Top + [Math]::Max(0,[int](($workingArea.Height-$form.Height)/2))))
    if ($StartMinimized) {
        $script:BalloonShown = $true
        Hide-ToTray
    }
})

# Match keyboard traversal to the visual order, including controls added later.
function Set-VisualTabOrder([Windows.Forms.Control]$Parent) {
    $index = 0
    foreach ($control in @($Parent.Controls | Sort-Object Top,Left)) {
        $control.TabIndex = $index++
        if ($control.HasChildren) { Set-VisualTabOrder $control }
    }
}
Set-VisualTabOrder $form

Show-View 'dash'
Apply-Language
$script:UILoading = $false

# Visual fixture mode exercises the real renderer without external input.
if ($ExitDuringWorkerTest) {
    $script:ExitTestTimer = [Windows.Forms.Timer]::new()
    $script:ExitTestTimer.Interval = 200
    $script:ExitTestTimer.add_Tick({
        if ($script:Sync.Busy -or $script:Tasks.Count) { return }
        $script:ExitTestTimer.Stop()
        $probe = @'
param($Sync,$Opt)
[IO.File]::WriteAllText($Opt.Path,'begin')
Start-Sleep -Seconds 3
[IO.File]::AppendAllText($Opt.Path,';end')
$Sync.RamResult = @{ Saved = 0; Success = 0; Fail = 0 }
'@
        Start-EngineTask $probe @{ Path = (Join-Path $FixtureRoot 'exit-worker.txt') }
        $script:ReallyExit = $true
        $form.Close()
    })
    $form.add_Shown({ $script:ExitTestTimer.Start() })
}
if ($VisualReportDir) {
    [void][IO.Directory]::CreateDirectory($VisualReportDir)
    Add-Type -Namespace OpenRelax -Name VisualApi -MemberDefinition '[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdcBlt, uint nFlags);'
    $script:VisualStep = 0
    $script:VisualErrors = @()
    $script:VisualTimer = New-Object System.Windows.Forms.Timer
    $script:VisualTimer.Interval = 500
    $script:VisualTimer.add_Tick({
        try {
            $index = [int][Math]::Floor($script:VisualStep / 2)
            if ($index -ge 10) {
                $script:VisualTimer.Stop()
                @{ screenshots = 10; errors = @($script:VisualErrors) } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $VisualReportDir 'visual-report.json') -Encoding UTF8
                $script:ReallyExit = $true
                $form.Close()
                return
            }
            $language = if ($index -lt 5) { 'tr' } else { 'en' }
            $view = @('dash','settings','disk','trap','tools')[$index % 5]
            if (($script:VisualStep % 2) -eq 0) {
                $script:Settings.language = $language
                Apply-Language
                Show-View $view
                if ($view -eq 'tools') {
                    if ($script:Sync.Busy) { return }
                    $btnToolsDuplicates.PerformClick()
                }
            } else {
                if ($view -eq 'tools') {
                    if ($script:ToolsKind) { return }
                    if ($script:LastToolsResult.Kind -ne 'Duplicates' -or $lvTools.Items.Count -ne 2) {
                        throw 'The duplicate scan did not populate the Tools view with the fixture pair.'
                    }
                }
                $bmp = New-Object Drawing.Bitmap($form.Width, $form.Height)
                $graphics = [Drawing.Graphics]::FromImage($bmp)
                $hdc = $graphics.GetHdc()
                try { $captured = [OpenRelax.VisualApi]::PrintWindow($form.Handle, $hdc, 0) }
                finally { $graphics.ReleaseHdc($hdc); $graphics.Dispose() }
                try {
                    if (-not $captured) { throw 'PrintWindow failed.' }
                    $bmp.Save((Join-Path $VisualReportDir ($language + '-' + $view + '.png')), [Drawing.Imaging.ImageFormat]::Png)
                } finally { $bmp.Dispose() }
            }
            $script:VisualStep++
        } catch {
            $script:VisualErrors += $_.Exception.Message
            $script:VisualStep++
        }
    })
    $form.add_Shown({ $script:VisualTimer.Start() })
}
if ($UiAcceptanceReportDir) {
    [void][IO.Directory]::CreateDirectory($UiAcceptanceReportDir)
    $script:UiProbeTimer = [Windows.Forms.Timer]::new()
    $script:UiProbeTimer.Interval = 250
    $script:UiProbeTimer.add_Tick({
        if ($script:Sync.Busy -or $script:Tasks.Count -or $script:TickCount -lt 3) { return }
        $script:UiProbeTimer.Stop()
        $errors = @(); $checks = @(); $dpi = $null
        $originalSize = $form.Size; $originalLanguage = $script:Settings.language
        try {
            if ($script:cpuHistory.Count -lt 2 -or $cpuPercentLabel.Text -notmatch '^\d{1,3}%$' -or
                $ramPercentLabel.Text -notmatch '^\d{1,3}%$' -or $lblUptimeVal.Text -eq '-' -or
                $lblProcVal.Text -notmatch '^[1-9]\d*$') { throw 'Live dashboard readings did not populate.' }
            $checks += 'live-dashboard-metrics'
            $cpuReader = ${function:Read-DashboardCpuPercent}
            try {
                ${function:Read-DashboardCpuPercent} = { throw 'CPU read failure injected by the UI fixture.' }
                $lblUptimeVal.Text = '-'
                $lblProcVal.Text = '-'
                1..3 | ForEach-Object { Update-DashboardMonitor }
                if ($cpuPercentLabel.Text -ne '-' -or $script:cpuHistory.Count -ne 0 -or
                    $ramPercentLabel.Text -notmatch '^\d{1,3}%$' -or $lblUptimeVal.Text -eq '-' -or
                    $lblProcVal.Text -notmatch '^[1-9]\d*$') { throw 'A CPU read failure interrupted the dashboard or showed a false reading.' }
            } finally { ${function:Read-DashboardCpuPercent} = $cpuReader }
            $checks += 'cpu-failure-isolation'
            Show-View 'settings'
            $form.Activate()
            $expected = @($chkTray,$chkStartup,$chkWeekly,$chkRam,$chkDns,$cmbLang)
            if ($btnElevate.Enabled -and $btnElevate.Visible) { $expected += $btnElevate }
            $current = $null
            foreach ($control in $expected) {
                $moved = $genCard.SelectNextControl($current,$true,$true,$false,$false)
                if (-not $moved -or -not $control.Focused) { throw ('Settings focus order failed at: ' + $control.Text) }
                $current = $control
            }
            if ($genCard.SelectNextControl($current,$true,$true,$false,$false)) { throw 'Unexpected additional settings tab stop.' }
            $checks += 'settings-focus-order'
            # Exercise WinForms' actual dialog-key preprocessor, rather than
            # calling SelectNextControl again or injecting global desktop input.
            $dialogKey = [Windows.Forms.Form].GetMethod('ProcessDialogKey',[Reflection.BindingFlags]'Instance,NonPublic')
            if (-not $dialogKey) { throw 'Dialog key processor unavailable.' }
            if (-not $expected[0].Focus()) { throw 'Initial dialog-key focus failed.' }
            for ($i=1; $i -lt $expected.Count; $i++) {
                $handled = $dialogKey.Invoke($form,[object[]]@([Windows.Forms.Keys]::Tab))
                if (-not $handled -or -not $expected[$i].Focused) { throw ('Tab routing failed at: ' + $expected[$i].Text) }
            }
            for ($i=$expected.Count-2; $i -ge 0; $i--) {
                $reverse = [Windows.Forms.Keys]([int][Windows.Forms.Keys]::Shift -bor [int][Windows.Forms.Keys]::Tab)
                $handled = $dialogKey.Invoke($form,[object[]]@($reverse))
                if (-not $handled -or -not $expected[$i].Focused) { throw ('Shift+Tab routing failed at: ' + $expected[$i].Text) }
            }
            $checks += 'dialog-key-routing'
            [void]$expected[$expected.Count-1].Focus()
            $handled = $dialogKey.Invoke($form,[object[]]@([Windows.Forms.Keys]::Tab))
            if (-not $handled -or -not $btnMin.Focused -or $switchPanel.Focused -or $btnAnalyze.Focused) { throw 'Tab visited a hidden view or failed to wrap.' }
            $checks += 'hidden-view-tab-skip'
            $dpi = Get-WindowDpiDiagnostics $form.Handle
            if ($dpi.WindowAwareness -notin @(0,1,2) -or $dpi.ThreadAwareness -notin @(0,1,2) -or $dpi.WindowDpi -le 0) { throw 'Effective DPI context could not be measured.' }
            if ($dpi.Initialization.Success -and $dpi.WindowMode -ne 'UnawareGdiScaled') { throw 'Window context differs from the successfully requested DPI mode.' }
            $checks += 'runtime-dpi-context'
            foreach ($language in 'tr','en') {
                $script:Settings.language = $language; Apply-Language
                foreach ($control in @($btnClose,$btnMin,$cmbLimit,$cmbLang,$logBox,$lvDisk,$lvTrapTop,$lvTrapRecent,$pnlTrapHours,$btnNavTools,$lvTools,$btnToolsDuplicates,$btnDiskFolder,$chkTrapNotify,$chkTrapCmd,$btnTrapExport,$btnTrapPageSummary,$btnTrapPageRecords)) {
                    $name = [string]$control.AccessibilityObject.Name
                    if ([string]::IsNullOrWhiteSpace($name) -or $name -ne $control.AccessibleName) { throw 'Accessible name missing or inconsistent.' }
                }
            }
            if ($chkDns.AccessibilityObject.Role.ToString() -ne 'CheckButton') { throw 'DNS option lacks native checkbox accessibility role.' }
            $priorDns = $chkDns.Checked
            try {
                $chkDns.AccessibilityObject.DoDefaultAction()
                if ($chkDns.Checked -eq $priorDns) { throw 'Native checkbox default action failed.' }
                $saved = Read-SettingsDocument $script:SettingsFile
                if (-not $saved.Valid -or $saved.Settings.clearDns -ne $chkDns.Checked) { throw 'Checkbox preference did not persist.' }
            } finally {
                if ($chkDns.Checked -ne $priorDns) { $chkDns.AccessibilityObject.DoDefaultAction() }
            }
            $checks += 'accessible-names-and-checkbox-action'
            Show-View 'dash'
            if (-not $switchPanel.Focus()) { throw 'Dashboard option cannot receive keyboard focus.' }
            $form.AutoScrollPosition = [Drawing.Point]::Empty
            $form.Size = [Drawing.Size]::new(540,450)
            $form.PerformLayout()
            $form.ScrollControlIntoView($switchPanel)
            $form.PerformLayout()
            $bounds = $switchPanel.RectangleToScreen($switchPanel.ClientRectangle)
            $visible = $bounds; $parent = $switchPanel.Parent
            while ($parent) {
                $visible = [Drawing.Rectangle]::Intersect($visible,$parent.RectangleToScreen($parent.ClientRectangle))
                $parent = $parent.Parent
            }
            if (-not $visible.Equals($bounds)) { throw 'Small viewport cannot reveal the dashboard option.' }
            if (-not $form.HorizontalScroll.Visible -or -not $form.VerticalScroll.Visible) { throw 'Small viewport did not exercise both scrollbars.' }
            $checks += 'small-viewport-reachability'
        } catch { $errors += $_.Exception.Message }
        finally {
            $script:Settings.language = $originalLanguage; Apply-Language
            $form.Size = $originalSize; $form.AutoScrollPosition = [Drawing.Point]::Empty
            @{ passed = ($errors.Count -eq 0 -and $checks.Count -eq 8); checks = @($checks); errors = @($errors); dpi = $dpi; boundary = 'Native control API; no physical keyboard, Narrator speech or monitor DPI transition.' } |
                ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $UiAcceptanceReportDir 'ui-report.json') -Encoding UTF8
            $script:ReallyExit = $true; $form.Close()
        }
    })
    $form.add_Shown({ $script:UiProbeTimer.Start() })
}

try { [System.Windows.Forms.Application]::Run($form) }
finally { if ($script:OwnGuiMutex) { $script:GuiMutex.ReleaseMutex() }; $script:GuiMutex.Dispose() }

# Guarantee process termination even if a worker runspace thread is still alive
[Environment]::Exit(0)
#endregion
