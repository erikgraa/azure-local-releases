#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

# Offline tests for scripts/Build-Site.ps1 and scripts/Test-SiteOutput.ps1. The committed releases array is used as input.
# Run with: Invoke-Pester ./tests

BeforeAll {
  # The tests must not write to the step outputs of the workflow that runs them
  $script:savedGithubOutput = $env:GITHUB_OUTPUT
  Remove-Item -Path Env:\GITHUB_OUTPUT -ErrorAction SilentlyContinue

  $script:repo = Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '..')
  $script:build = Join-Path -Path $repo -ChildPath 'scripts/Build-Site.ps1'
  $script:validate = Join-Path -Path $repo -ChildPath 'scripts/Test-SiteOutput.ps1'
  $script:fixture = Join-Path -Path $repo -ChildPath 'json/azure-local-releases.json'

  function New-Sandbox {
    $root = Join-Path -Path $TestDrive -ChildPath ([Guid]::NewGuid().ToString('N'))
    $null = New-Item -Path (Join-Path $root 'site') -ItemType Directory -Force
    $null = New-Item -Path (Join-Path $root 'json') -ItemType Directory -Force

    [PSCustomObject]@{
      Root = $root
      Site = (Join-Path $root 'site')
      Legacy = (Join-Path $root 'json/azure-local-releases.json')
    }
  }

  function Invoke-Build {
    param ($Sandbox, [String]$Source)

    if (-not $Source) { $Source = Write-Source $Sandbox (Get-Releases) }
    & $build -OutputPath $Sandbox.Site -LegacyJsonPath $Sandbox.Legacy -SiteUrl 'https://example.test/' -SourceJsonPath $Source 6>$null
  }

  function Write-Source {
    param ($Sandbox, $Releases, [String]$Name = 'source.json')

    $path = Join-Path -Path $Sandbox.Root -ChildPath $Name
    [System.IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject @($Releases) -Depth 8))
    $path
  }

  function Get-Releases {
    @(Get-Content -Path $fixture -Raw | ConvertFrom-Json -Depth 10 | ForEach-Object {
      foreach ($p in 'availabilityDate', 'firstAvailabilityDate') { $_.$p = ([DateTime]$_.$p).ToString('yyyy-MM-dd') }
      # Keep legacy dated-calendar coverage after the daily fixture migrates to nullable N-6 deadlines.
      $_.endOfSupportDate = ([DateTime]$_.firstAvailabilityDate).AddDays(180).ToString('yyyy-MM-dd')
      $_
    })
  }

  function Get-FileState {
    param ($Sandbox)

    $state = @{}

    foreach ($file in Get-ChildItem -Path $Sandbox.Root -Recurse -File | Where-Object { $_.Name -notlike 'source*.json' }) {
      $state[$file.FullName.Substring($Sandbox.Root.Length)] = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash
    }

    $state
  }

  function Get-CalendarEvents {
    param ($Sandbox, [String]$Name = 'calendar.ics')

    $text = [System.IO.File]::ReadAllText((Join-Path $Sandbox.Site $Name)) -replace "\r\n[ \t]", ''
    $events = @{}
    foreach ($event in [regex]::Matches($text, '(?s)BEGIN:VEVENT\r\n(.+?)END:VEVENT')) {
      $version = [regex]::Match($event.Value, 'Latest build: ([\d.]+) ').Groups[1].Value
      $events[$version] = [PSCustomObject]@{
        Uid = [regex]::Match($event.Value, '(?m)^UID:(.+)\r$').Groups[1].Value
        Date = [regex]::Match($event.Value, '(?m)^DTSTART;VALUE=DATE:(.+)\r$').Groups[1].Value
      }
    }
    $events
  }

  function Update-Build {
    param ($Release)

    $Release.supersedes = @([PSCustomObject]@{
      version = $Release.version
      availabilityDate = $Release.availabilityDate
    }) + @($Release.supersedes)
    $parts = $Release.version -split '\.'
    $parts[-1] = [String]([Int]$parts[-1] + 1)
    $Release.version = $parts -join '.'
    $Release.release = $parts[1..3] -join '.'
    $Release.availabilityDate = ([DateTime]$Release.availabilityDate).AddDays(1).ToString('yyyy-MM-dd')
  }

  function Copy-Published {
    $sandbox = New-Sandbox
    Invoke-Build $sandbox
    $sandbox
  }

  function Get-CollisionReleases {
    # Reproduce the overlapping 2610 histories independently of the daily-updated fixture.
    $releases = Get-Releases
    foreach ($case in @(
      @{ Version = '98.2610.1004.54'; First = '2026-08-18'; Earlier = @('98.2610.1004.50', '98.2610.1004.41', '98.2608.1003.9', '98.2608.1003.8') }
      @{ Version = '98.2610.1004.50'; First = '2026-10-22'; Earlier = @('98.2610.1004.41') }
      @{ Version = '98.2608.1003.9'; First = '2026-08-18'; Earlier = @('98.2608.1003.8') }
    )) {
      $release = Get-Releases | Select-Object -First 1
      $parts = $case.Version -split '\.'
      $release.version = $case.Version
      $release.release = $parts[1..3] -join '.'
      $release.releaseTrain = $parts[1]
      $release.releaseShortened = $parts[1..2] -join '.'
      $release.firstAvailabilityDate = $case.First
      $release.availabilityDate = '2026-11-14'
      $release.endOfSupportDate = ([DateTime]$case.First).AddDays(180).ToString('yyyy-MM-dd')
      $release.newDeployments = $false
      $release.supersedes = @($case.Earlier | ForEach-Object {
        [PSCustomObject]@{ version = $_; availabilityDate = $case.First }
      })
      $releases += $release
    }
    $releases
  }
}

