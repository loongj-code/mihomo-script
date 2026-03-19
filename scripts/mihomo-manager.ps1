[CmdletBinding()]
param(
    [ValidateSet('Menu', 'Help', 'Init', 'Build', 'Test', 'Start', 'StartProxy', 'StartTun', 'Stop', 'Restart', 'Status', 'InstallUi', 'ToggleSystemProxy', 'SetModeProxy', 'SetModeTun', 'RefreshProviders')]
    [string]$Action = 'Menu'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Script:RootDir = Split-Path -Parent $PSScriptRoot
$Script:BinaryPath = Join-Path $Script:RootDir 'mihomo-windows-amd64.exe'
$Script:HomeDir = $Script:RootDir
$Script:ConfigPath = Join-Path $Script:RootDir 'config\config.yaml'
$Script:SettingsPath = Join-Path $Script:RootDir 'profiles\settings.json'
$Script:SettingsLocalPath = Join-Path $Script:RootDir 'profiles\settings.local.json'
$Script:PersonalNodesPath = Join-Path $Script:RootDir 'profiles\providers\personal.nodes.yaml'
$Script:PersonalNodesLocalPath = Join-Path $Script:RootDir 'profiles\providers\personal.nodes.local.yaml'
$Script:DataDir = Join-Path $Script:RootDir 'data'
$Script:ProviderCacheDir = Join-Path $Script:DataDir 'providers'
$Script:RuleProviderCacheDir = Join-Path $Script:DataDir 'rule-providers'
$Script:LogsDir = Join-Path $Script:DataDir 'logs'
$Script:PidFile = Join-Path $Script:DataDir 'mihomo.pid'
$Script:RuntimeStatePath = Join-Path $Script:DataDir 'runtime.json'
$Script:StdoutLog = Join-Path $Script:DataDir 'mihomo.stdout.log'
$Script:StderrLog = Join-Path $Script:DataDir 'mihomo.stderr.log'
$Script:UiRoot = Join-Path $Script:RootDir 'ui'
$Script:UiDir = Join-Path $Script:UiRoot 'metacubexd'

function Write-Title {
    param([string]$Text)
    Write-Host ''
    Write-Host ('=' * 72) -ForegroundColor DarkGray
    Write-Host ("  {0}" -f $Text) -ForegroundColor Cyan
    Write-Host ('=' * 72) -ForegroundColor DarkGray
}

function Write-Info {
    param([string]$Text)
    Write-Host ("[INFO] {0}" -f $Text) -ForegroundColor Green
}

function Write-WarnLine {
    param([string]$Text)
    Write-Host ("[WARN] {0}" -f $Text) -ForegroundColor Yellow
}

function Write-ErrorLine {
    param([string]$Text)
    Write-Host ("[ERR ] {0}" -f $Text) -ForegroundColor Red
}

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Force -Path $Path | Out-Null
    }
}

function Write-Utf8File {
    param(
        [string]$Path,
        [string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent) {
        Ensure-Directory -Path $parent
    }
    Set-Content -LiteralPath $Path -Value $Content -Encoding utf8
}

function Convert-ToYamlPath {
    param([string]$Path)
    return ($Path -replace '\\', '/')
}

function Get-SettingsFilePath {
    if (Test-Path -LiteralPath $Script:SettingsLocalPath) {
        return $Script:SettingsLocalPath
    }
    return $Script:SettingsPath
}

function Get-PersonalNodesFilePath {
    if (Test-Path -LiteralPath $Script:PersonalNodesLocalPath) {
        return $Script:PersonalNodesLocalPath
    }
    return $Script:PersonalNodesPath
}

function Quote-Yaml {
    param([AllowNull()][string]$Value)
    if ($null -eq $Value) {
        return "''"
    }
    return "'" + ($Value -replace "'", "''") + "'"
}

function New-DefaultSettings {
    return [ordered]@{
        app = [ordered]@{
            dashboard = 'MetaCubeXD'
            secret = '123456'
            externalController = '127.0.0.1:9090'
            mixedPort = 17890
            socksPort = 17891
            redirPort = 17892
            tproxyPort = 17895
            dnsPort = 11053
            allowLan = $false
            mode = 'rule'
            logLevel = 'info'
            startMode = 'proxy'
            systemProxyAuto = $true
            profileStoreSelected = $true
            profileStoreFakeIp = $true
            snifferEnabled = $true
            unifiedDelay = $true
            tcpConcurrent = $true
            healthCheckUrl = 'https://www.gstatic.com/generate_204'
            healthCheckInterval = 300
            urlTestTolerance = 50
            subscriptionProxy = 'DIRECT'
        }
        dns = [ordered]@{
            enable = $true
            ipv6 = $false
            fakeIpFilterMode = 'blacklist'
            defaultNameserver = @('223.5.5.5', '119.29.29.29')
            directNameserver = @('223.5.5.5', '119.29.29.29')
            proxyNameserver = @('https://223.5.5.5/dns-query', 'https://doh.pub/dns-query')
        }
        subscriptions = @()
    }
}

function Initialize-Workspace {
    Write-Title '初始化工作区'
    Ensure-Directory -Path (Join-Path $Script:RootDir 'config')
    Ensure-Directory -Path (Join-Path $Script:RootDir 'profiles')
    Ensure-Directory -Path (Join-Path $Script:RootDir 'profiles\providers')
    Ensure-Directory -Path $Script:DataDir
    Ensure-Directory -Path $Script:ProviderCacheDir
    Ensure-Directory -Path $Script:RuleProviderCacheDir
    Ensure-Directory -Path $Script:LogsDir
    Ensure-Directory -Path $Script:UiRoot

    if (-not (Test-Path -LiteralPath $Script:SettingsPath)) {
        Save-Settings -Settings (New-DefaultSettings)
        Write-Info '已写入默认 settings.json'
    }

    if (-not (Test-Path -LiteralPath $Script:PersonalNodesPath)) {
        $content = @"
# 在这里追加你的个人节点，保持标准 Mihomo/Clash YAML 结构。
# 菜单里的“追加 YAML 节点片段”会自动帮你缩进到 proxies 下。
proxies: []
"@
        Write-Utf8File -Path $Script:PersonalNodesPath -Content $content
        Write-Info '已写入个人节点模板文件'
    }

    if (-not (Test-Path -LiteralPath $Script:BinaryPath)) {
        Write-WarnLine '未发现 mihomo-windows-amd64.exe，请确认二进制已放在仓库根目录。'
    } else {
        Write-Info 'mihomo 二进制已就位。'
    }
}

function Load-Settings {
    $settingsFile = Get-SettingsFilePath
    if (-not (Test-Path -LiteralPath $settingsFile)) {
        Initialize-Workspace
        $settingsFile = Get-SettingsFilePath
    }
    $settings = Get-Content -LiteralPath $settingsFile -Raw | ConvertFrom-Json -AsHashtable
    $result = Normalize-Settings -Settings $settings
    if ($result.Changed) {
        Save-Settings -Settings $result.Settings
    }
    return $result.Settings
}

function Save-Settings {
    param([hashtable]$Settings)
    $json = $Settings | ConvertTo-Json -Depth 8
    Write-Utf8File -Path (Get-SettingsFilePath) -Content $json
}

function New-DefaultRuntimeState {
    return [ordered]@{
        managedSystemProxy = $false
        lastStartMode = ''
    }
}

function Load-RuntimeState {
    if (-not (Test-Path -LiteralPath $Script:RuntimeStatePath)) {
        return New-DefaultRuntimeState
    }
    try {
        $state = Get-Content -LiteralPath $Script:RuntimeStatePath -Raw | ConvertFrom-Json -AsHashtable
        if ($null -eq $state) {
            return New-DefaultRuntimeState
        }
        if (-not $state.Contains('managedSystemProxy')) {
            $state.managedSystemProxy = $false
        }
        if (-not $state.Contains('lastStartMode')) {
            $state.lastStartMode = ''
        }
        return $state
    } catch {
        return New-DefaultRuntimeState
    }
}

function Save-RuntimeState {
    param([hashtable]$State)
    $json = $State | ConvertTo-Json -Depth 4
    Write-Utf8File -Path $Script:RuntimeStatePath -Content $json
}

function Remove-RuntimeState {
    if (Test-Path -LiteralPath $Script:RuntimeStatePath) {
        Remove-Item -LiteralPath $Script:RuntimeStatePath -Force -ErrorAction SilentlyContinue
    }
}

function Get-SubscriptionField {
    param(
        [AllowNull()]$Subscription,
        [string]$Key
    )
    if ($null -eq $Subscription) {
        return $null
    }
    if ($Subscription -is [System.Collections.IDictionary]) {
        if ($Subscription.Contains($Key)) {
            return $Subscription[$Key]
        }
        return $null
    }
    $property = $Subscription.PSObject.Properties[$Key]
    if ($null -ne $property) {
        return $property.Value
    }
    return $null
}

function Get-SubscriptionNameFromUrl {
    param(
        [string]$Url,
        [int]$Index
    )
    try {
        $uri = [Uri]$Url
        if (-not [string]::IsNullOrWhiteSpace($uri.Host)) {
            return ($uri.Host -replace '^www\.', '')
        }
    } catch {
    }
    return ('subscription-{0}' -f $Index)
}

function Normalize-SubscriptionProxyName {
    param(
        [AllowNull()][string]$Value,
        [string]$Default = 'DIRECT'
    )
    $result = if ($null -eq $Value) { '' } else { [string]$Value }
    $result = $result.Trim()
    if ([string]::IsNullOrWhiteSpace($result)) {
        return $Default
    }
    return $result
}

function Get-SubscriptionDownloadProxy {
    param(
        [AllowNull()]$Subscription,
        [hashtable]$Settings
    )
    $defaultProxy = Normalize-SubscriptionProxyName -Value ([string]$Settings.app.subscriptionProxy)
    $value = [string](Get-SubscriptionField -Subscription $Subscription -Key 'downloadProxy')
    return (Normalize-SubscriptionProxyName -Value $value -Default $defaultProxy)
}

function Normalize-Settings {
    param([hashtable]$Settings)

    $changed = $false
    $defaults = New-DefaultSettings

    if (-not $Settings.Contains('app') -or $Settings.app -isnot [System.Collections.IDictionary]) {
        $Settings.app = [ordered]@{}
        $changed = $true
    }
    if (-not $Settings.Contains('dns') -or $Settings.dns -isnot [System.Collections.IDictionary]) {
        $Settings.dns = [ordered]@{}
        $changed = $true
    }

    foreach ($key in $defaults.app.Keys) {
        if (-not $Settings.app.Contains($key)) {
            $Settings.app[$key] = $defaults.app[$key]
            $changed = $true
        }
    }
    foreach ($key in $defaults.dns.Keys) {
        if (-not $Settings.dns.Contains($key)) {
            $Settings.dns[$key] = $defaults.dns[$key]
            $changed = $true
        }
    }
    if (-not $Settings.Contains('subscriptions')) {
        $Settings.subscriptions = @()
        $changed = $true
    }

    if ($Settings.app.Contains('tunEnabled')) {
        $Settings.app.startMode = if ([bool]$Settings.app.tunEnabled) { 'tun' } else { 'proxy' }
        $Settings.app.Remove('tunEnabled')
        $changed = $true
    }
    if ($Settings.app.Contains('systemProxyEnabled')) {
        $Settings.app.systemProxyAuto = [bool]$Settings.app.systemProxyEnabled
        $Settings.app.Remove('systemProxyEnabled')
        $changed = $true
    }
    if ($Settings.Contains('git')) {
        $Settings.Remove('git')
        $changed = $true
    }

    $startMode = [string]$Settings.app.startMode
    if ($startMode -notin @('proxy', 'tun')) {
        $Settings.app.startMode = 'proxy'
        $changed = $true
    }
    $Settings.app.systemProxyAuto = [bool]$Settings.app.systemProxyAuto
    $normalizedSubscriptionProxy = Normalize-SubscriptionProxyName -Value ([string]$Settings.app.subscriptionProxy)
    if ([string]$Settings.app.subscriptionProxy -ne $normalizedSubscriptionProxy) {
        $Settings.app.subscriptionProxy = $normalizedSubscriptionProxy
        $changed = $true
    }

    $normalizedSubscriptions = [System.Collections.Generic.List[hashtable]]::new()
    $index = 1
    foreach ($subscription in @($Settings.subscriptions)) {
        if ($null -eq $subscription) {
            continue
        }

        $url = if ($subscription -is [string]) {
            [string]$subscription
        } else {
            [string](Get-SubscriptionField -Subscription $subscription -Key 'url')
        }
        if ([string]::IsNullOrWhiteSpace($url)) {
            continue
        }

        $name = if ($subscription -is [string]) {
            Get-SubscriptionNameFromUrl -Url $url -Index $index
        } else {
            [string](Get-SubscriptionField -Subscription $subscription -Key 'name')
        }
        if ([string]::IsNullOrWhiteSpace($name)) {
            $name = Get-SubscriptionNameFromUrl -Url $url -Index $index
        }

        $enabledValue = if ($subscription -is [string]) {
            $true
        } else {
            Get-SubscriptionField -Subscription $subscription -Key 'enabled'
        }
        $enabled = if ($null -eq $enabledValue -or [string]::IsNullOrWhiteSpace([string]$enabledValue)) {
            $true
        } else {
            [bool]$enabledValue
        }

        $intervalValue = if ($subscription -is [string]) {
            $null
        } else {
            Get-SubscriptionField -Subscription $subscription -Key 'interval'
        }
        $interval = if ($null -eq $intervalValue -or [string]::IsNullOrWhiteSpace([string]$intervalValue)) {
            43200
        } else {
            [int]$intervalValue
        }

        $healthCheckUrl = if ($subscription -is [string]) {
            [string]$Settings.app.healthCheckUrl
        } else {
            [string](Get-SubscriptionField -Subscription $subscription -Key 'healthCheckUrl')
        }
        if ([string]::IsNullOrWhiteSpace($healthCheckUrl)) {
            $healthCheckUrl = [string]$Settings.app.healthCheckUrl
        }
        $downloadProxy = Get-SubscriptionDownloadProxy -Subscription $subscription -Settings $Settings

        $normalizedSubscriptions.Add([ordered]@{
            name = $name
            enabled = $enabled
            url = $url
            interval = $interval
            healthCheckUrl = $healthCheckUrl
            downloadProxy = $downloadProxy
        })
        $index++
    }

    $Settings.subscriptions = @($normalizedSubscriptions)
    return [pscustomobject]@{
        Settings = $Settings
        Changed = $changed
    }
}

function Convert-ToProviderId {
    param([string]$Name)
    $normalized = $Name.ToLowerInvariant() -replace '[^a-z0-9]+', '-'
    $normalized = $normalized.Trim('-')
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return 'provider'
    }
    return $normalized
}

