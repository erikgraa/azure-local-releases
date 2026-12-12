#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
  . (Join-Path $PSScriptRoot '../scripts/Get-AzureLocalRelease.ps1')

  function New-Row {
    param ([String]$Build, [String]$Date, [String]$Successor, [Switch]$Legacy, [String]$History = '')
    $train = if ($Legacy) { '' } else { '<td>2611</td>' }
    $reference = if ($Successor) { '<br>Superseded by: {0}' -f $Successor } else { '' }
    '<tr>{0}<td><strong>{1}</strong><br>Availability date: {2}{3}{4}</td><td>26100.34029</td><td><a href="security-update/security-update">Security</a></td><td><a href="whats-new">News</a></td><td><a href="known-issues">Issues</a></td></tr>' -f $train, $Build, $Date, $reference, $History
  }

  $script:supported = '<h3 id="supported-versions-of-azure-local">Supported versions of Azure Local</h3>'
  $script:unsupported = '<h3 id="unsupported-versions-of-azure-local">Unsupported versions of Azure Local</h3>'
}

Describe 'Get-AzureLocalRelease source layouts' {
  BeforeEach {
    Mock Invoke-RestMethod {
      if ([String]$Uri -like '*release-information*') { return $script:html }
      ''
    }
    $script:rows = @(
      (New-Row '12.2611.1004.12' '2026-12-10')
      (New-Row '12.2611.1004.10' '2026-12-02' '12.2611.1004.12')
      (New-Row '12.2611.1004.9' '2026-11-20' '12.2611.1004.10')
    )
    $script:html = $supported + ($rows -join '') + $unsupported + (New-Row '12.2604.1003.1006' '2026-05-28')
  }

  It 'reconstructs the December chain in either row order without phantom releases or inferred deadlines' {
    foreach ($reverse in $false, $true) {
      if ($reverse) { [Array]::Reverse($rows) }
      $script:html = $supported + ($rows -join '')
      $releases = @(Get-AzureLocalRelease -SkipFeatures)
      $releases.Count | Should -Be 1
      $releases[0].version | Should -Be '12.2611.1004.12'
      $releases[0].availabilityDate | Should -Be '2026-12-10'
      $releases[0].firstAvailabilityDate | Should -Be '2026-11-20'
      $releases[0].supersedes.version | Should -Be @('12.2611.1004.10', '12.2611.1004.9')
      $releases[0].endOfSupportDate | Should -BeNullOrEmpty
      $releases[0].supported | Should -BeTrue
    }
  }

  It 'uses table classifications at the N-6 boundary rather than elapsed days or patch availability' {
    $script:html += $supported + (New-Row '12.2605.1003.1003' '2026-05-28')
    $releases = @(Get-AzureLocalRelease -SkipFeatures)
    ($releases | Where-Object releaseTrain -eq '2605').supported | Should -BeTrue
    ($releases | Where-Object releaseTrain -eq '2604').supported | Should -BeFalse
    $filtered = @(Get-AzureLocalRelease -SkipFeatures -SupportedReleases -OutputType Version)
    $filtered.Count | Should -Be 2
    $filtered[0].version | Should -BeOfType ([Version])
    $filtered.releaseTrain | Should -Not -Contain '2604'
  }

  It 'builds the split-row chain against the previously published November identity without a UID collision' {
    $build = Join-Path $PSScriptRoot '../scripts/Build-Site.ps1'
    $site = Join-Path $TestDrive 'site'
    $legacy = Join-Path $TestDrive 'legacy.json'
    $source = Join-Path $TestDrive 'source.json'
    $script:html = $supported +
      '<p>New deployments of this software use the <strong>12.2611.1004.10</strong> build.</p>' +
      (New-Row '12.2611.1004.10' '2026-12-02' -Legacy -History '<br>Supersedes: 12.2611.1004.9<br>Availability date: 2026-11-20')
    $old = @(Get-AzureLocalRelease -SkipFeatures)
    $old[0].endOfSupportDate = '2027-05-19'
    ConvertTo-Json -InputObject $old -Depth 10 | Set-Content $source
    & $build -SourceJsonPath $source -OutputPath $site -LegacyJsonPath $legacy -MinimumReleaseCount 1 6>$null
    $before = Get-Content (Join-Path $site 'data/releases.json') -Raw | ConvertFrom-Json
    $before.releases[0].calendarUid | Should -Be 'azure-local-12.2611.1004-2026-11-20-12.2611.1004.9-eos@releases.azurelocal.graa.dev'

    $script:html = $supported + ($rows -join '') +
      '<p>New deployments of this software use the <strong>12.2611.1004.12</strong> build.</p>'
    ConvertTo-Json -InputObject @(Get-AzureLocalRelease -SkipFeatures) -Depth 10 | Set-Content $source
    { & $build -SourceJsonPath $source -OutputPath $site -LegacyJsonPath $legacy -MinimumReleaseCount 1 6>$null } | Should -Not -Throw
    $after = Get-Content (Join-Path $site 'data/releases.json') -Raw | ConvertFrom-Json
    $after.releases.Count | Should -Be 1
    $after.releases[0].version | Should -Be '12.2611.1004.12'
    $after.releases[0].calendarUid | Should -Be $before.releases[0].calendarUid
    $after.calendarCancellations[0].calendarUid | Should -Be $before.releases[0].calendarUid
  }

  It 'keeps inline histories and the exact deployment recommendation without duplicating a superseded lifecycle' {
    $script:html = $supported +
      (New-Row '12.2610.1004.57' '2026-12-02') +
      (New-Row '12.2610.1004.50' '2026-11-02' '12.2610.1004.57') +
      (New-Row '12.2610.1004.41' '2026-10-22' '12.2610.1004.50') +
      '<p>New deployments of this software use the <strong>12.2610.1004.50</strong> build.</p>' +
      (New-Row '12.2610.1004.50' '2026-11-02' -Legacy -History '<br>Supersedes: 12.2610.1004.41<br>Availability date: 2026-10-22') +
      $unsupported +
      (New-Row '11.2504.1001.21' '2026-04-14' -Legacy -History '<br>Supersedes 11.2504.1001.19<br>Availability date: 2025-04-21')
    $releases = @(Get-AzureLocalRelease -SkipFeatures)
    $releases.Count | Should -Be 2
    ($releases | Where-Object version -eq '12.2610.1004.57').supersedes.version | Should -Be @('12.2610.1004.50', '12.2610.1004.41')
    ($releases.supersedes | Where-Object newDeployments).version | Should -Be '12.2610.1004.50'
    ($releases | Where-Object version -eq '11.2504.1001.21').firstAvailabilityDate | Should -Be '2025-04-21'
  }

  It 'fails safely on <Name>' -ForEach @(
    @{ Name = 'a missing successor'; Extra = { New-Row '12.2611.1004.8' '2026-11-19' '12.2611.1004.99' }; Error = '*Missing superseding build*' }
    @{ Name = 'a cycle'; Extra = { New-Row '12.2611.1004.12' '2026-12-10' '12.2611.1004.9' }; Error = '*Cyclic supersession*' }
    @{ Name = 'conflicting successors'; Extra = { New-Row '12.2611.1004.9' '2026-11-20' '12.2611.1004.12' }; Error = '*Conflicting supersession*' }
    @{ Name = 'conflicting support classifications'; Extra = { $unsupported + (New-Row '12.2611.1004.12' '2026-12-10') }; Error = '*Conflicting support classifications*' }
  ) {
    $script:html = $supported + ($rows -join '') + (& $Extra)
    { Get-AzureLocalRelease -SkipFeatures } | Should -Throw $Error
  }

  It 'fails if support headings disappear instead of silently marking releases unsupported' {
    $script:html = $rows -join ''
    { Get-AzureLocalRelease -SkipFeatures } | Should -Throw '*No supported/unsupported table classification*'
  }
}