Describe 'Build-Site.ps1' {
  Context 'with valid input' {
    BeforeAll {
      $script:good = New-Sandbox
      Invoke-Build -Sandbox $good
    }

    It 'writes all outputs' {
      foreach ($file in 'data/releases.json', 'feed.xml', 'feed.json', 'calendar.ics', 'calendar-reminders.ics') {
        (Join-Path $good.Site $file) | Should -Exist
        (Get-Item (Join-Path $good.Site $file)).Length | Should -BeGreaterThan 0
      }

      $good.Legacy | Should -Exist
    }

    It 'passes validation' {
      { & $validate -SitePath $good.Site -LegacyJsonPath $good.Legacy 6>$null } | Should -Not -Throw
    }

    It 'leaves no temporary files behind' {
      Get-ChildItem -Path $good.Root -Recurse -Filter '*.tmp' | Should -BeNullOrEmpty
    }

    It 'writes nothing when the data did not change' {
      $before = Get-FileState $good
      Invoke-Build -Sandbox $good
      $after = Get-FileState $good

      ($after.Keys | Sort-Object) -join '|' | Should -Be (($before.Keys | Sort-Object) -join '|')

      foreach ($key in $before.Keys) { $after[$key] | Should -Be $before[$key] }
    }

    It 'writes a calendar with one all-day event per release and CRLF line endings' {
      $ics = [System.IO.File]::ReadAllText((Join-Path $good.Site 'calendar.ics'))

      ([regex]::Matches($ics, 'BEGIN:VEVENT')).Count | Should -Be (Get-Releases).Count
      $ics | Should -Match '^BEGIN:VCALENDAR\r\nVERSION:2\.0\r\n'
      $ics | Should -Match 'END:VCALENDAR\r\n$'
      $ics | Should -Not -Match '(?<!\r)\n'
      $ics | Should -Match 'DTSTART;VALUE=DATE:\d{8}\r\nDTEND;VALUE=DATE:\d{8}'
      $ics | Should -Not -Match 'VALARM'
    }

    It 'adds reminders only to the reminders calendar' {
      $ics = [System.IO.File]::ReadAllText((Join-Path $good.Site 'calendar-reminders.ics'))

      ([regex]::Matches($ics, 'BEGIN:VALARM')).Count | Should -Be ((Get-Releases).Count * 2)
    }

    It 'keeps UIDs stable when a later build supersedes a release' {
      $before = Get-CalendarEvents $good

      $releases = Get-Releases
      $newest = $releases | Sort-Object { [DateTime]$_.availabilityDate } | Select-Object -Last 1
      $previous = $newest.version
      Update-Build $newest

      $sandbox = New-Sandbox
      Invoke-Build -Sandbox $sandbox -Source (Write-Source $sandbox $releases)
      $after = Get-CalendarEvents $sandbox

      $after[$newest.version].Uid | Should -Be $before[$previous].Uid
      ($after.Values.Uid | Sort-Object) | Should -Be ($before.Values.Uid | Sort-Object)
      @($after.Values.Uid | Select-Object -Unique).Count | Should -Be $releases.Count
    }

    It 'preserves every published UID on migration and then writes nothing for unchanged input' {
      $sandbox = Copy-Published
      $before = Get-CalendarEvents $sandbox
      Invoke-Build $sandbox
      foreach ($name in 'calendar.ics', 'calendar-reminders.ics') {
        $migrated = Get-CalendarEvents $sandbox $name
        foreach ($version in $before.Keys) { $migrated[$version].Uid | Should -Be $before[$version].Uid }
      }
      $legacy = Get-Content $sandbox.Legacy -Raw | ConvertFrom-Json
      @($legacy | Where-Object { $_.PSObject.Properties['calendarUid'] }).Count | Should -Be 0
      $state = Get-FileState $sandbox
      Invoke-Build $sandbox
      $afterState = Get-FileState $sandbox
      foreach ($key in $state.Keys) { $afterState[$key] | Should -Be $state[$key] }
    }

    It 'preserves distinct support periods when colliding builds are superseded in either input order' {
      $releases = Get-CollisionReleases
      $sandbox = New-Sandbox
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $before = Get-CalendarEvents $sandbox
      $updates = @{}
      foreach ($release in $releases | Where-Object version -like '98.2610.*') {
        $old = $release.version
        Update-Build $release
        $updates[$old] = $release.version
      }
      $updates.Count | Should -Be 2
      [Array]::Reverse($releases)
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $data = Get-Content (Join-Path $sandbox.Site 'data/releases.json') -Raw | ConvertFrom-Json
      foreach ($name in 'calendar.ics', 'calendar-reminders.ics') {
        $after = Get-CalendarEvents $sandbox $name
        foreach ($old in $before.Keys) {
          $version = if ($updates.ContainsKey($old)) { $updates[$old] } else { $old }
          $after[$version].Uid | Should -Be $before[$old].Uid
          $after[$version].Date | Should -Be $before[$old].Date
          ($data.releases | Where-Object version -eq $version).calendarUid | Should -Be $after[$version].Uid
        }
        @($after.Values.Uid | Select-Object -Unique).Count | Should -Be $releases.Count
      }

      [Array]::Reverse($releases)
      $fresh = New-Sandbox
      Invoke-Build $fresh (Write-Source $fresh $releases)
      $after = Get-CalendarEvents $fresh
      foreach ($old in $updates.Keys) { $after[$updates[$old]].Uid | Should -Be $before[$old].Uid }
    }

    It 'carries a published identity across a train change without merging overlapping histories' {
      $releases = Get-CollisionReleases
      $sandbox = New-Sandbox
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $before = Get-CalendarEvents $sandbox
      $release = $releases | Where-Object version -eq '98.2610.1004.54'
      Update-Build $release
      $release.version = '98.2611.1005.1'
      $release.release = '2611.1005.1'
      $release.releaseShortened = '2611.1005'
      $release.releaseTrain = '2611'
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $after = Get-CalendarEvents $sandbox
      $after[$release.version].Uid | Should -Be $before['98.2610.1004.54'].Uid
      $after['98.2610.1004.50'].Uid | Should -Be $before['98.2610.1004.50'].Uid
      $after['98.2608.1003.9'].Uid | Should -Be $before['98.2608.1003.9'].Uid
    }

    It 'keeps fresh IDs stable under input and history ordering and new same-day release collisions' {
      $releases = Get-CollisionReleases
      $published = New-Sandbox
      Invoke-Build $published (Write-Source $published $releases)
      $before = Get-CalendarEvents $published
      $new = Get-CollisionReleases | Where-Object version -eq '98.2608.1003.9'
      $new.version = '98.2608.1003.99'
      $new.release = '2608.1003.99'
      $new.supersedes = @()
      $releases += $new
      [Array]::Reverse($releases)
      foreach ($release in $releases) { [Array]::Reverse($release.supersedes) }
      $sandbox = New-Sandbox
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $after = Get-CalendarEvents $sandbox
      foreach ($version in $before.Keys) { $after[$version].Uid | Should -Be $before[$version].Uid }
      @($after.Values.Uid | Select-Object -Unique).Count | Should -Be $releases.Count

      Invoke-Build $published (Write-Source $published $releases)
      $after = Get-CalendarEvents $published
      foreach ($version in $before.Keys) { $after[$version].Uid | Should -Be $before[$version].Uid }
      $after[$new.version].Uid | Should -Not -Be $after['98.2608.1003.9'].Uid
    }

    It 'updates the existing event when a superseding build corrects its support period and history' {
      $releases = Get-CollisionReleases
      $sandbox = New-Sandbox
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $before = Get-CalendarEvents $sandbox
      $release = $releases | Where-Object version -eq '98.2610.1004.54'
      Update-Build $release
      $release.firstAvailabilityDate = '2026-09-11'
      $release.endOfSupportDate = ([DateTime]$release.firstAvailabilityDate).AddDays(180).ToString('yyyy-MM-dd')
      $release.supersedes = @($release.supersedes | Where-Object version -notlike '98.2608.*') +
        @([PSCustomObject]@{ version = '98.2609.1003.7'; availabilityDate = '2026-09-11' })
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      foreach ($name in 'calendar.ics', 'calendar-reminders.ics') {
        $after = Get-CalendarEvents $sandbox $name
        $after[$release.version].Uid | Should -Be $before['98.2610.1004.54'].Uid
        $after[$release.version].Date | Should -Be '20270310'
        $after['98.2610.1004.50'].Uid | Should -Be $before['98.2610.1004.50'].Uid
      }
    }

    It 'rejects competing claims to one published event without writing outputs' {
      $releases = Get-CollisionReleases
      $sandbox = New-Sandbox
      Invoke-Build $sandbox (Write-Source $sandbox $releases)
      $before = Get-FileState $sandbox
      $release = $releases | Where-Object version -eq '98.2610.1004.54'
      Update-Build $release
      $other = Get-CollisionReleases | Where-Object version -eq '98.2610.1004.54'
      Update-Build $other
      Update-Build $other
      $releases += $other
      { Invoke-Build $sandbox (Write-Source $sandbox $releases) } | Should -Throw '*Ambiguous calendar identity*'
      $after = Get-FileState $sandbox
      foreach ($key in $before.Keys) { $after[$key] | Should -Be $before[$key] }
    }

    It 'folds long lines at 75 octets and escapes text' {
      $releases = Get-Releases
      $releases[0].osBuild = 'build; with, special \ chars and a very long text that needs folding ' + ('å' * 60)

      $sandbox = New-Sandbox
      Invoke-Build -Sandbox $sandbox -Source (Write-Source $sandbox $releases)
      $ics = [System.IO.File]::ReadAllText((Join-Path $sandbox.Site 'calendar.ics'))

      foreach ($line in ($ics -split "`r`n")) {
        [System.Text.Encoding]::UTF8.GetByteCount($line) | Should -BeLessOrEqual 75
      }

      ($ics -replace "`r`n ", '') | Should -Match 'build\\; with\\, special \\\\ chars'
    }
  }

  Context 'when the input is bad, nothing is overwritten' {
    BeforeAll {
      $script:sandbox = New-Sandbox
      Invoke-Build -Sandbox $sandbox
      $script:baseline = Get-FileState $sandbox
    }

    It '<name>' -ForEach @(
      @{ Name = 'rejects an empty result'; Make = { @() }; Expect = 'No releases' }
      @{ Name = 'rejects too few releases'; Make = { Get-Releases | Select-Object -First 5 }; Expect = 'Only 5 releases' }
      @{ Name = 'rejects a big drop compared with the published data'; Make = { Get-Releases | Select-Object -First 30 }; Expect = 'more than 10% fewer' }
      @{ Name = 'rejects releases without required fields'; Make = { $r = Get-Releases; $r[3].osBuild = $null; $r }; Expect = 'osBuild is missing' }
      @{ Name = 'rejects unparseable dates'; Make = { $r = Get-Releases; $r[2].endOfSupportDate = 'soon'; $r }; Expect = 'invalid version or date' }
      @{ Name = 'rejects an end of support date that is not 180 days out'; Make = { $r = Get-Releases; $r[2].endOfSupportDate = '2030-01-01'; $r }; Expect = '180 days' }
      @{ Name = 'rejects data where nothing is supported'; Make = { $r = Get-Releases; $r | ForEach-Object { $_.supported = $false }; $r }; Expect = 'No supported releases' }
      @{ Name = 'rejects data older than what is published'; Make = { Get-Releases | Where-Object { $_.firstAvailabilityDate -lt '2026-09-01' } | Select-Object -First 38 }; Expect = 'older than the newest published' }
    ) {
      $source = Write-Source $sandbox (& $Make) 'source-bad.json'

      { Invoke-Build -Sandbox $sandbox -Source $source } | Should -Throw -ExpectedMessage "*$Expect*"

      $after = Get-FileState $sandbox

      ($after.Keys | Sort-Object) -join '|' | Should -Be (($baseline.Keys | Sort-Object) -join '|')

      foreach ($key in $baseline.Keys) { $after[$key] | Should -Be $baseline[$key] -Because "$key must not change" }
    }

    It 'rejects a source that is not JSON' {
      $source = Join-Path $sandbox.Root 'source-garbage.json'
      [System.IO.File]::WriteAllText($source, '<html>Service unavailable</html>')

      { Invoke-Build -Sandbox $sandbox -Source $source } | Should -Throw

      $after = Get-FileState $sandbox
      foreach ($key in $baseline.Keys) { $after[$key] | Should -Be $baseline[$key] }
    }

    It 'rejects a missing source' {
      { Invoke-Build -Sandbox $sandbox -Source (Join-Path $sandbox.Root 'does-not-exist.json') } | Should -Throw
    }

    It 'does not create files on a first run that fails' {
      $fresh = New-Sandbox

      { Invoke-Build -Sandbox $fresh -Source (Write-Source $fresh @()) } | Should -Throw

      Get-ChildItem -Path $fresh.Root -Recurse -File | Where-Object { $_.Name -notlike 'source*.json' } | Should -BeNullOrEmpty
    }

    It 'reports the reason as the step output "error"' {
      $output = Join-Path $sandbox.Root 'github-output.txt'
      $env:GITHUB_OUTPUT = $output

      try {
        { Invoke-Build -Sandbox $sandbox -Source (Write-Source $sandbox @() 'source-bad.json') } | Should -Throw
      }
      finally {
        Remove-Item Env:\GITHUB_OUTPUT
      }

      $text = Get-Content -Path $output -Raw
      $text | Should -Match 'changed=false'
      $text | Should -Match 'error=No releases'
    }
  }
}

