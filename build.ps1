<#
  build.ps1 - one build for everything: themes, store, docs, sitemap, dist.
    .\build.ps1              full build into .\dist
    .\build.ps1 -SkipDocs    skip the docmd build (faster local loop)
    .\build.ps1 -NoDist      regenerate outputs in place, do not assemble dist

  Requirements: bun (https://bun.sh), PowerShell 5.1+ (pwsh 7 on CI).
  dist\ is what GitHub Pages deploys; it is generated, never committed.
#>
[CmdletBinding()]
param(
    [switch]$SkipDocs,
    [switch]$NoDist
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$Site = 'https://kimtoo.net'
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
$utf8 = New-Object System.Text.UTF8Encoding($false)
$today = (Get-Date).ToUniversalTime().ToString('yyyy-MM-dd', $Inv)
$failed = @()

function Step([string]$Name, [scriptblock]$Body) {
    Write-Host ''
    Write-Host ("== {0}" -f $Name) -ForegroundColor Cyan
    $started = Get-Date
    try {
        & $Body
        $secs = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
        Write-Host ("   ok  {0}s" -f $secs) -ForegroundColor DarkGray
    } catch {
        $failed += $Name
        Write-Host ("   FAILED: {0}" -f $_.Exception.Message) -ForegroundColor Red
    }
}

function WriteFile([string]$Path, [string]$Text) {
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Text, $utf8)
}

function CopySiteItem([string]$Relative, [string]$Destination) {
    $src = Join-Path $Root $Relative
    if (-not (Test-Path -LiteralPath $src)) { return }
    $dst = Join-Path $Destination $Relative
    $parent = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
}

function Build-Sitemap {
    $urls = New-Object System.Collections.Generic.List[object]
    $urls.Add([pscustomobject]@{ Loc = "$Site/"; Priority = '1.0'; Freq = 'weekly' })

    foreach ($page in @(
            @{ Path = 'theme/index.html'; Url = "$Site/theme/"; Priority = '0.9'; Freq = 'monthly' },
            @{ Path = 'icons/index.html'; Url = "$Site/icons/"; Priority = '0.9'; Freq = 'monthly' },
            @{ Path = 'store/index.html'; Url = "$Site/store/"; Priority = '0.9'; Freq = 'weekly' },
            @{ Path = 'docs/index.html'; Url = "$Site/docs/"; Priority = '0.9'; Freq = 'weekly' },
            @{ Path = 'kimtools-ai.md'; Url = "$Site/kimtools-ai.md"; Priority = '0.6'; Freq = 'monthly' }
        )) {
        if (Test-Path -LiteralPath (Join-Path $Root $page.Path)) {
            $urls.Add([pscustomobject]@{ Loc = $page.Url; Priority = $page.Priority; Freq = $page.Freq })
        }
    }

    $seen = @{}
    foreach ($u in $urls) { $seen[$u.Loc] = $true }

    $docs = Get-ChildItem -LiteralPath (Join-Path $Root 'docs') -Recurse -File -Filter 'index.html' -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\_docmd-search\\' -and $_.FullName -notmatch '\\okf\\' } |
        Sort-Object FullName
    foreach ($f in $docs) {
        $rel = $f.FullName.Substring((Join-Path $Root 'docs').Length).TrimStart('\', '/')
        $rel = $rel -replace '\\', '/'
        $sub = $rel -replace '/?index\.html$', ''
        if ($sub -eq 'index.html') { $sub = '' }
        $url = if ($sub) { "$Site/docs/$sub/" } else { "$Site/docs/" }
        if ($seen.ContainsKey($url)) { continue }
        $seen[$url] = $true
        $urls.Add([pscustomobject]@{ Loc = $url; Priority = '0.7'; Freq = 'weekly' })
    }

    $products = Get-ChildItem -LiteralPath (Join-Path $Root 'store') -Directory -ErrorAction SilentlyContinue | Sort-Object Name
    foreach ($d in $products) {
        if (-not (Test-Path -LiteralPath (Join-Path $d.FullName 'index.html'))) { continue }
        $url = "$Site/store/$($d.Name)/"
        if ($seen.ContainsKey($url)) { continue }
        $seen[$url] = $true
        $urls.Add([pscustomobject]@{ Loc = $url; Priority = '0.8'; Freq = 'weekly' })
    }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$sb.AppendLine('<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">')
    foreach ($u in $urls) {
        [void]$sb.AppendLine('  <url>')
        [void]$sb.AppendLine(('    <loc>{0}</loc>' -f [System.Security.SecurityElement]::Escape($u.Loc)))
        [void]$sb.AppendLine(('    <lastmod>{0}</lastmod>' -f $today))
        [void]$sb.AppendLine(('    <changefreq>{0}</changefreq>' -f $u.Freq))
        [void]$sb.AppendLine(('    <priority>{0}</priority>' -f $u.Priority))
        [void]$sb.AppendLine('  </url>')
    }
    [void]$sb.AppendLine('</urlset>')
    WriteFile (Join-Path $Root 'sitemap.xml') $sb.ToString()
    Write-Host ("   {0} URLs -> sitemap.xml" -f $urls.Count) -ForegroundColor DarkGray
}

function Build-Robots {
    $text = @'
User-agent: *
Allow: /

# Generated docs search index
Disallow: /docs/_docmd-search/

Sitemap: https://kimtoo.net/sitemap.xml
'@
    WriteFile (Join-Path $Root 'robots.txt') ($text.TrimStart() + "`n")
    Write-Host '   robots.txt' -ForegroundColor DarkGray
}

function Repair-DocsUrls {
    # docmd emits canonical/sitemap/llms URLs without the /docs/ base; restore it.
    $slugs = 'ai-llm|components|controls|faq|getting-started|licensing|okf|requirements|templates|utilities|changelog'
    $docsRoot = Join-Path $Root 'docs'
    $html = Get-ChildItem -LiteralPath $docsRoot -Recurse -File -Filter '*.html'
    $count = 0
    foreach ($f in $html) {
        $t = [System.IO.File]::ReadAllText($f.FullName)
        $before = $t
        $t = $t -replace ('(rel="canonical" href="https://kimtoo\.net/)(' + $slugs + '/)'), '$1docs/$2'
        $t = $t -replace ('(property="og:url" content="https://kimtoo\.net/)(' + $slugs + '/)'), '$1docs/$2'
        $t = $t -replace '(rel="canonical" href="https://kimtoo\.net/)(")', '$1docs/$2'
        $t = $t -replace '(property="og:url" content="https://kimtoo\.net/)(")', '$1docs/$2'
        if ($t -ne $before) { [System.IO.File]::WriteAllText($f.FullName, $t, $utf8); $count++ }
    }

    $sm = Join-Path $docsRoot 'sitemap.xml'
    if (Test-Path -LiteralPath $sm) {
        $t = [System.IO.File]::ReadAllText($sm)
        $t = $t -replace '<loc>https://kimtoo\.net/(?!docs/)', '<loc>https://kimtoo.net/docs/'
        [System.IO.File]::WriteAllText($sm, $t, $utf8)
    }

    foreach ($name in 'llms.txt', 'llms-full.txt') {
        $p = Join-Path $docsRoot $name
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $t = [System.IO.File]::ReadAllText($p)
        $t = $t -replace ('https://kimtoo\.net/(' + $slugs + '/)'), 'https://kimtoo.net/docs/$1'
        $t = $t -replace 'https://kimtoo\.net/(?=\))', 'https://kimtoo.net/docs/'
        [System.IO.File]::WriteAllText($p, $t, $utf8)
    }
    Write-Host ("   {0} page(s) + sitemap + llms rewritten for /docs/" -f $count) -ForegroundColor DarkGray
}

function Publish-Llm {
    foreach ($name in 'llms.txt', 'llms-full.txt') {
        $src = Join-Path $Root "docs\$name"
        if (Test-Path -LiteralPath $src) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $Root $name) -Force
        }
    }

    # Put the site map in front of the docs index so an agent lands on the right page.
    $map = @'
# KimTools.WinForms

> KimTools is the design-first WinForms UI framework: designer-native controls,
> themes and icons that drop onto a form and render correctly in the Visual
> Studio designer, plus machine-readable context for AI assistants.

## Start here

- [Home](https://kimtoo.net/): what KimTools is, pricing and the AI workflow.
- [AI rules + prompt](https://kimtoo.net/kimtools-ai.md): the constraints that keep
  AI-generated WinForms code designer-compatible.
- [Full context](https://kimtoo.net/llms-full.txt): every docs page in one file.
- [Store](https://kimtoo.net/store/): products, templates and licenses.
- [KimTools WinForms](https://kimtoo.net/store/kimtools/): the framework itself.
- [Theme builder](https://kimtoo.net/theme/): preview all 18 presets, light and dark.
- [Icon browser](https://kimtoo.net/icons/): search the FontAwesome, Heroicons and Tabler packs.
- [Documentation](https://kimtoo.net/docs/): controls, components and utilities.

'@
    $p = Join-Path $Root 'llms.txt'
    $existing = [System.IO.File]::ReadAllText($p)
    $existing = $existing -replace '(?s)^# KimTools\.WinForms\r?\n\r?\n> Generated by docmd\r?\n\r?\n## Documentation Files\r?\n\r?\n', ''
    WriteFile $p ($map.TrimEnd() + "`r`n`r`n## Documentation Files`r`n`r`n" + $existing.TrimStart())
    Write-Host '   llms.txt + llms-full.txt -> site root (with site map)' -ForegroundColor DarkGray
}

function Invoke-Bun([string[]]$Arguments) {
    $cmd = Get-Command bunx -ErrorAction SilentlyContinue
    if (-not $cmd) { throw 'bunx not found. Install bun from https://bun.sh and reopen the terminal.' }
    $out = & bunx @Arguments 2>&1
    $code = $LASTEXITCODE
    $out | ForEach-Object { Write-Host ("   {0}" -f $_) -ForegroundColor DarkGray }
    if ($code -ne 0) { throw "bunx $($Arguments -join ' ') exited with $code" }
}

function Build-Dist {
    $dist = Join-Path $Root 'dist'
    if (Test-Path -LiteralPath $dist) { Remove-Item -LiteralPath $dist -Recurse -Force }
    New-Item -ItemType Directory -Path $dist -Force | Out-Null

    $files = @(
        'index.html', '404.html', 'CNAME', '.nojekyll', '.HTACCESS', 'favicon.ico',
        'llms.txt', 'llms-full.txt', 'kimtools-ai.md', 'robots.txt', 'sitemap.xml', 'docmd.config.json',
        'logo.webp', 'logo-640px.webp', 'logo-dark.png', 'logo-light.png'
    )
    foreach ($f in $files) { CopySiteItem $f $dist }

    foreach ($d in @('assets', 'images', 'docs', 'theme', 'icons', 'bunifu')) { CopySiteItem $d $dist }
    foreach ($d in @('browser', 'sdk', 'checkout', 'pricing', 'kimtools')) {
        if (Test-Path -LiteralPath (Join-Path $Root $d)) { CopySiteItem $d $dist }
    }

    # Store: only the generated index, catalog and product pages/screenshots.
    $storeDst = Join-Path $dist 'store'
    New-Item -ItemType Directory -Path $storeDst -Force | Out-Null
    foreach ($f in @('index.html', 'catalog.json')) {
        if (Test-Path -LiteralPath (Join-Path $Root "store\$f")) { Copy-Item -LiteralPath (Join-Path $Root "store\$f") -Destination $storeDst -Force }
    }
    $imgExt = @('.png', '.jpg', '.jpeg', '.webp', '.gif', '.svg', '.avif')
    foreach ($d in (Get-ChildItem -LiteralPath (Join-Path $Root 'store') -Directory -ErrorAction SilentlyContinue)) {
        $target = Join-Path $storeDst $d.Name
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        $page = Join-Path $d.FullName 'index.html'
        if (Test-Path -LiteralPath $page) { Copy-Item -LiteralPath $page -Destination $target -Force }
        Get-ChildItem -LiteralPath $d.FullName -File | Where-Object { $imgExt -contains $_.Extension.ToLowerInvariant() } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $target -Force }
    }
    Remove-Item -LiteralPath (Join-Path $dist 'theme\build-themes.ps1') -Force -ErrorAction SilentlyContinue

    $bytes = (Get-ChildItem -LiteralPath $dist -Recurse -File | Measure-Object -Property Length -Sum).Sum
    Write-Host ("   dist  {0:N1} MB" -f ($bytes / 1MB)) -ForegroundColor DarkGray
}

Step 'Theme presets' { & (Join-Path $Root 'theme\build-themes.ps1') }
Step 'Store pages' { & (Join-Path $Root 'store\store.ps1') }
if (-not $SkipDocs) {
    Step 'Documentation (docmd)' { Invoke-Bun @('docmd', 'build') }
    Step 'Docs URLs (/docs/)' { Repair-DocsUrls }
}
Step 'LLM context (site root)' { Publish-Llm }
Step 'robots.txt' { Build-Robots }
Step 'sitemap.xml' { Build-Sitemap }
if (-not $NoDist) {
    Step 'dist' { Build-Dist }
}

Write-Host ''
if ($failed.Count -gt 0) {
    Write-Host ("BUILD FAILED: {0}" -f ($failed -join ', ')) -ForegroundColor Red
    exit 1
}
Write-Host 'Build complete.' -ForegroundColor Green