function Get-ProviderDefinitions {
    param([hashtable]$Settings)

    $definitions = [System.Collections.Generic.List[object]]::new()
    $usedIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $personalNodesFile = Get-PersonalNodesFilePath
    $personalContent = if (Test-Path -LiteralPath $personalNodesFile) { Get-Content -LiteralPath $personalNodesFile -Raw } else { '' }
    $hasPersonalNodes = $personalContent -match '(?m)^\s*-\s+name\s*:'
    if ($hasPersonalNodes) {
        $definitions.Add([pscustomobject]@{
            Id = 'personal'
            Type = 'file'
            Path = Convert-ToYamlPath $personalNodesFile
            Url = $null
            Interval = [int]$Settings.app.healthCheckInterval
            HealthCheckUrl = [string]$Settings.app.healthCheckUrl
        })
        $null = $usedIds.Add('personal')
    }

    foreach ($subscription in @($Settings.subscriptions)) {
        if (-not $subscription.enabled) {
            continue
        }
        if ([string]::IsNullOrWhiteSpace([string]$subscription.url)) {
            continue
        }

        $baseId = Convert-ToProviderId -Name ([string]$subscription.name)
        $providerId = $baseId
        $suffix = 2
        while (-not $usedIds.Add($providerId)) {
            $providerId = '{0}-{1}' -f $baseId, $suffix
            $suffix++
        }

        $interval = if ($subscription.ContainsKey('interval')) { [int]$subscription.interval } else { 43200 }
        $healthCheckUrl = if ($subscription.ContainsKey('healthCheckUrl') -and -not [string]::IsNullOrWhiteSpace([string]$subscription.healthCheckUrl)) {
            [string]$subscription.healthCheckUrl
        } else {
            [string]$Settings.app.healthCheckUrl
        }

        $definitions.Add([pscustomobject]@{
            Id = $providerId
            DisplayName = [string]$subscription.name
            Type = 'http'
            Path = Convert-ToYamlPath (Join-Path $Script:ProviderCacheDir ("{0}.yaml" -f $providerId))
            Url = [string]$subscription.url
            Interval = $interval
            HealthCheckUrl = $healthCheckUrl
            DownloadProxy = (Get-SubscriptionDownloadProxy -Subscription $subscription -Settings $Settings)
        })
    }

    return $definitions
}

function Get-NodeFilters {
    return [ordered]@{
        All = '^(?!.*?(?i)(GB\s*[\|丨]\s*GB|Traffic|Reset|Days|Left|Expire|Date|Direct|直连|套餐|流量|重置|剩余|到期|时间|官网|网址|客服)).*$'
        US = '^(?=.*?(?i)(United States|America|\bUS\b|硅谷|家宽|洛杉矶|西雅图|纽约|芝加哥|拉斯维加斯|美帝|美国)).*(?<!(?i)(回国|过期|剩余|官网|网址|节点|订阅|机场|客服|校园|本土)).*$'
        JP = '^(?=.*?(?i)(Japan|\bJP\b|东京|大阪|埼玉|川日|泉日|日区|日本)).*(?<!(?i)(回国|过期|剩余|官网|网址|节点|订阅|机场|客服|校园|本土)).*$'
        SG = '^(?=.*?(?i)(Singapore|\bSG\b|新加坡|狮城|狮)).*(?<!(?i)(回国|过期|剩余|官网|网址|节点|订阅|机场|客服|校园|本土)).*$'
        TW = '^(?=.*?(?i)(Taiwan|\bTW\b|\bTai(?:wan)?\b|台湾|台北|台中|台南|高雄|新竹)).*(?<!(?i)(回国|过期|剩余|官网|网址|节点|订阅|机场|客服|校园|本土)).*$'
        HK = '^(?=.*?(?i)(\bHK\b|Hong.?Kong|香港|深港|广港|港区)).*(?<!(?i)(回国|过期|剩余|官网|网址|节点|订阅|机场|客服|校园|本土)).*$'
    }
}

function Get-ProviderExcludeFilter {
    return '(?i)(GB\s*[\|丨]\s*GB|Traffic|Reset|Days|Left|Expire|Date|Direct|直连|套餐|流量|重置|剩余|到期|时间|官网|网址|客服|订阅|机场)'
}

function Get-ProviderDisplayName {
    param([string]$Name)
    $displayName = $Name.Trim()
    if ([string]::IsNullOrWhiteSpace($displayName)) {
        return 'SUB'
    }
    return $displayName
}

function Get-NodeFilters {
    return [ordered]@{
        All = '^(?!.*?(?i)(GB\s*[\|丨｜]\s*GB|Traffic|Reset|Days|Left|Expire|Date|Direct|直连|套餐|流量|重置|剩余|到期|时间|客服|中文域名)).*$'
        US = '(?i)(United States|America|\bUS\b|硅谷|家宽|洛杉矶|西雅图|纽约|芝加哥|拉斯维加斯|美帝|美国)'
        JP = '(?i)(Japan|\bJP\b|东京|大阪|埼玉|川日|泉日|日区|日本)'
        SG = '(?i)(Singapore|\bSG\b|新加坡|狮城|狮)'
        TW = '(?i)(Taiwan|\bTW\b|\bTai(?:wan)?\b|台湾|台北|台中|台南|高雄|新竹)'
        HK = '(?i)(\bHK\b|Hong.?Kong|香港|深港|广港|港区)'
    }
}

function Get-ProviderExcludeFilter {
    return '(?i)(GB\s*[\|丨｜]\s*GB|Traffic|Reset|Days|Left|Expire|Date|Direct|直连|套餐|流量|重置|剩余|到期|时间|客服|中文域名)'
}

