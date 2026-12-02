<#
Free Game of the Week checker
-----------------------------
Shows what's free on the Epic Games Store right now and what's coming next,
and saves a notes file for each game that's free now (with title ideas and a
ready-to-paste YouTube description) into the "Free Game Notes" folder.

Run it:   double-click "Free Game of the Week.cmd" in the project folder
Options:  -NoNotes        just show the list, don't write notes files
          -Country US     store region (changes prices/availability)
#>
param(
    [switch]$NoNotes,
    [string]$Country = 'US'
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$feedUrl     = "https://store-site-backend-static-ipv4.ak.epicgames.com/freeGamesPromotions?locale=en-US&country=$Country&allowCountries=$Country"
$freePageUrl = 'https://store.epicgames.com/en-US/free-games'
$notesDir    = Join-Path (Split-Path $PSScriptRoot -Parent) 'Free Game Notes'
$us          = [Globalization.CultureInfo]::GetCultureInfo('en-US')

# ---------- helpers ----------

function ConvertTo-LocalTime([string]$iso) {
    [DateTimeOffset]::Parse($iso, [Globalization.CultureInfo]::InvariantCulture).LocalDateTime
}

# Epic sends ISO dates ("2026-12-03T16:00:00.000Z"). Windows PowerShell 5.1 keeps them as text, but
# PowerShell 7 (the Linux deploy runner) turns them into [datetime], which [string] prints as
# "12/03/2026 16:00:00" with no time zone. Always hand on ISO UTC text so the site's countdown is right.
function ConvertTo-IsoUtc($v) {
    $fmt = "yyyy-MM-dd'T'HH:mm:ss.fff'Z'"
    $inv = [Globalization.CultureInfo]::InvariantCulture
    if ($v -is [DateTimeOffset]) { return $v.UtcDateTime.ToString($fmt, $inv) }
    if ($v -is [datetime]) {
        if ($v.Kind -eq [DateTimeKind]::Local) { $v = $v.ToUniversalTime() }
        elseif ($v.Kind -eq [DateTimeKind]::Unspecified) { $v = [datetime]::SpecifyKind($v, [DateTimeKind]::Utc) }
        return $v.ToString($fmt, $inv)
    }
    [string]$v
}

function Format-When([datetime]$d) { $d.ToString('ddd MMM d \a\t h:mm tt', $us) }

function Format-TimeLeft([datetime]$end) {
    $span = $end - (Get-Date)
    if ($span.TotalHours -lt 24) {
        $h = [Math]::Max(0, [int][Math]::Floor($span.TotalHours))
        if ($h -eq 1) { return '1 hour left' } else { return "$h hours left" }
    }
    $d = [int][Math]::Floor($span.TotalDays)
    $days = if ($d -eq 1) { '1 day' } else { "$d days" }
    if ($span.Hours -gt 0) { "$days $($span.Hours) hr left" } else { "$days left" }
}

function Get-StoreLink($e) {
    $m = @($e.offerMappings) + @($e.catalogNs.mappings) |
        Where-Object { $_ -and $_.pageType -eq 'productHome' -and $_.pageSlug } |
        Select-Object -First 1
    $slug = if ($m) { $m.pageSlug } elseif ($e.productSlug) { $e.productSlug -replace '/home$', '' } else { $null }
    if (-not $slug) { return $freePageUrl }   # e.g. holiday "Mystery Game" placeholders
    $section = if ($e.offerType -eq 'BUNDLE') { 'bundles' } else { 'p' }
    "https://store.epicgames.com/en-US/$section/$slug"
}

# Epic marks a 100%-off giveaway as discountPercentage 0 (you pay 0% of the price).
function Get-FreeWindows($offerGroups) {
    foreach ($g in @($offerGroups)) {
        foreach ($o in @($g.promotionalOffers)) {
            if ($o -and $o.discountSetting.discountPercentage -eq 0) {
                $s = ConvertTo-IsoUtc $o.startDate; $t = ConvertTo-IsoUtc $o.endDate
                [pscustomobject]@{
                    Start = ConvertTo-LocalTime $s; End = ConvertTo-LocalTime $t
                    StartUtc = $s; EndUtc = $t
                }
            }
        }
    }
}

function New-GameInfo($e, $window) {
    $cents = 0
    [void][int]::TryParse([string]$e.price.totalPrice.originalPrice, [ref]$cents)
    $wide  = $e.keyImages | Where-Object { $_.type -eq 'OfferImageWide' } | Select-Object -First 1
    if (-not $wide) { $wide = $e.keyImages | Select-Object -First 1 }
    $tall  = $e.keyImages | Where-Object { $_.type -eq 'OfferImageTall' } | Select-Object -First 1
    $label = switch ($e.offerType) {
        'ADD_ON' { 'add-on - needs the base game' }
        'DLC'    { 'DLC - needs the base game' }
        'BUNDLE' { 'bundle' }
        default  { $null }
    }
    if ($cents -eq 0) { $label = (@($label, 'always free-to-play') | Where-Object { $_ }) -join ', ' }
    [pscustomobject]@{
        Title       = $e.title
        NormalPrice = if ($cents -gt 0) { $e.price.totalPrice.fmtPrice.originalPrice } else { $null }
        Label       = $label
        Start       = $window.Start
        End         = $window.End
        StartUtc    = $window.StartUtc
        EndUtc      = $window.EndUtc
        Link        = Get-StoreLink $e
        About       = $e.description
        Image       = if ($wide) { $wide.url } else { $null }
        ImageTall   = if ($tall) { $tall.url } else { $null }
    }
}

function Write-Wrapped([string]$text, [string]$indent = '    ', [int]$width = 88) {
    if (-not $text) { return }
    $line = ''
    foreach ($word in ($text -split '\s+')) {
        if (($line.Length + $word.Length + 1) -gt $width -and $line) {
            Write-Host ($indent + $line) -ForegroundColor Gray
            $line = $word
        } else {
            $line = ($line + ' ' + $word).Trim()
        }
    }
    if ($line) { Write-Host ($indent + $line) -ForegroundColor Gray }
}

function Write-Game($g, [switch]$Upcoming) {
    $name = $g.Title
    if ($g.NormalPrice) { $name += "  (normally $($g.NormalPrice))" }
    Write-Host ''
    Write-Host "  $name" -ForegroundColor White
    if ($g.Label) { Write-Host "    [$($g.Label)]" -ForegroundColor DarkYellow }
    if ($Upcoming) {
        Write-Host "    Free from:  $(Format-When $g.Start)  until $(Format-When $g.End)" -ForegroundColor Cyan
    } else {
        Write-Host "    Free until: $(Format-When $g.End)  ($(Format-TimeLeft $g.End))" -ForegroundColor Green
    }
    Write-Host "    Link:       $($g.Link)"
    if ($g.About -and $g.About -ne $g.Title) { Write-Wrapped $g.About }
}

function Save-Notes($g) {
    $safeTitle = ($g.Title -replace '[\\/:*?"<>|]', '').Trim()
    $path = Join-Path $notesDir ("{0} {1}.md" -f $g.Start.ToString('yyyy-MM-dd'), $safeTitle)
    if (Test-Path -LiteralPath $path) { return "  (notes already exist) $path" }

    $endDay  = $g.End.ToString('dddd', $us)
    $endDate = $g.End.ToString('dddd, MMMM d', $us)
    $titleIdeas = @("- We Tried This Week's FREE Epic Game: $($g.Title)")
    if ($g.NormalPrice) { $titleIdeas += "- This $($g.NormalPrice) Game Is FREE Until $endDay" }
    $titleIdeas += "- $($g.Title) is FREE right now... so we played it"

    $lines = @(
        "# $($g.Title)"
        ''
        "- **Free on Epic:** $(Format-When $g.Start) to $(Format-When $g.End)"
        "- **Normally:** $(if ($g.NormalPrice) { $g.NormalPrice } else { 'free-to-play' })"
        "- **Store page:** $($g.Link)"
        "- **Key art:** $($g.Image)"
        ''
        '## About'
        $g.About
        ''
        '## Video title ideas'
        $titleIdeas
        ''
        '## YouTube description (paste and edit)'
        '```'
        "$($g.Title) is FREE on the Epic Games Store until $endDate! [What happened this episode]"
        ''
        "Grab it free before it's gone: $($g.Link)"
        '```'
        ''
        '## Recording notes'
        '- Who played:'
        '- Funniest moments:'
        '- Shorts ideas:'
        ''
    )
    if (-not (Test-Path -LiteralPath $notesDir)) { New-Item -ItemType Directory -Path $notesDir | Out-Null }
    [IO.File]::WriteAllText($path, ($lines -join "`r`n"), (New-Object Text.UTF8Encoding($false)))
    "  (saved notes) $path"
}

# ---------- main ----------

try {
    $feed = Invoke-RestMethod -Uri $feedUrl -TimeoutSec 30
} catch {
    Write-Host ''
    Write-Host "Couldn't reach the Epic Games Store: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Check your internet connection, or look manually: $freePageUrl"
    exit 1
}

$now        = Get-Date
$freeNow    = @()
$comingNext = @()
foreach ($e in @($feed.data.Catalog.searchStore.elements)) {
    if (-not $e.promotions) { continue }
    foreach ($w in Get-FreeWindows $e.promotions.promotionalOffers) {
        if ($w.Start -le $now -and $now -lt $w.End) { $freeNow += New-GameInfo $e $w }
    }
    foreach ($w in Get-FreeWindows $e.promotions.upcomingPromotionalOffers) {
        if ($w.End -gt $now) { $comingNext += New-GameInfo $e $w }
    }
}

Write-Host ''
Write-Host '  ===============================================' -ForegroundColor Magenta
Write-Host '     FREE GAME OF THE WEEK  -  Epic Games Store' -ForegroundColor Magenta
Write-Host '  ===============================================' -ForegroundColor Magenta
Write-Host "  Checked $($now.ToString('dddd, MMMM d \a\t h:mm tt', $us))" -ForegroundColor DarkGray

Write-Host ''
Write-Host '  FREE NOW' -ForegroundColor Green
Write-Host '  --------' -ForegroundColor Green
if ($freeNow.Count -eq 0) { Write-Host '  Nothing free right now.' -ForegroundColor DarkGray }
foreach ($g in ($freeNow | Sort-Object End)) { Write-Game $g }

Write-Host ''
Write-Host ''
Write-Host '  COMING NEXT' -ForegroundColor Cyan
Write-Host '  -----------' -ForegroundColor Cyan
if ($comingNext.Count -eq 0) { Write-Host "  Not announced yet - check $freePageUrl" -ForegroundColor DarkGray }
foreach ($g in ($comingNext | Sort-Object Start)) { Write-Game $g -Upcoming }

# Notes only for real giveaways (games that normally cost money).
$giveaways = @($freeNow | Where-Object { $_.NormalPrice } | Sort-Object End)
if (-not $NoNotes -and $giveaways.Count -gt 0) {
    Write-Host ''
    Write-Host ''
    Write-Host '  NOTES' -ForegroundColor Yellow
    Write-Host '  -----' -ForegroundColor Yellow
    foreach ($g in $giveaways) { Write-Host (Save-Notes $g) -ForegroundColor DarkGray }
}

# Data for the website (site\data\games.js) - the pages read this file.
function ConvertTo-SiteGame($g) {
    [pscustomobject][ordered]@{
        title = $g.Title; normalPrice = $g.NormalPrice; startUtc = $g.StartUtc; endUtc = $g.EndUtc
        link = $g.Link; about = $g.About; image = $g.Image; imageTall = $g.ImageTall
    }
}
$siteDataDir = Join-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'site') 'data'   # works on Windows and on the Linux deploy runner
if (-not (Test-Path -LiteralPath $siteDataDir)) { New-Item -ItemType Directory -Path $siteDataDir -Force | Out-Null }
$siteNow  = @($giveaways | ForEach-Object { ConvertTo-SiteGame $_ })
$siteNext = @($comingNext | Sort-Object Start | ForEach-Object { ConvertTo-SiteGame $_ })
$json = '{' +
    '"generatedUtc":' + (ConvertTo-Json ((Get-Date).ToUniversalTime().ToString('o'))) + ',' +
    '"freeNow":['    + (($siteNow  | ForEach-Object { ConvertTo-Json $_ -Compress }) -join ',') + '],' +
    '"comingNext":[' + (($siteNext | ForEach-Object { ConvertTo-Json $_ -Compress }) -join ',') + ']}'
$js = "// Generated by tools/FreeGameOfTheWeek.ps1 - re-run the checker to refresh.`r`nwindow.FCG_DATA = $json;`r`n"
[IO.File]::WriteAllText((Join-Path $siteDataDir 'games.js'), $js, (New-Object Text.UTF8Encoding($false)))
Write-Host ''
Write-Host "  Website data updated: site\data\games.js" -ForegroundColor DarkGray
Write-Host ''