Describe 'Release-window support and calendar migration' {
  It 'retires an absorbed legacy row without stealing its surviving successor identity on the next update' {
    $sandbox = New-Sandbox
    $releases = Get-CollisionReleases
    Invoke-Build $sandbox (Write-Source $sandbox $releases)
    $before = Get-CalendarEvents $sandbox
    $releases = @($releases | Where-Object version -ne '98.2610.1004.50')
    foreach ($release in $releases) { $release.endOfSupportDate = $null }
    $successor = $releases | Where-Object version -eq '98.2610.1004.54'
    $successor.firstAvailabilityDate = '2026-10-22'
    $successor.supersedes = @($successor.supersedes | Where-Object version -notlike '98.2608.*')
    Invoke-Build $sandbox (Write-Source $sandbox $releases)
    Update-Build $successor
    Invoke-Build $sandbox (Write-Source $sandbox $releases)
    $data = Get-Content (Join-Path $sandbox.Site 'data/releases.json') -Raw | ConvertFrom-Json
    ($data.releases | Where-Object version -eq $successor.version).calendarUid | Should -Be $before['98.2610.1004.54'].Uid
    $data.calendarCancellations.calendarUid | Should -Contain $before['98.2610.1004.50'].Uid
    ([DateTime]($data.calendarCancellations | Where-Object calendarUid -eq $before['98.2610.1004.50'].Uid).endOfSupportDate).ToString('yyyyMMdd') | Should -Be $before['98.2610.1004.50'].Date
  }

  It 'preserves published identities while cancelling estimates and reminders, including after a superseding build' {
    $sandbox = Copy-Published
    $before = Get-CalendarEvents $sandbox
    $releases = Get-Releases
    $newest = $releases | Sort-Object { [DateTime]$_.availabilityDate } | Select-Object -Last 1
    $previousVersion = $newest.version
    Update-Build $newest
    foreach ($release in $releases) { $release.endOfSupportDate = $null }
    $source = Write-Source $sandbox $releases
    Invoke-Build $sandbox $source
    $data = Get-Content (Join-Path $sandbox.Site 'data/releases.json') -Raw | ConvertFrom-Json
    $data.supportPolicy.type | Should -Be 'release-window'
    $data.supportPolicy.releasesBehind | Should -Be 6
    $data.supportPolicy.PSObject.Properties.Name | Should -Not -Contain 'days'
    @($data.releases | Where-Object { $null -ne $_.endOfSupportDate }).Count | Should -Be 0
    @($data.trains | Where-Object { $null -ne $_.endOfSupportDate }).Count | Should -Be 0
    foreach ($version in $before.Keys) {
      $current = if ($version -eq $previousVersion) { $newest.version } else { $version }
      ($data.releases | Where-Object version -eq $current).calendarUid | Should -Be $before[$version].Uid
    }
    foreach ($name in 'calendar.ics', 'calendar-reminders.ics') {
      $text = [IO.File]::ReadAllText((Join-Path $sandbox.Site $name)) -replace "\r\n[ \t]", ''
      $text | Should -Not -Match 'BEGIN:VALARM|STATUS:CONFIRMED'
      ([regex]::Matches($text, 'STATUS:CANCELLED')).Count | Should -Be $before.Count
      foreach ($event in [regex]::Matches($text, '(?s)BEGIN:VEVENT.+?END:VEVENT')) {
        $uid = [regex]::Match($event.Value, '(?m)^UID:(.+)\r$').Groups[1].Value
        $date = [regex]::Match($event.Value, 'DTSTART;VALUE=DATE:(\d+)').Groups[1].Value
        ($before.Values | Where-Object Uid -eq $uid).Date | Should -Be $date
        $event.Value | Should -Match 'SEQUENCE:1'
      }
    }
    (Get-Content (Join-Path $sandbox.Site 'feed.json') -Raw) | Should -Match 'Exact end of support date is not published'
    $state = Get-FileState $sandbox
    Invoke-Build $sandbox $source
    $after = Get-FileState $sandbox
    foreach ($key in $state.Keys) { $after[$key] | Should -Be $state[$key] }

    # A later changed build must carry the cancellation tombstones forward, too.
    Update-Build $newest
    Invoke-Build $sandbox (Write-Source $sandbox $releases)
    $later = Get-Content (Join-Path $sandbox.Site 'data/releases.json') -Raw | ConvertFrom-Json
    ($later.calendarCancellations | ConvertTo-Json) | Should -Be ($data.calendarCancellations | ConvertTo-Json)
  }

  It 'allows empty calendars for a fresh release-window site and rejects invented dates or events' {
    $sandbox = New-Sandbox
    $releases = Get-Releases
    foreach ($release in $releases) { $release.endOfSupportDate = $null }
    Invoke-Build $sandbox (Write-Source $sandbox $releases)
    $text = Get-Content (Join-Path $sandbox.Site 'calendar.ics') -Raw
    $text | Should -Match 'BEGIN:VCALENDAR'
    $text | Should -Not -Match 'BEGIN:VEVENT|VALARM'
    { & $validate -SitePath $sandbox.Site -LegacyJsonPath $sandbox.Legacy 6>$null } | Should -Not -Throw
    $path = Join-Path $sandbox.Site 'data/releases.json'
    $data = Get-Content $path -Raw | ConvertFrom-Json
    $data.releases[0].endOfSupportDate = '2027-05-19'
    [IO.File]::WriteAllText($path, ($data | ConvertTo-Json -Depth 10))
    { & $validate -SitePath $sandbox.Site -LegacyJsonPath $sandbox.Legacy 6>$null } | Should -Throw '*must be null*'
  }

  It 'rejects a cancellation that is accidentally confirmed or retains reminders' {
    $sandbox = Copy-Published
    $releases = Get-Releases
    foreach ($release in $releases) { $release.endOfSupportDate = $null }
    Invoke-Build $sandbox (Write-Source $sandbox $releases)
    $path = Join-Path $sandbox.Site 'calendar-reminders.ics'
    $text = [IO.File]::ReadAllText($path).Replace('STATUS:CANCELLED', 'STATUS:CONFIRMED')
    [IO.File]::WriteAllText($path, $text)
    { & $validate -SitePath $sandbox.Site -LegacyJsonPath $sandbox.Legacy 6>$null } | Should -Throw '*must be cancelled*'
  }
}