function Build-RuleProvidersBlock {
    $providers = @(
        [ordered]@{ name = 'fakeipfilter'; type = 'http'; behavior = 'domain'; format = 'text'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/juewuy/ShellCrash@dev/public/fake_ip_filter.list'; file = 'fakeipfilter.list' },
        [ordered]@{ name = 'ads_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/category-ads-all.mrs'; file = 'ads_domain.mrs' },
        [ordered]@{ name = 'private_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/private.mrs'; file = 'private_domain.mrs' },
        [ordered]@{ name = 'ai_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/category-ai-!cn.mrs'; file = 'ai_domain.mrs' },
        [ordered]@{ name = 'x_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/x.mrs'; file = 'x_domain.mrs' },
        [ordered]@{ name = 'youtube_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/youtube.mrs'; file = 'youtube_domain.mrs' },
        [ordered]@{ name = 'google_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/google.mrs'; file = 'google_domain.mrs' },
        [ordered]@{ name = 'github_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/github.mrs'; file = 'github_domain.mrs' },
        [ordered]@{ name = 'steam_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/steam.mrs'; file = 'steam_domain.mrs' },
        [ordered]@{ name = 'sony_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/sony.mrs'; file = 'sony_domain.mrs' },
        [ordered]@{ name = 'telegram_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/telegram.mrs'; file = 'telegram_domain.mrs' },
        [ordered]@{ name = 'onedrive_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/onedrive.mrs'; file = 'onedrive_domain.mrs' },
        [ordered]@{ name = 'microsoft_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/microsoft.mrs'; file = 'microsoft_domain.mrs' },
        [ordered]@{ name = 'apple_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/apple.mrs'; file = 'apple_domain.mrs' },
        [ordered]@{ name = 'speedtest_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/ookla-speedtest.mrs'; file = 'speedtest_domain.mrs' },
        [ordered]@{ name = 'geolocation_non_cn_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/geolocation-!cn.mrs'; file = 'geolocation_non_cn_domain.mrs' },
        [ordered]@{ name = 'cn_domain'; type = 'http'; behavior = 'domain'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geosite/cn.mrs'; file = 'cn_domain.mrs' },
        [ordered]@{ name = 'private_ip'; type = 'http'; behavior = 'ipcidr'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geoip/private.mrs'; file = 'private_ip.mrs' },
        [ordered]@{ name = 'cn_ip'; type = 'http'; behavior = 'ipcidr'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geoip/cn.mrs'; file = 'cn_ip.mrs' },
        [ordered]@{ name = 'google_ip'; type = 'http'; behavior = 'ipcidr'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo/geoip/google.mrs'; file = 'google_ip.mrs' },
        [ordered]@{ name = 'apple_ip'; type = 'http'; behavior = 'ipcidr'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo-lite/geoip/apple.mrs'; file = 'apple_ip.mrs' },
        [ordered]@{ name = 'telegram_ip'; type = 'http'; behavior = 'ipcidr'; format = 'mrs'; interval = 43200; url = 'https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo-lite/geoip/telegram.mrs'; file = 'telegram_ip.mrs' }
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($provider in $providers) {
        $lines.Add("  $($provider.name):")
        $lines.Add("    type: $($provider.type)")
        $lines.Add("    behavior: $($provider.behavior)")
        $lines.Add("    format: $($provider.format)")
        $lines.Add("    interval: $($provider.interval)")
        $lines.Add("    url: $(Quote-Yaml $provider.url)")
        $lines.Add("    path: $(Quote-Yaml (Convert-ToYamlPath (Join-Path $Script:RuleProviderCacheDir $provider.file)))")
    }
    return ($lines -join [Environment]::NewLine)
}

function Build-ProxyProvidersBlock {
    param(
        [object[]]$Definitions,
        [hashtable]$Settings
    )

    if (-not $Definitions -or $Definitions.Count -eq 0) {
        return ' {}'
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($definition in $Definitions) {
        $lines.Add("  $($definition.Id):")
        $lines.Add("    type: $($definition.Type)")
        $lines.Add("    path: $(Quote-Yaml $definition.Path)")
        if ($definition.Type -eq 'http') {
            $displayName = if ($definition.PSObject.Properties.Name -contains 'DisplayName') {
                Get-ProviderDisplayName -Name ([string]$definition.DisplayName)
            } else {
                Get-ProviderDisplayName -Name $definition.Id
            }
            $lines.Add("    url: $(Quote-Yaml $definition.Url)")
            $lines.Add("    interval: $($definition.Interval)")
            $lines.Add("    proxy: $(Quote-Yaml ([string]$definition.DownloadProxy))")
            $lines.Add('    override:')
            $lines.Add("      additional-prefix: $(Quote-Yaml ("[{0}] " -f $displayName))")
            $lines.Add('      proxy-name:')
            $lines.Add("        - pattern: $(Quote-Yaml '^(?:中文|中国)(?:官网|域名)[:：]\s*')")
            $lines.Add("          target: $(Quote-Yaml '')")
            $lines.Add("        - pattern: $(Quote-Yaml '^\[[^\]]+\]\s*')")
            $lines.Add("          target: $(Quote-Yaml '')")
            $lines.Add("        - pattern: $(Quote-Yaml '_+')")
            $lines.Add("          target: $(Quote-Yaml ' ')")
            $lines.Add("        - pattern: $(Quote-Yaml '\s{2,}')")
            $lines.Add("          target: $(Quote-Yaml ' ')")
            $lines.Add("        - pattern: $(Quote-Yaml '[|｜丨]{2,}')")
            $lines.Add("          target: $(Quote-Yaml '|')")
            $lines.Add("    filter: $(Quote-Yaml ((Get-NodeFilters).All))")
            $lines.Add("    exclude-filter: $(Quote-Yaml (Get-ProviderExcludeFilter))")
        }
        $lines.Add('    health-check:')
        $lines.Add('      enable: true')
        $lines.Add("      url: $(Quote-Yaml $definition.HealthCheckUrl)")
        $lines.Add("      interval: $([int]$Settings.app.healthCheckInterval)")
        $lines.Add('      lazy: true')
        $lines.Add('      expected-status: 204')
    }
    return ($lines -join [Environment]::NewLine)
}

function Add-ListLines {
    param(
        [System.Collections.Generic.List[string]]$Lines,
        [int]$Indent,
        [string]$Key,
        [string[]]$Values
    )
    if (-not $Values -or $Values.Count -eq 0) {
        return
    }
    $Lines.Add((' ' * $Indent) + "${Key}:")
    foreach ($value in $Values) {
        $Lines.Add((' ' * ($Indent + 2)) + "- $(Quote-Yaml $value)")
    }
}

function Build-ProxyGroupsBlock {
    param(
        [object[]]$Definitions,
        [hashtable]$Settings
    )

    $filters = Get-NodeFilters
    $providerIds = [System.Collections.Generic.List[string]]::new()
    $personalProviderIds = [System.Collections.Generic.List[string]]::new()
    $subscriptionProviderIds = [System.Collections.Generic.List[string]]::new()
    foreach ($definition in $Definitions) {
        if ($null -ne $definition -and $definition.PSObject.Properties.Name -contains 'Id') {
            $definitionId = [string]$definition.Id
            $providerIds.Add($definitionId)
            if ($definitionId -eq 'personal') {
                $personalProviderIds.Add($definitionId)
            } else {
                $subscriptionProviderIds.Add($definitionId)
            }
        }
    }
    $healthUrl = [string]$Settings.app.healthCheckUrl
    $healthInterval = [int]$Settings.app.healthCheckInterval
    $tolerance = [int]$Settings.app.urlTestTolerance

    $personalTargets = if ($personalProviderIds.Count -gt 0) {
        @('自建节点', '自建自动', '自建故转')
    } else {
        @()
    }
    $proxyTargets = @($personalTargets + @('自动选择', '全部节点', 'DIRECT', '美国自动', '日本自动', '狮城自动', '台湾自动', '香港自动', '美国故转', '日本故转', '狮城故转', '台湾故转', '香港故转', '美国节点', '日本节点', '狮城节点', '台湾节点', '香港节点'))
    $directTargets = @('DIRECT') + $personalTargets + @('自动选择', '全部节点', '美国自动', '日本自动', '狮城自动', '台湾自动', '香港自动', '美国故转', '日本故转', '狮城故转', '台湾故转', '香港故转', '美国节点', '日本节点', '狮城节点', '台湾节点', '香港节点')
    $usPriorityTargets = @($personalTargets + @('美国故转', '日本故转', '狮城故转', '台湾故转', '香港故转', '默认代理'))

    if ($providerIds.Count -eq 0) {
        $groups = @(
            [ordered]@{ name = '全部节点'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '自动选择'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '故障转移'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '负载均衡'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '默认代理'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '国内直连'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'AIGC'; type = 'select'; proxies = @('REJECT', 'DIRECT') },
            [ordered]@{ name = 'GitHub'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'X'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'Sony'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'Telegram'; type = 'select'; proxies = @('REJECT', 'DIRECT') },
            [ordered]@{ name = 'Google'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'YouTube'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'Microsoft'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'Apple'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'Steam'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = 'OneDrive'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '下载服务'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '广告拦截'; type = 'select'; proxies = @('REJECT', 'DIRECT') },
            [ordered]@{ name = '漏网之鱼'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '美国节点'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '日本节点'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '狮城节点'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '台湾节点'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '香港节点'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '美国自动'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '日本自动'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '狮城自动'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '台湾自动'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '香港自动'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '美国故转'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '日本故转'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '狮城故转'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '台湾故转'; type = 'select'; proxies = @('DIRECT') },
            [ordered]@{ name = '香港故转'; type = 'select'; proxies = @('DIRECT') }
        )
    } else {
        $groups = @()
        if ($personalProviderIds.Count -gt 0) {
            $groups += @(
                [ordered]@{ name = '自建节点'; type = 'select'; use = $personalProviderIds; filter = $filters.All },
                [ordered]@{ name = '自建自动'; type = 'url-test'; use = $personalProviderIds; filter = $filters.All; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance },
                [ordered]@{ name = '自建故转'; type = 'fallback'; use = $personalProviderIds; filter = $filters.All; url = $healthUrl; interval = $healthInterval }
            )
        }
        $groups += @(
            [ordered]@{ name = '自动选择'; type = 'url-test'; use = $providerIds; filter = $filters.All; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance },
            [ordered]@{ name = '全部节点'; type = 'select'; use = $providerIds; filter = $filters.All },
            [ordered]@{ name = '故障转移'; type = 'fallback'; use = $providerIds; filter = $filters.All; url = $healthUrl; interval = $healthInterval },
            [ordered]@{ name = '负载均衡'; type = 'load-balance'; use = $providerIds; filter = $filters.All; url = $healthUrl; interval = $healthInterval; strategy = 'consistent-hashing' },
            [ordered]@{ name = '默认代理'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = '国内直连'; type = 'select'; proxies = $directTargets },
            [ordered]@{ name = 'AIGC'; type = 'select'; proxies = @($usPriorityTargets + @('REJECT')) },
            [ordered]@{ name = 'Steam'; type = 'select'; proxies = $directTargets },
            [ordered]@{ name = 'OneDrive'; type = 'select'; proxies = $directTargets },
            [ordered]@{ name = 'Microsoft'; type = 'select'; proxies = $directTargets },
            [ordered]@{ name = 'Apple'; type = 'select'; proxies = $directTargets },
            [ordered]@{ name = 'GitHub'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = 'X'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = 'Sony'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = 'Telegram'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = 'Google'; type = 'select'; proxies = $usPriorityTargets },
            [ordered]@{ name = 'YouTube'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = '下载服务'; type = 'select'; proxies = $directTargets },
            [ordered]@{ name = '广告拦截'; type = 'select'; proxies = @('REJECT', 'DIRECT') },
            [ordered]@{ name = '漏网之鱼'; type = 'select'; proxies = $proxyTargets },
            [ordered]@{ name = '美国节点'; type = 'select'; use = $providerIds; filter = $filters.US },
            [ordered]@{ name = '日本节点'; type = 'select'; use = $providerIds; filter = $filters.JP },
            [ordered]@{ name = '狮城节点'; type = 'select'; use = $providerIds; filter = $filters.SG },
            [ordered]@{ name = '台湾节点'; type = 'select'; use = $providerIds; filter = $filters.TW },
            [ordered]@{ name = '香港节点'; type = 'select'; use = $providerIds; filter = $filters.HK },
            [ordered]@{ name = '美国故转'; type = 'fallback'; use = $providerIds; filter = $filters.US; url = $healthUrl; interval = $healthInterval },
            [ordered]@{ name = '日本故转'; type = 'fallback'; use = $providerIds; filter = $filters.JP; url = $healthUrl; interval = $healthInterval },
            [ordered]@{ name = '狮城故转'; type = 'fallback'; use = $providerIds; filter = $filters.SG; url = $healthUrl; interval = $healthInterval },
            [ordered]@{ name = '台湾故转'; type = 'fallback'; use = $providerIds; filter = $filters.TW; url = $healthUrl; interval = $healthInterval },
            [ordered]@{ name = '香港故转'; type = 'fallback'; use = $providerIds; filter = $filters.HK; url = $healthUrl; interval = $healthInterval },
            [ordered]@{ name = '美国自动'; type = 'url-test'; use = $providerIds; filter = $filters.US; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance },
            [ordered]@{ name = '日本自动'; type = 'url-test'; use = $providerIds; filter = $filters.JP; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance },
            [ordered]@{ name = '狮城自动'; type = 'url-test'; use = $providerIds; filter = $filters.SG; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance },
            [ordered]@{ name = '台湾自动'; type = 'url-test'; use = $providerIds; filter = $filters.TW; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance },
            [ordered]@{ name = '香港自动'; type = 'url-test'; use = $providerIds; filter = $filters.HK; url = $healthUrl; interval = $healthInterval; tolerance = $tolerance }
        )
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($group in $groups) {
        $lines.Add("  - name: $(Quote-Yaml $group.name)")
        $lines.Add("    type: $($group.type)")
        if ($group.Contains('use')) {
            Add-ListLines -Lines $lines -Indent 4 -Key 'use' -Values @($group.use)
        }
        if ($group.Contains('proxies')) {
            Add-ListLines -Lines $lines -Indent 4 -Key 'proxies' -Values @($group.proxies)
        }
        if ($group.Contains('filter')) {
            $lines.Add("    filter: $(Quote-Yaml $group.filter)")
        }
        if ($group.Contains('url')) {
            $lines.Add("    url: $(Quote-Yaml $group.url)")
        }
        if ($group.Contains('interval')) {
            $lines.Add("    interval: $($group.interval)")
        }
        if ($group.Contains('tolerance')) {
            $lines.Add("    tolerance: $($group.tolerance)")
        }
        if ($group.Contains('strategy')) {
            $lines.Add("    strategy: $(Quote-Yaml $group.strategy)")
        }
    }
    return ($lines -join [Environment]::NewLine)
}

function Build-RulesBlock {
    $rules = @(
        'IP-CIDR,169.254.169.254/32,REJECT,no-resolve',
        'DST-PORT,11434,REJECT',
        'DOMAIN,t-ring-fdv2.msedge.net,REJECT,no-resolve',
        'IP-CIDR,223.5.5.5/32,DIRECT,no-resolve',
        'IP-CIDR,223.6.6.6/32,DIRECT,no-resolve',
        'IP-CIDR,119.29.29.29/32,DIRECT,no-resolve',
        'RULE-SET,private_ip,DIRECT,no-resolve',
        'RULE-SET,private_domain,DIRECT',
        'RULE-SET,ads_domain,广告拦截',
        'RULE-SET,speedtest_domain,DIRECT',
        'RULE-SET,apple_domain,Apple',
        'RULE-SET,apple_ip,Apple,no-resolve',
        'RULE-SET,ai_domain,AIGC',
        'RULE-SET,onedrive_domain,OneDrive',
        'RULE-SET,steam_domain,Steam',
        'RULE-SET,github_domain,GitHub',
        'RULE-SET,x_domain,X',
        'RULE-SET,telegram_ip,Telegram,no-resolve',
        'RULE-SET,telegram_domain,Telegram',
        'RULE-SET,sony_domain,Sony',
        'RULE-SET,microsoft_domain,Microsoft',
        'RULE-SET,youtube_domain,YouTube',
        'RULE-SET,google_domain,Google',
        'RULE-SET,google_ip,Google,no-resolve',
        'PROCESS-NAME,qbittorrent.exe,下载服务',
        'PROCESS-NAME,aria2c.exe,下载服务',
        'RULE-SET,cn_domain,DIRECT',
        'RULE-SET,cn_ip,DIRECT,no-resolve',
        'RULE-SET,geolocation_non_cn_domain,默认代理',
        'MATCH,漏网之鱼'
    )
    return (($rules | ForEach-Object { "  - $_" }) -join [Environment]::NewLine)
}

function Build-ConfigContent {
    param([hashtable]$Settings)

    $definitions = Get-ProviderDefinitions -Settings $Settings
    $proxyProvidersBlock = Build-ProxyProvidersBlock -Definitions $definitions -Settings $Settings
    $ruleProvidersBlock = Build-RuleProvidersBlock
    $proxyGroupsBlock = Build-ProxyGroupsBlock -Definitions $definitions -Settings $Settings
    $rulesBlock = Build-RulesBlock

    $externalUiPath = Convert-ToYamlPath $Script:UiDir
    $bindAddress = if ($Settings.app.allowLan) { '*' } else { '127.0.0.1' }
    $tunEnable = if ([string]$Settings.app.startMode -eq 'tun') { 'true' } else { 'false' }
    $snifferEnable = if ($Settings.app.snifferEnabled) { 'true' } else { 'false' }
    $storeSelected = if ($Settings.app.profileStoreSelected) { 'true' } else { 'false' }
    $storeFakeIp = if ($Settings.app.profileStoreFakeIp) { 'true' } else { 'false' }
    $unifiedDelay = if ($Settings.app.unifiedDelay) { 'true' } else { 'false' }
    $tcpConcurrent = if ($Settings.app.tcpConcurrent) { 'true' } else { 'false' }
    $dnsEnable = if ($Settings.dns.enable) { 'true' } else { 'false' }
    $dnsIpv6 = if ($Settings.dns.ipv6) { 'true' } else { 'false' }

    $defaultDnsLines = ($Settings.dns.defaultNameserver | ForEach-Object { "    - $(Quote-Yaml $_)" }) -join [Environment]::NewLine
    $directDnsLines = ($Settings.dns.directNameserver | ForEach-Object { "    - $(Quote-Yaml $_)" }) -join [Environment]::NewLine
    $proxyDnsLines = ($Settings.dns.proxyNameserver | ForEach-Object { "    - $(Quote-Yaml $_)" }) -join [Environment]::NewLine

    return @"
mixed-port: $([int]$Settings.app.mixedPort)
socks-port: $([int]$Settings.app.socksPort)
allow-lan: $($Settings.app.allowLan.ToString().ToLowerInvariant())
bind-address: $(Quote-Yaml $bindAddress)
mode: $(Quote-Yaml ([string]$Settings.app.mode))
log-level: $(Quote-Yaml ([string]$Settings.app.logLevel))
ipv6: false
tcp-concurrent: $tcpConcurrent
unified-delay: $unifiedDelay
find-process-mode: strict
external-controller: $(Quote-Yaml ([string]$Settings.app.externalController))
secret: $(Quote-Yaml ([string]$Settings.app.secret))
external-ui: $(Quote-Yaml $externalUiPath)

profile:
  store-selected: $storeSelected
  store-fake-ip: $storeFakeIp

sniffer:
  enable: $snifferEnable
  parse-pure-ip: true
  sniff:
    HTTP:
      ports:
        - 80
        - 8080-8880
      override-destination: true
    TLS:
      ports:
        - 443
        - 8443
    QUIC:
      ports:
        - 443
        - 8443
  force-domain:
    - $(Quote-Yaml '+.v2ex.com')
  skip-domain:
    - $(Quote-Yaml 'Mijia Cloud')
    - $(Quote-Yaml 'dlg.io.mi.com')
    - $(Quote-Yaml '+.push.apple.com')
  skip-src-address:
    - '192.168.1.0/24'
  skip-dst-address:
    - '91.105.192.0/23'
    - '91.108.4.0/22'
    - '91.108.8.0/21'
    - '91.108.16.0/21'
    - '91.108.56.0/22'
    - '95.161.64.0/20'
    - '149.154.160.0/20'
    - '185.76.151.0/24'
    - '2001:67c:4e8::/48'
    - '2001:b28:f23c::/47'
    - '2001:b28:f23f::/48'
    - '2a0a:f280:203::/48'

dns:
  enable: $dnsEnable
  ipv6: $dnsIpv6
  listen: $(Quote-Yaml ("127.0.0.1:{0}" -f [int]$Settings.app.dnsPort))
  cache-algorithm: arc
  prefer-h3: true
  respect-rules: true
  use-hosts: true
  use-system-hosts: true
  enhanced-mode: fake-ip
  fake-ip-range: '198.18.0.1/16'
  fake-ip-filter-mode: $(Quote-Yaml ([string]$Settings.dns.fakeIpFilterMode))
  fake-ip-filter:
    - 'rule-set:fakeipfilter'
  default-nameserver:
$defaultDnsLines
  nameserver:
$proxyDnsLines
  proxy-server-nameserver:
$proxyDnsLines
  direct-nameserver:
$directDnsLines

tun:
  enable: $tunEnable
  stack: mixed
  auto-route: true
  auto-redirect: true
  strict-route: true
  dns-hijack:
    - $(Quote-Yaml 'any:53')
    - $(Quote-Yaml 'tcp://any:53')

proxy-providers:
$proxyProvidersBlock

rule-providers:
$ruleProvidersBlock

proxy-groups:
$proxyGroupsBlock

rules:
$rulesBlock
"@
}

function Build-Config {
    Write-Title '生成配置'
    Initialize-Workspace
    $settings = Load-Settings
    $content = Build-ConfigContent -Settings $settings
    Write-Utf8File -Path $Script:ConfigPath -Content $content
    Write-Info "配置已生成：$Script:ConfigPath"
}

function Test-ConfigFile {
    Write-Title '检测配置'
    if (-not (Test-Path -LiteralPath $Script:BinaryPath)) {
        throw '未找到 mihomo 可执行文件。'
    }
    if (-not (Test-Path -LiteralPath $Script:ConfigPath)) {
        Build-Config
    }
    Ensure-Directory -Path $Script:DataDir
    Ensure-Directory -Path $Script:ProviderCacheDir
    Ensure-Directory -Path $Script:RuleProviderCacheDir

    & $Script:BinaryPath -d $Script:HomeDir -f $Script:ConfigPath -t
    if ($LASTEXITCODE -ne 0) {
        throw "配置语法检测失败，exit code=$LASTEXITCODE"
    }
    Write-Info '配置语法检测通过。'
}

function Get-RunningProcess {
    if (-not (Test-Path -LiteralPath $Script:PidFile)) {
        return $null
    }
    $pidText = Get-Content -LiteralPath $Script:PidFile -Raw
    if ([string]::IsNullOrWhiteSpace($pidText)) {
        return $null
    }
    $pidValue = [int]$pidText.Trim()
    $process = Get-Process -Id $pidValue -ErrorAction SilentlyContinue
    if (-not $process) {
        Remove-Item -LiteralPath $Script:PidFile -Force -ErrorAction SilentlyContinue
        return $null
    }
    return $process
}

function Ensure-AdminForTun {
    param([hashtable]$Settings)
    if (-not $Settings.app.tunEnabled) {
        return
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-WarnLine '当前启用了 TUN，但 PowerShell 不是管理员权限。启动可能失败。'
    }
}

function Start-Mihomo {
    Write-Title '启动 Mihomo'
    if (-not (Test-Path -LiteralPath $Script:BinaryPath)) {
        throw '未找到 mihomo 可执行文件。'
    }
    $running = Get-RunningProcess
    if ($running) {
        Write-WarnLine "Mihomo 已在运行，PID=$($running.Id)"
        return
    }

    Build-Config
    Test-ConfigFile
    Test-ConfigFile
    $settings = Load-Settings
    Ensure-Directory -Path $Script:DataDir
    Ensure-Directory -Path $Script:ProviderCacheDir
    Ensure-Directory -Path $Script:RuleProviderCacheDir
    Ensure-AdminForTun -Settings $settings

    $arguments = @('-f', $Script:ConfigPath, '-d', $Script:HomeDir)
    $process = Start-Process -FilePath $Script:BinaryPath -ArgumentList $arguments -WorkingDirectory $Script:RootDir -WindowStyle Hidden -RedirectStandardOutput $Script:StdoutLog -RedirectStandardError $Script:StderrLog -PassThru
    Set-Content -LiteralPath $Script:PidFile -Value $process.Id -Encoding utf8
    Start-Sleep -Seconds 2
    $alive = Get-Process -Id $process.Id -ErrorAction SilentlyContinue
    if (-not $alive) {
        Remove-Item -LiteralPath $Script:PidFile -Force -ErrorAction SilentlyContinue
        throw "Mihomo 启动后立即退出，请检查 data\\mihomo.stdout.log 与 data\\mihomo.stderr.log。"
    }
    Write-Info "Mihomo 已启动，PID=$($process.Id)"
    Write-Info '控制面板：http://127.0.0.1:9090/ui/'
}

function Stop-Mihomo {
    Write-Title '停止 Mihomo'
    $running = Get-RunningProcess
    if (-not $running) {
        Write-WarnLine 'Mihomo 当前未运行。'
        if (Test-Path -LiteralPath $Script:PidFile) {
            Remove-Item -LiteralPath $Script:PidFile -Force
        }
        return
    }

    Stop-Process -Id $running.Id -Force
    Remove-Item -LiteralPath $Script:PidFile -Force -ErrorAction SilentlyContinue
    Write-Info "已停止 Mihomo，PID=$($running.Id)"
}

function Restart-Mihomo {
    Stop-Mihomo
    Start-Mihomo
}

function Confirm-DangerousAction {
    param(
        [string]$Operation,
        [string]$Scope,
        [string]$Risk
    )
    Write-Host ''
    Write-Host '⚠️ 危险操作检测！' -ForegroundColor Yellow
    Write-Host ''
    Write-Host ("操作类型：{0}" -f $Operation) -ForegroundColor Yellow
    Write-Host ("影响范围：{0}" -f $Scope) -ForegroundColor Yellow
    Write-Host ("风险评估：{0}" -f $Risk) -ForegroundColor Yellow
    Write-Host ''
    $inputValue = Read-Host '请确认是否继续？请输入 确认'
    return $inputValue -eq '确认'
}

function Invoke-InternetOptionRefresh {
    if (-not ('WinInet.NativeMethods' -as [type])) {
        Add-Type -Namespace WinInet -Name NativeMethods -MemberDefinition @'
[DllImport("wininet.dll", SetLastError=true)]
public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);
'@
    }
    [void][WinInet.NativeMethods]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
    [void][WinInet.NativeMethods]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
}

function Enable-SystemProxy {
    Write-Title '启用 Windows 系统代理'
    if (-not (Confirm-DangerousAction -Operation '修改当前用户系统代理' -Scope 'HKCU Internet Settings' -Risk '会立即影响浏览器和部分系统网络请求')) {
        Write-WarnLine '已取消系统代理变更。'
        return
    }

    $settings = Load-Settings
    $proxyServer = '127.0.0.1:{0}' -f [int]$settings.app.mixedPort
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 1
    Set-ItemProperty -Path $key -Name ProxyServer -Value $proxyServer
    Set-ItemProperty -Path $key -Name ProxyOverride -Value '<local>;localhost;127.*;10.*;172.16.*;192.168.*'
    Invoke-InternetOptionRefresh
    Write-Info "系统代理已启用：$proxyServer"
}

function Disable-SystemProxy {
    Write-Title '关闭 Windows 系统代理'
    if (-not (Confirm-DangerousAction -Operation '关闭当前用户系统代理' -Scope 'HKCU Internet Settings' -Risk '依赖系统代理的软件会恢复直连')) {
        Write-WarnLine '已取消系统代理变更。'
        return
    }

    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 0
    Invoke-InternetOptionRefresh
    Write-Info '系统代理已关闭。'
}

function Open-Dashboard {
    Write-Title '打开 Web 面板'
    $settings = Load-Settings
    $controller = [string]$settings.app.externalController
    $parts = $controller.Split(':', 2)
    $hostName = if ($parts.Count -gt 0) { $parts[0] } else { '127.0.0.1' }
    $port = if ($parts.Count -gt 1) { $parts[1] } else { '9090' }
    $url = 'http://{0}:{1}/ui/?hostname={0}&port={1}&secret={2}' -f $hostName, $port, [Uri]::EscapeDataString([string]$settings.app.secret)
    Start-Process $url
    Write-Info $url
}

function Show-Status {
    Write-Title '当前状态'
    $settings = Load-Settings
    $running = Get-RunningProcess
    if ($running) {
        Write-Info "运行状态：运行中，PID=$($running.Id)"
    } else {
        Write-WarnLine '运行状态：未启动'
    }

    Write-Host ("控制器：{0}" -f $settings.app.externalController)
    Write-Host ("密码：{0}" -f $settings.app.secret)
    Write-Host ("TUN：{0}" -f ($(if ($settings.app.tunEnabled) { '开启' } else { '关闭' })))
    Write-Host ("系统代理建议：{0}" -f ($(if ($settings.app.systemProxyEnabled) { '开启' } else { '关闭' })))
    Write-Host ("订阅数量：{0}" -f (@($settings.subscriptions).Count))
    Write-Host ("个人节点文件：{0}" -f $Script:PersonalNodesPath)
    Write-Host ("Web 面板目录：{0}" -f $Script:UiDir)

    if (Test-Path -LiteralPath $Script:UiDir) {
        Write-Info 'Web 面板目录已存在。'
    } else {
        Write-WarnLine 'Web 面板尚未安装。'
    }

    if ($running) {
        try {
            $secret = [string]$settings.app.secret
            $headers = @{ Authorization = "Bearer $secret" }
            $versionInfo = Invoke-RestMethod -Uri ("http://{0}/version" -f [string]$settings.app.externalController) -Headers $headers -Method Get -TimeoutSec 5
            if ($versionInfo) {
                $versionText = if ($versionInfo.PSObject.Properties.Name -contains 'version') { $versionInfo.version } else { [string]$versionInfo }
                Write-Info ("控制器版本：{0}" -f $versionText)
            }
        } catch {
            Write-WarnLine '控制器 API 未响应，可能是面板未连通或程序刚启动。'
        }
    }
}

function Install-WebUi {
    Write-Title '安装 / 更新 Web 面板'
    Initialize-Workspace
    $tempZip = Join-Path $env:TEMP 'metacubexd-gh-pages.zip'
    $tempDir = Join-Path $env:TEMP 'metacubexd-gh-pages'
    $url = 'https://github.com/MetaCubeX/metacubexd/archive/refs/heads/gh-pages.zip'

    if (Test-Path -LiteralPath $tempZip) {
        Remove-Item -LiteralPath $tempZip -Force
    }
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force
    }
    if (Test-Path -LiteralPath $Script:UiDir) {
        Remove-Item -LiteralPath $Script:UiDir -Recurse -Force
    }

    Write-Info "下载地址：$url"
    Invoke-WebRequest -Uri $url -OutFile $tempZip
    Expand-Archive -LiteralPath $tempZip -DestinationPath $tempDir -Force

    $sourceDir = Get-ChildItem -LiteralPath $tempDir -Directory | Select-Object -First 1
    if (-not $sourceDir) {
        throw 'Web 面板压缩包解压后未找到目录。'
    }
    Move-Item -LiteralPath $sourceDir.FullName -Destination $Script:UiDir
    Remove-Item -LiteralPath $tempZip -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Info "Web 面板已安装到：$Script:UiDir"
}

function Show-Subscriptions {
    $settings = Load-Settings
    Write-Title '订阅列表'
    if (@($settings.subscriptions).Count -eq 0) {
        Write-WarnLine '当前没有订阅。'
        return
    }
    $index = 1
    foreach ($item in @($settings.subscriptions)) {
        Write-Host ('[{0}] {1}' -f $index, $item.name)
        Write-Host ('    启用: {0}' -f $(if ($item.enabled) { '是' } else { '否' }))
        Write-Host ('    URL : {0}' -f $item.url)
        Write-Host ('    间隔: {0}s' -f $item.interval)
        Write-Host ('    拉取: {0}' -f (Get-SubscriptionDownloadProxy -Subscription $item -Settings $settings))
        $index++
    }
}

function Add-Subscription {
    $settings = Load-Settings
    Write-Title '新增订阅'
    $name = Read-Host '订阅名称'
    $url = Read-Host '订阅 URL'
    if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($url)) {
        Write-WarnLine '名称和 URL 都不能为空。'
        return
    }

    $intervalText = Read-Host '拉取间隔秒数（默认 43200）'
    $interval = if ([string]::IsNullOrWhiteSpace($intervalText)) { 43200 } else { [int]$intervalText }
    $healthCheckUrl = Read-Host ('健康检查地址（默认 {0}）' -f $settings.app.healthCheckUrl)
    if ([string]::IsNullOrWhiteSpace($healthCheckUrl)) {
        $healthCheckUrl = [string]$settings.app.healthCheckUrl
    }
    $downloadProxy = Read-Host ('订阅拉取代理（默认 {0}，可填 DIRECT / 自建节点 / 指定节点名）' -f [string]$settings.app.subscriptionProxy)
    $downloadProxy = Normalize-SubscriptionProxyName -Value $downloadProxy -Default ([string]$settings.app.subscriptionProxy)

    $settings.subscriptions = @($settings.subscriptions) + @(
        [ordered]@{
            name = $name
            enabled = $true
            url = $url
            interval = $interval
            healthCheckUrl = $healthCheckUrl
            downloadProxy = $downloadProxy
        }
    )
    Save-Settings -Settings $settings
    Write-Info '订阅已保存。'
}

function Toggle-Subscription {
    $settings = Load-Settings
    Show-Subscriptions
    if (@($settings.subscriptions).Count -eq 0) {
        return
    }
    $indexText = Read-Host '输入要切换启用状态的序号'
    $index = [int]$indexText
    if ($index -lt 1 -or $index -gt @($settings.subscriptions).Count) {
        Write-WarnLine '序号无效。'
        return
    }
    $target = $settings.subscriptions[$index - 1]
    $target.enabled = -not [bool]$target.enabled
    Save-Settings -Settings $settings
    Write-Info ("订阅 [{0}] 已切换为：{1}" -f $target.name, $(if ($target.enabled) { '启用' } else { '停用' }))
}

function Remove-Subscription {
    $settings = Load-Settings
    Show-Subscriptions
    if (@($settings.subscriptions).Count -eq 0) {
        return
    }
    $indexText = Read-Host '输入要删除的序号'
    $index = [int]$indexText
    if ($index -lt 1 -or $index -gt @($settings.subscriptions).Count) {
        Write-WarnLine '序号无效。'
        return
    }
    $target = $settings.subscriptions[$index - 1]
    $settings.subscriptions = @($settings.subscriptions | Where-Object { $_.name -ne $target.name })
    Save-Settings -Settings $settings
    Write-Info ("订阅 [{0}] 已删除。" -f $target.name)
}

function Set-DefaultSubscriptionProxy {
    $settings = Load-Settings
    Write-Title '默认订阅拉取方式'
    Write-Host ("当前默认拉取代理：{0}" -f [string]$settings.app.subscriptionProxy)
    Write-Host '可填写 DIRECT / 自建节点 / 具体节点名。'
    $value = Read-Host '请输入新的默认拉取代理'
    $settings.app.subscriptionProxy = Normalize-SubscriptionProxyName -Value $value -Default 'DIRECT'
    Save-Settings -Settings $settings
    Write-Info ("默认订阅拉取代理已更新为：{0}" -f [string]$settings.app.subscriptionProxy)
}

function Edit-SubscriptionDownloadProxy {
    $settings = Load-Settings
    Show-Subscriptions
    if (@($settings.subscriptions).Count -eq 0) {
        return
    }
    $indexText = Read-Host '输入要修改拉取方式的序号'
    $index = [int]$indexText
    if ($index -lt 1 -or $index -gt @($settings.subscriptions).Count) {
        Write-WarnLine '序号无效。'
        return
    }
    $target = $settings.subscriptions[$index - 1]
    $currentProxy = Get-SubscriptionDownloadProxy -Subscription $target -Settings $settings
    Write-Host ("当前拉取代理：{0}" -f $currentProxy)
    Write-Host '可填写 DIRECT / 自建节点 / 具体节点名。'
    $value = Read-Host '请输入新的拉取代理'
    $target.downloadProxy = Normalize-SubscriptionProxyName -Value $value -Default ([string]$settings.app.subscriptionProxy)
    Save-Settings -Settings $settings
    Write-Info ("订阅 [{0}] 的拉取代理已更新为：{1}" -f $target.name, $target.downloadProxy)
}

function Get-ControllerBaseUrl {
    param([hashtable]$Settings)
    $controller = [string]$Settings.app.externalController
    $parts = $controller.Split(':', 2)
    $hostName = if ($parts.Count -gt 0) { $parts[0] } else { '127.0.0.1' }
    $port = if ($parts.Count -gt 1) { $parts[1] } else { '9090' }
    if ($hostName -in @('0.0.0.0', '::', '[::]')) {
        $hostName = '127.0.0.1'
    }
    return ('http://{0}:{1}' -f $hostName, $port)
}

function Get-ControllerHeaders {
    param([hashtable]$Settings)
    return @{ Authorization = "Bearer $([string]$Settings.app.secret)" }
}

function Reload-RunningConfig {
    param([hashtable]$Settings)
    $headers = Get-ControllerHeaders -Settings $Settings
    $body = @{
        path = (Convert-ToYamlPath $Script:ConfigPath)
        payload = ''
    } | ConvertTo-Json
    Invoke-RestMethod -Uri ("{0}/configs?force=true" -f (Get-ControllerBaseUrl -Settings $Settings)) -Headers $headers -Method Put -ContentType 'application/json' -Body $body -TimeoutSec 15 | Out-Null
}

function Refresh-SubscriptionProviders {
    Write-Title '立即刷新订阅'
    $settings = Load-Settings
    $definitions = @(
        Get-ProviderDefinitions -Settings $settings |
        Where-Object { $_.Type -eq 'http' }
    )
    if ($definitions.Count -eq 0) {
        Write-WarnLine '当前没有启用中的 HTTP 订阅。'
        return
    }

    Build-Config
    $running = Get-RunningProcess
    if (-not $running) {
        Write-WarnLine 'Mihomo 当前未运行。配置已更新，请启动或重启后再拉取订阅。'
        return
    }

    try {
        Reload-RunningConfig -Settings $settings
    } catch {
        throw ("配置热重载失败：{0}" -f $_.Exception.Message)
    }

    $headers = Get-ControllerHeaders -Settings $settings
    $baseUrl = Get-ControllerBaseUrl -Settings $settings
    $updated = 0
    foreach ($definition in $definitions) {
        try {
            Invoke-RestMethod -Uri ("{0}/providers/proxies/{1}" -f $baseUrl, [Uri]::EscapeDataString([string]$definition.Id)) -Headers $headers -Method Put -TimeoutSec 30 | Out-Null
            Write-Info ("已触发订阅更新：{0}（通过 {1}）" -f [string]$definition.DisplayName, [string]$definition.DownloadProxy)
            $updated++
        } catch {
            Write-WarnLine ("订阅 [{0}] 更新失败：{1}" -f [string]$definition.DisplayName, $_.Exception.Message)
        }
    }

    if ($updated -eq 0) {
        Write-WarnLine '没有任何订阅更新成功。必要时请重启 Mihomo 再试。'
        return
    }
    Write-Info ("已触发 {0} 个订阅更新请求。" -f $updated)
}

function Open-SettingsFile {
    $settingsFile = Get-SettingsFilePath
    Start-Process notepad.exe $settingsFile
    Write-Info $settingsFile
}

function Open-PersonalNodesFile {
    $personalNodesFile = Get-PersonalNodesFilePath
    Start-Process notepad.exe $personalNodesFile
    Write-Info $personalNodesFile
}

function Append-PersonalNodeBlock {
    Write-Title '追加自建节点 YAML'
    Write-Host '请输入完整的单个或多个节点 YAML 片段，结束时单独输入 EOF。'
    $lines = [System.Collections.Generic.List[string]]::new()
    while ($true) {
        $line = Read-Host
        if ($line -eq 'EOF') {
            break
        }
        $lines.Add($line)
    }

    if ($lines.Count -eq 0) {
        Write-WarnLine '没有输入任何内容。'
        return
    }

    $personalNodesFile = Get-PersonalNodesFilePath
    $current = Get-Content -LiteralPath $personalNodesFile -Raw
    if ($current -match 'proxies:\s*\[\s*\]') {
        $current = $current -replace 'proxies:\s*\[\s*\]', 'proxies:'
        Write-Utf8File -Path $personalNodesFile -Content $current.TrimEnd()
    }

    $indented = $lines | ForEach-Object {
        if ([string]::IsNullOrWhiteSpace($_)) { $_ } else { '  ' + $_ }
    }
    Add-Content -LiteralPath $personalNodesFile -Value ([Environment]::NewLine + ($indented -join [Environment]::NewLine)) -Encoding utf8
    Write-Info '已追加到 personal.nodes.yaml，请自行确认缩进和 YAML 合法性。'
}

function Toggle-TunSetting {
    $settings = Load-Settings
    $settings.app.tunEnabled = -not [bool]$settings.app.tunEnabled
    Save-Settings -Settings $settings
    Write-Info ("TUN 已切换为：{0}" -f $(if ($settings.app.tunEnabled) { '开启' } else { '关闭' }))
}

function Toggle-SystemProxyRecommendation {
    $settings = Load-Settings
    $settings.app.systemProxyEnabled = -not [bool]$settings.app.systemProxyEnabled
    Save-Settings -Settings $settings
    Write-Info ("系统代理建议标记已切换为：{0}" -f $(if ($settings.app.systemProxyEnabled) { '开启' } else { '关闭' }))
}

function Initialize-GitRepository {
    Write-Title '初始化 Git 仓库'
    if (Test-Path -LiteralPath (Join-Path $Script:RootDir '.git')) {
        Write-WarnLine '当前目录已经是 git 仓库。'
        return
    }
    git init -b main $Script:RootDir | Out-Null
    Write-Info '已初始化 git 仓库，分支 main。'
}

function Configure-RemoteAndPush {
    Write-Title '配置远端并推送'
    if (-not (Test-Path -LiteralPath (Join-Path $Script:RootDir '.git'))) {
        Write-WarnLine '当前还不是 git 仓库，请先初始化。'
        return
    }

    $remote = Read-Host '请输入 origin 远端 URL'
    if ([string]::IsNullOrWhiteSpace($remote)) {
        Write-WarnLine '远端 URL 不能为空。'
        return
    }
    $settings = Load-Settings
    $settings.git.remote = $remote
    Save-Settings -Settings $settings

    $existingRemote = git remote
    if ($existingRemote -contains 'origin') {
        git remote set-url origin $remote
    } else {
        git remote add origin $remote
    }

    $commitMessage = Read-Host '请输入提交信息（默认 chore: init mihomo toolkit）'
    if ([string]::IsNullOrWhiteSpace($commitMessage)) {
        $commitMessage = 'chore: init mihomo toolkit'
    }

    git add .
    git commit -m $commitMessage
    git push -u origin main
    Write-Info '已推送到远端 origin/main。'
}

function Show-SubscriptionMenu {
    while ($true) {
        Write-Title '订阅管理'
        Write-Host '1. 查看订阅'
        Write-Host '2. 新增订阅'
        Write-Host '3. 切换订阅启用状态'
        Write-Host '4. 删除订阅'
        Write-Host '5. 用记事本打开 settings.json'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        switch ($choice) {
            '1' { Show-Subscriptions }
            '2' { Add-Subscription }
            '3' { Toggle-Subscription }
            '4' { Remove-Subscription }
            '5' { Open-SettingsFile }
            '0' { return }
            default { Write-WarnLine '无效输入。' }
        }
    }
}

function Show-PersonalNodeMenu {
    while ($true) {
        Write-Title '自建节点管理'
        Write-Host '1. 用记事本打开 personal.nodes.yaml'
        Write-Host '2. 直接追加 YAML 节点片段'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        switch ($choice) {
            '1' { Open-PersonalNodesFile }
            '2' { Append-PersonalNodeBlock }
            '0' { return }
            default { Write-WarnLine '无效输入。' }
        }
    }
}

function Show-MainMenu {
    Initialize-Workspace
    while ($true) {
        Write-Title 'Mihomo Windows 管理菜单'
        Write-Host '1. 初始化工作区'
        Write-Host '2. 安装 / 更新 Web 面板'
        Write-Host '3. 管理订阅'
        Write-Host '4. 管理自建节点'
        Write-Host '5. 切换 TUN 开关'
        Write-Host '6. 切换系统代理建议标记'
        Write-Host '7. 生成配置'
        Write-Host '8. 检测配置'
        Write-Host '9. 启动 Mihomo'
        Write-Host '10. 停止 Mihomo'
        Write-Host '11. 重启 Mihomo'
        Write-Host '12. 打开 Web 面板'
        Write-Host '13. 查看状态'
        Write-Host '14. 启用 Windows 系统代理'
        Write-Host '15. 关闭 Windows 系统代理'
        Write-Host '16. 初始化 Git 仓库'
        Write-Host '17. 配置远端并推送'
        Write-Host '0. 退出'
        $choice = Read-Host '请选择'
        try {
            switch ($choice) {
                '1' { Initialize-Workspace }
                '2' { Install-WebUi }
                '3' { Show-SubscriptionMenu }
                '4' { Show-PersonalNodeMenu }
                '5' { Toggle-TunSetting }
                '6' { Toggle-SystemProxyRecommendation }
                '7' { Build-Config }
                '8' { Test-ConfigFile }
                '9' { Start-Mihomo }
                '10' { Stop-Mihomo }
                '11' { Restart-Mihomo }
                '12' { Open-Dashboard }
                '13' { Show-Status }
                '14' { Enable-SystemProxy }
                '15' { Disable-SystemProxy }
                '16' { Initialize-GitRepository }
                '17' { Configure-RemoteAndPush }
                '0' { return }
                default { Write-WarnLine '无效输入。' }
            }
        } catch {
            Write-ErrorLine $_.Exception.Message
        }
        Write-Host ''
        Read-Host '按回车继续'
    }
}

function Get-EffectiveStartMode {
    param([AllowNull()][string]$ModeOverride)
    if ($ModeOverride -in @('proxy', 'tun')) {
        return $ModeOverride
    }
    $settings = Load-Settings
    return [string]$settings.app.startMode
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Ensure-AdminForTun {
    param([string]$StartMode)
    if ($StartMode -eq 'tun' -and -not (Test-IsAdministrator)) {
        throw '当前选择的是 TUN 模式，但 PowerShell 不是管理员权限。请以管理员身份重开后再试，或改用代理模式启动。'
    }
}

function Get-SystemProxyState {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $item = Get-ItemProperty -Path $key
    $proxyEnableProperty = $item.PSObject.Properties['ProxyEnable']
    $proxyServerProperty = $item.PSObject.Properties['ProxyServer']
    $proxyOverrideProperty = $item.PSObject.Properties['ProxyOverride']
    return [pscustomobject]@{
        Enabled = ($null -ne $proxyEnableProperty -and [int]$proxyEnableProperty.Value -eq 1)
        Server = if ($null -ne $proxyServerProperty) { [string]$proxyServerProperty.Value } else { '' }
        Override = if ($null -ne $proxyOverrideProperty) { [string]$proxyOverrideProperty.Value } else { '' }
    }
}

function Enable-SystemProxyInternal {
    param([switch]$SkipConfirm)
    if (-not $SkipConfirm) {
        Write-Title '启用 Windows 系统代理'
        if (-not (Confirm-DangerousAction -Operation '修改当前用户系统代理' -Scope 'HKCU Internet Settings' -Risk '会立即影响浏览器和部分系统网络请求')) {
            Write-WarnLine '已取消系统代理变更。'
            return $false
        }
    }

    $settings = Load-Settings
    $proxyServer = '127.0.0.1:{0}' -f [int]$settings.app.mixedPort
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 1
    Set-ItemProperty -Path $key -Name ProxyServer -Value $proxyServer
    Set-ItemProperty -Path $key -Name ProxyOverride -Value '<local>;localhost;127.*;10.*;172.16.*;192.168.*'
    Invoke-InternetOptionRefresh
    Write-Info "系统代理已启用：$proxyServer"
    return $true
}

function Disable-SystemProxyInternal {
    param([switch]$SkipConfirm)
    if (-not $SkipConfirm) {
        Write-Title '关闭 Windows 系统代理'
        if (-not (Confirm-DangerousAction -Operation '关闭当前用户系统代理' -Scope 'HKCU Internet Settings' -Risk '依赖系统代理的软件会恢复直连')) {
            Write-WarnLine '已取消系统代理变更。'
            return $false
        }
    }

    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 0
    Invoke-InternetOptionRefresh
    Write-Info '系统代理已关闭。'
    return $true
}

function Toggle-SystemProxy {
    $state = Get-SystemProxyState
    $runtime = Load-RuntimeState
    if ($state.Enabled) {
        if (Disable-SystemProxyInternal) {
            $runtime.managedSystemProxy = $false
            Save-RuntimeState -State $runtime
        }
        return
    }

    if (Enable-SystemProxyInternal) {
        $runtime.managedSystemProxy = $true
        Save-RuntimeState -State $runtime
    }
}

function Set-DefaultStartMode {
    param([ValidateSet('proxy', 'tun')][string]$Mode)
    $settings = Load-Settings
    $settings.app.startMode = $Mode
    Save-Settings -Settings $settings
    Write-Info ("默认启动模式已切换为：{0}" -f $(if ($Mode -eq 'tun') { 'TUN' } else { '代理' }))
}

function Toggle-DefaultStartMode {
    $settings = Load-Settings
    $nextMode = if ([string]$settings.app.startMode -eq 'tun') { 'proxy' } else { 'tun' }
    Set-DefaultStartMode -Mode $nextMode
}

function Show-Help {
    Write-Title '帮助信息'
    Write-Host '日常使用：'
    Write-Host '  1. 先在“节点管理”里维护订阅或自建节点。'
    Write-Host '  2. 平时直接用“启动 Mihomo”，脚本会自动生成并检测配置。'
    Write-Host '  3. 需要全局接管时，去“高级维护”里用“临时 TUN 模式启动”。'
    Write-Host '  4. 停止时直接用“停止 Mihomo”，脚本会回收自己接管的系统代理。'
    Write-Host ''
    Write-Host '菜单说明：'
    Write-Host '  - 启动/停止/重启/状态：日常高频操作。'
    Write-Host '  - 切换默认启动模式：只改默认值，不会立刻重启。'
    Write-Host '  - 节点管理：维护订阅和自建节点，也可以立即刷新订阅。'
    Write-Host '  - 高级维护：低频操作，如临时模式启动、系统代理开关、面板更新、初始化。'
    Write-Host ''
    Write-Host '命令行动作：'
    Write-Host '  - pwsh -File scripts\mihomo-manager.ps1 -Action Start'
    Write-Host '  - pwsh -File scripts\mihomo-manager.ps1 -Action StartTun'
    Write-Host '  - pwsh -File scripts\mihomo-manager.ps1 -Action RefreshProviders'
    Write-Host '  - pwsh -File scripts\mihomo-manager.ps1 -Action Status'
    Write-Host '  - pwsh -File scripts\mihomo-manager.ps1 -Action Help'
    Write-Host ''
    Write-Host '提示：'
    Write-Host '  - TUN 模式需要管理员权限。'
    Write-Host '  - 默认密码是 123456。'
    Write-Host '  - 主配置会生成到 config\config.yaml。'
}

function Show-NodeManagementHelp {
    Write-Title '节点管理帮助'
    Write-Host '订阅：'
    Write-Host '  - 适合机场订阅 URL。'
    Write-Host '  - 可在列表里启用、停用、删除、切换拉取代理。'
    Write-Host '  - 修改后不用手动生成配置，启动或检测时会自动处理。'
    Write-Host '  - 如果 Mihomo 正在运行，可直接用“立即刷新订阅”触发更新。'
    Write-Host ''
    Write-Host '自建节点：'
    Write-Host '  - 文件位置：profiles\providers\personal.nodes.yaml'
    Write-Host '  - 这里只放 proxies 节点列表，不放 proxy-groups 和 rules。'
    Write-Host '  - 支持用记事本直接编辑，或追加 YAML 节点片段。'
}

function Show-AdvancedHelp {
    Write-Title '高级维护帮助'
    Write-Host '临时代理模式启动：'
    Write-Host '  - 只覆盖本次启动，不改默认模式。'
    Write-Host ''
    Write-Host '临时 TUN 模式启动：'
    Write-Host '  - 只覆盖本次启动，不改默认模式。'
    Write-Host '  - 需要管理员权限。'
    Write-Host ''
    Write-Host '切换 Windows 系统代理：'
    Write-Host '  - 用于应急手工开关。'
    Write-Host '  - 日常代理模式下通常不需要手动切。'
    Write-Host ''
    Write-Host '检测配置：'
    Write-Host '  - 会先使用当前设置重新生成配置，再做 mihomo 语法检测。'
    Write-Host ''
    Write-Host '安装 / 更新 Web 面板：'
    Write-Host '  - 下载 MetaCubeXD 到 ui\metacubexd。'
    Write-Host ''
    Write-Host '初始化工作区：'
    Write-Host '  - 首次使用时执行一次即可。'
}

function Show-Status {
    Write-Title '当前状态'
    $settings = Load-Settings
    $runtime = Load-RuntimeState
    $running = Get-RunningProcess
    $proxyState = Get-SystemProxyState

    if ($running) {
        Write-Info "运行状态：运行中，PID=$($running.Id)"
    } else {
        Write-WarnLine '运行状态：未启动'
    }

    Write-Host ("默认启动模式：{0}" -f $(if ([string]$settings.app.startMode -eq 'tun') { 'TUN' } else { '代理' }))
    Write-Host ("控制器：{0}" -f $settings.app.externalController)
    Write-Host ("密码：{0}" -f $settings.app.secret)
    Write-Host ("默认订阅拉取代理：{0}" -f [string]$settings.app.subscriptionProxy)
    Write-Host ("系统代理自动联动：{0}" -f $(if ([bool]$settings.app.systemProxyAuto) { '开启' } else { '关闭' }))
    Write-Host ("Windows 系统代理：{0}" -f $(if ($proxyState.Enabled) { '开启' } else { '关闭' }))
    if ($proxyState.Enabled) {
        Write-Host ("系统代理地址：{0}" -f $proxyState.Server)
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$runtime.lastStartMode)) {
        Write-Host ("最近启动模式：{0}" -f $(if ($runtime.lastStartMode -eq 'tun') { 'TUN' } else { '代理' }))
    }
    Write-Host ("订阅数量：{0}" -f (@($settings.subscriptions).Count))
    Write-Host ("个人节点文件：{0}" -f $Script:PersonalNodesPath)
    Write-Host ("Web 面板目录：{0}" -f $Script:UiDir)

    if (Test-Path -LiteralPath $Script:UiDir) {
        Write-Info 'Web 面板目录已存在。'
    } else {
        Write-WarnLine 'Web 面板尚未安装。'
    }

    if ($running) {
        try {
            $secret = [string]$settings.app.secret
            $headers = @{ Authorization = "Bearer $secret" }
            $versionInfo = Invoke-RestMethod -Uri ("http://{0}/version" -f [string]$settings.app.externalController) -Headers $headers -Method Get -TimeoutSec 5
            if ($versionInfo) {
                $versionText = if ($versionInfo.PSObject.Properties.Name -contains 'version') { $versionInfo.version } else { [string]$versionInfo }
                Write-Info ("控制器版本：{0}" -f $versionText)
            }
        } catch {
            Write-WarnLine '控制器 API 未响应，可能是面板未连通或程序刚启动。'
        }
    }
}

function Start-Mihomo {
    param([AllowNull()][string]$ModeOverride)

    Write-Title '启动 Mihomo'
    if (-not (Test-Path -LiteralPath $Script:BinaryPath)) {
        throw '未找到 mihomo 可执行文件。'
    }
    $running = Get-RunningProcess
    if ($running) {
        Write-WarnLine "Mihomo 已在运行，PID=$($running.Id)"
        return
    }

    $settings = Load-Settings
    $startMode = Get-EffectiveStartMode -ModeOverride $ModeOverride
    Ensure-Directory -Path $Script:DataDir
    Ensure-Directory -Path $Script:ProviderCacheDir
    Ensure-Directory -Path $Script:RuleProviderCacheDir
    Ensure-AdminForTun -StartMode $startMode

    $settings.app.startMode = $startMode
    $content = Build-ConfigContent -Settings $settings
    Write-Utf8File -Path $Script:ConfigPath -Content $content
    Test-ConfigFile

    $runtime = Load-RuntimeState
    $localProxyServer = '127.0.0.1:{0}' -f [int]$settings.app.mixedPort
    if ($startMode -eq 'tun') {
        $proxyState = Get-SystemProxyState
        if ($runtime.managedSystemProxy -or ($proxyState.Enabled -and $proxyState.Server -eq $localProxyServer)) {
            Disable-SystemProxyInternal -SkipConfirm | Out-Null
            $runtime.managedSystemProxy = $false
        }
    }

    $arguments = @('-f', $Script:ConfigPath, '-d', $Script:HomeDir)
    $process = Start-Process -FilePath $Script:BinaryPath -ArgumentList $arguments -WorkingDirectory $Script:RootDir -WindowStyle Hidden -RedirectStandardOutput $Script:StdoutLog -RedirectStandardError $Script:StderrLog -PassThru
    Set-Content -LiteralPath $Script:PidFile -Value $process.Id -Encoding utf8
    Start-Sleep -Seconds 2
    $alive = Get-Process -Id $process.Id -ErrorAction SilentlyContinue
    if (-not $alive) {
        Remove-Item -LiteralPath $Script:PidFile -Force -ErrorAction SilentlyContinue
        throw 'Mihomo 启动后立即退出，请检查 data\mihomo.stdout.log 与 data\mihomo.stderr.log。'
    }

    if ($startMode -eq 'proxy' -and [bool]$settings.app.systemProxyAuto) {
        Enable-SystemProxyInternal -SkipConfirm | Out-Null
        $runtime.managedSystemProxy = $true
    } else {
        $runtime.managedSystemProxy = $false
    }
    $runtime.lastStartMode = $startMode
    Save-RuntimeState -State $runtime

    Write-Info "Mihomo 已启动，PID=$($process.Id)"
    Write-Info ("启动模式：{0}" -f $(if ($startMode -eq 'tun') { 'TUN' } else { '代理' }))
    Write-Info '控制面板：http://127.0.0.1:9090/ui/'
}

function Stop-Mihomo {
    Write-Title '停止 Mihomo'
    $runtime = Load-RuntimeState
    $running = Get-RunningProcess
    if (-not $running) {
        Write-WarnLine 'Mihomo 当前未运行。'
        if (Test-Path -LiteralPath $Script:PidFile) {
            Remove-Item -LiteralPath $Script:PidFile -Force
        }
        if ($runtime.managedSystemProxy) {
            Disable-SystemProxyInternal -SkipConfirm | Out-Null
        }
        Remove-RuntimeState
        return
    }

    Stop-Process -Id $running.Id -Force
    Remove-Item -LiteralPath $Script:PidFile -Force -ErrorAction SilentlyContinue
    if ($runtime.managedSystemProxy) {
        Disable-SystemProxyInternal -SkipConfirm | Out-Null
    }
    Remove-RuntimeState
    Write-Info "已停止 Mihomo，PID=$($running.Id)"
}

function Restart-Mihomo {
    param([AllowNull()][string]$ModeOverride)
    Stop-Mihomo
    Start-Mihomo -ModeOverride $ModeOverride
}

function Show-NodeManagementMenu {
    while ($true) {
        Write-Title '节点管理'
        Write-Host '1. 管理订阅'
        Write-Host '2. 管理自建节点'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        switch ($choice) {
            '1' { Show-SubscriptionMenu }
            '2' { Show-PersonalNodeMenu }
            '0' { return }
            default { Write-WarnLine '无效输入。' }
        }
    }
}

function Show-AdvancedMenu {
    while ($true) {
        Write-Title '高级维护'
        Write-Host '1. 临时代理模式启动'
        Write-Host '2. 临时 TUN 模式启动'
        Write-Host '3. 切换 Windows 系统代理'
        Write-Host '4. 检测配置'
        Write-Host '5. 安装 / 更新 Web 面板'
        Write-Host '6. 初始化工作区'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        try {
            switch ($choice) {
                '1' { Start-Mihomo -ModeOverride 'proxy' }
                '2' { Start-Mihomo -ModeOverride 'tun' }
                '3' { Toggle-SystemProxy }
                '4' { Test-ConfigFile }
                '5' { Install-WebUi }
                '6' { Initialize-Workspace }
                '0' { return }
                default { Write-WarnLine '无效输入。' }
            }
        } catch {
            Write-ErrorLine $_.Exception.Message
        }
        Write-Host ''
        Read-Host '按回车继续'
    }
}

function Show-MainMenu {
    Initialize-Workspace
    while ($true) {
        $settings = Load-Settings
        $defaultModeLabel = if ([string]$settings.app.startMode -eq 'tun') { 'TUN' } else { '代理' }
        Write-Title 'Mihomo Windows 管理菜单'
        Write-Host '1. 启动 Mihomo'
        Write-Host '2. 停止 Mihomo'
        Write-Host '3. 重启 Mihomo'
        Write-Host '4. 打开 Web 面板'
        Write-Host '5. 查看状态'
        Write-Host ("6. 切换默认启动模式（当前：{0}）" -f $defaultModeLabel)
        Write-Host '7. 节点管理'
        Write-Host '8. 高级维护'
        Write-Host '0. 退出'
        $choice = Read-Host '请选择'
        try {
            switch ($choice) {
                '1' { Start-Mihomo }
                '2' { Stop-Mihomo }
                '3' { Restart-Mihomo }
                '4' { Open-Dashboard }
                '5' { Show-Status }
                '6' { Toggle-DefaultStartMode }
                '7' { Show-NodeManagementMenu }
                '8' { Show-AdvancedMenu }
                '0' { return }
                default { Write-WarnLine '无效输入。' }
            }
        } catch {
            Write-ErrorLine $_.Exception.Message
        }
        Write-Host ''
        Read-Host '按回车继续'
    }
}

function Show-SubscriptionMenu {
    while ($true) {
        Write-Title '订阅管理'
        Write-Host '1. 查看订阅'
        Write-Host '2. 新增订阅'
        Write-Host '3. 切换订阅启用状态'
        Write-Host '4. 删除订阅'
        Write-Host '5. 修改订阅拉取方式'
        Write-Host '6. 立即刷新订阅'
        Write-Host '7. 设置默认拉取代理'
        Write-Host '8. 用记事本打开 settings.json'
        Write-Host 'H. 帮助'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        switch ($choice) {
            '1' { Show-Subscriptions }
            '2' { Add-Subscription }
            '3' { Toggle-Subscription }
            '4' { Remove-Subscription }
            '5' { Edit-SubscriptionDownloadProxy }
            '6' { Refresh-SubscriptionProviders }
            '7' { Set-DefaultSubscriptionProxy }
            '8' { Open-SettingsFile }
            'H' { Show-NodeManagementHelp }
            'h' { Show-NodeManagementHelp }
            '0' { return }
            default { Write-WarnLine '无效输入。' }
        }
    }
}

function Show-PersonalNodeMenu {
    while ($true) {
        Write-Title '自建节点管理'
        Write-Host '1. 用记事本打开 personal.nodes.yaml'
        Write-Host '2. 直接追加 YAML 节点片段'
        Write-Host 'H. 帮助'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        switch ($choice) {
            '1' { Open-PersonalNodesFile }
            '2' { Append-PersonalNodeBlock }
            'H' { Show-NodeManagementHelp }
            'h' { Show-NodeManagementHelp }
            '0' { return }
            default { Write-WarnLine '无效输入。' }
        }
    }
}

function Show-NodeManagementMenu {
    while ($true) {
        Write-Title '节点管理'
        Write-Host '1. 管理订阅'
        Write-Host '2. 管理自建节点'
        Write-Host 'H. 帮助'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        switch ($choice) {
            '1' { Show-SubscriptionMenu }
            '2' { Show-PersonalNodeMenu }
            'H' { Show-NodeManagementHelp }
            'h' { Show-NodeManagementHelp }
            '0' { return }
            default { Write-WarnLine '无效输入。' }
        }
    }
}

function Show-AdvancedMenu {
    while ($true) {
        Write-Title '高级维护'
        Write-Host '1. 临时代理模式启动'
        Write-Host '2. 临时 TUN 模式启动'
        Write-Host '3. 切换 Windows 系统代理'
        Write-Host '4. 检测配置'
        Write-Host '5. 安装 / 更新 Web 面板'
        Write-Host '6. 初始化工作区'
        Write-Host 'H. 帮助'
        Write-Host '0. 返回上一级'
        $choice = Read-Host '请选择'
        try {
            switch ($choice) {
                '1' { Start-Mihomo -ModeOverride 'proxy' }
                '2' { Start-Mihomo -ModeOverride 'tun' }
                '3' { Toggle-SystemProxy }
                '4' { Test-ConfigFile }
                '5' { Install-WebUi }
                '6' { Initialize-Workspace }
                'H' { Show-AdvancedHelp }
                'h' { Show-AdvancedHelp }
                '0' { return }
                default { Write-WarnLine '无效输入。' }
            }
        } catch {
            Write-ErrorLine $_.Exception.Message
        }
        Write-Host ''
        Read-Host '按回车继续'
    }
}

function Show-MainMenu {
    Initialize-Workspace
    while ($true) {
        $settings = Load-Settings
        $defaultModeLabel = if ([string]$settings.app.startMode -eq 'tun') { 'TUN' } else { '代理' }
        Write-Title 'Mihomo Windows 管理菜单'
        Write-Host '1. 启动 Mihomo'
        Write-Host '2. 停止 Mihomo'
        Write-Host '3. 重启 Mihomo'
        Write-Host '4. 打开 Web 面板'
        Write-Host '5. 查看状态'
        Write-Host ("6. 切换默认启动模式（当前：{0}）" -f $defaultModeLabel)
        Write-Host '7. 节点管理'
        Write-Host '8. 高级维护'
        Write-Host 'H. 帮助'
        Write-Host '0. 退出'
        $choice = Read-Host '请选择'
        try {
            switch ($choice) {
                '1' { Start-Mihomo }
                '2' { Stop-Mihomo }
                '3' { Restart-Mihomo }
                '4' { Open-Dashboard }
                '5' { Show-Status }
                '6' { Toggle-DefaultStartMode }
                '7' { Show-NodeManagementMenu }
                '8' { Show-AdvancedMenu }
                'H' { Show-Help }
                'h' { Show-Help }
                '0' { return }
                default { Write-WarnLine '无效输入。' }
            }
        } catch {
            Write-ErrorLine $_.Exception.Message
        }
        Write-Host ''
        Read-Host '按回车继续'
    }
}

switch ($Action) {
    'Help' { Show-Help }
    'Init' { Initialize-Workspace }
    'Build' { Build-Config }
    'Test' { Test-ConfigFile }
    'Start' { Start-Mihomo }
    'StartProxy' { Start-Mihomo -ModeOverride 'proxy' }
    'StartTun' { Start-Mihomo -ModeOverride 'tun' }
    'Stop' { Stop-Mihomo }
    'Restart' { Restart-Mihomo }
    'Status' { Show-Status }
    'InstallUi' { Install-WebUi }
    'ToggleSystemProxy' { Toggle-SystemProxy }
    'SetModeProxy' { Set-DefaultStartMode -Mode 'proxy' }
    'SetModeTun' { Set-DefaultStartMode -Mode 'tun' }
    'RefreshProviders' { Refresh-SubscriptionProviders }
    default { Show-MainMenu }
}