Describe 'Test-SiteOutput.ps1' {
  BeforeAll {
    $script:valid = New-Sandbox
    Invoke-Build -Sandbox $valid

    function Copy-Valid {
      $copy = New-Sandbox
      Copy-Item -Path (Join-Path $valid.Site '*') -Destination $copy.Site -Recurse
      Copy-Item -Path $valid.Legacy -Destination $copy.Legacy
      $copy
    }
  }

  It '<name>' -ForEach @(
    @{ Name = 'rejects an empty data file'; File = 'data/releases.json'; Content = ''; Expect = 'empty' }
    @{ Name = 'rejects data without releases'; File = 'data/releases.json'; Content = '{"generatedAt":"2026-10-31T06:00:00Z","source":"x","releases":[],"trains":[],"newDeployments":[]}'; Expect = 'Only 0 releases' }
    @{ Name = 'rejects a feed that is not well formed'; File = 'feed.xml'; Content = '<rss><channel><item>'; Expect = 'not well formed' }
    @{ Name = 'rejects an empty JSON Feed'; File = 'feed.json'; Content = '{"version":"https://jsonfeed.org/version/1.1","items":[]}'; Expect = 'no items' }
    @{ Name = 'rejects an empty calendar'; File = 'calendar.ics'; Content = ''; Expect = 'calendar.ics is missing or empty' }
    @{ Name = 'rejects a calendar without events'; File = 'calendar.ics'; Content = "BEGIN:VCALENDAR`r`nVERSION:2.0`r`nPRODID:-//x//EN`r`nEND:VCALENDAR`r`n"; Expect = 'has no events' }
    @{ Name = 'rejects a truncated calendar'; File = 'calendar.ics'; Content = 'BEGIN:VCALENDAR'; Expect = 'BEGIN:VCALENDAR/END:VCALENDAR' }
  ) {
    $copy = Copy-Valid
    [System.IO.File]::WriteAllText((Join-Path $copy.Site $File), $Content)

    { & $validate -SitePath $copy.Site -LegacyJsonPath $copy.Legacy 6>$null } | Should -Throw -ExpectedMessage "*$Expect*"
  }

  It 'rejects a calendar with LF line endings' {
    $copy = Copy-Valid
    $path = Join-Path $copy.Site 'calendar.ics'
    [System.IO.File]::WriteAllText($path, ([System.IO.File]::ReadAllText($path) -replace "`r`n", "`n"))

    { & $validate -SitePath $copy.Site -LegacyJsonPath $copy.Legacy 6>$null } | Should -Throw '*CRLF*'
  }

  It 'rejects a calendar whose dates do not match the data' {
    $copy = Copy-Valid
    $path = Join-Path $copy.Site 'calendar.ics'
    $ics = [System.IO.File]::ReadAllText($path)
    [System.IO.File]::WriteAllText($path, ([regex]'DTSTART;VALUE=DATE:\d{8}').Replace($ics, 'DTSTART;VALUE=DATE:20300101', 1))

    { & $validate -SitePath $copy.Site -LegacyJsonPath $copy.Legacy 6>$null } | Should -Throw '*do not match*'
  }

  It 'rejects a missing legacy JSON file' {
    { & $validate -SitePath $valid.Site -LegacyJsonPath (Join-Path $TestDrive 'nope.json') 6>$null } | Should -Throw '*legacy JSON*'
  }

  It 'rejects calendar identities assigned to the wrong support dates' {
    $copy = Copy-Valid
    $path = Join-Path $copy.Site 'data/releases.json'
    $data = Get-Content $path -Raw | ConvertFrom-Json
    $uid = $data.releases[0].calendarUid
    $data.releases[0].calendarUid = $data.releases[-1].calendarUid
    $data.releases[-1].calendarUid = $uid
    [System.IO.File]::WriteAllText($path, ($data | ConvertTo-Json -Depth 10))
    { & $validate -SitePath $copy.Site -LegacyJsonPath $copy.Legacy 6>$null } | Should -Throw '*UID and date do not match*'
  }

  It 'rejects duplicate persisted calendar identities' {
    $copy = Copy-Valid
    $path = Join-Path $copy.Site 'data/releases.json'
    $data = Get-Content $path -Raw | ConvertFrom-Json
    $data.releases[0].calendarUid = $data.releases[-1].calendarUid
    [System.IO.File]::WriteAllText($path, ($data | ConvertTo-Json -Depth 10))
    { & $validate -SitePath $copy.Site -LegacyJsonPath $copy.Legacy 6>$null } | Should -Throw '*duplicate calendarUid*'
  }

  It 'reports stale data with -FreshnessOnly' {
    $output = Join-Path $TestDrive 'freshness-output.txt'
    $env:GITHUB_OUTPUT = $output

    try {
      & $validate -SitePath $valid.Site -FreshnessOnly -MaxAgeDays 60 3>$null 6>$null
      & $validate -SitePath $valid.Site -FreshnessOnly -MaxAgeDays 60 -Now ([DateTime]::UtcNow.AddDays(90)) 3>$null 6>$null
    }
    finally {
      Remove-Item Env:\GITHUB_OUTPUT
    }

    $lines = Get-Content -Path $output
    ($lines | Where-Object { $_ -like 'stale=*' }) | Should -Be @('stale=false', 'stale=true')
  }
}

Describe 'Version' {
  It 'VERSION is a semantic version and the site footer shows and links to it' {
    $version = (Get-Content -Path (Join-Path $repo 'VERSION') -Raw).Trim()
    $version | Should -Match '^\d+\.\d+\.\d+$'

    $html = Get-Content -Path (Join-Path $repo 'site/index.html') -Raw
    $html | Should -Match ('<a class="version" id="version" href="https://github\.com/erikgraa/azure-local-releases/releases/tag/v{0}"[^>]*>v{0}</a>' -f [Regex]::Escape($version))
  }
}

AfterAll {
  if ($script:savedGithubOutput) { $env:GITHUB_OUTPUT = $script:savedGithubOutput }
}
