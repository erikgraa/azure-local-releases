<#PSScriptInfo
  .VERSION 2.0
  .GUID 082911ff-1d75-4cbc-9391-ab093db0aaab
  .AUTHOR erikgraa
#>

<#

  .DESCRIPTION
  Script to enumerate Azure Local releases, including when each release reaches end of support.

#>

function ConvertTo-AzureLocalFeatureHighlight {
  [CmdletBinding()]
  param (
    [Parameter(Mandatory=$true)]
    [String]$Html,

    [Parameter(Mandatory=$false)]
    [Int]$Maximum = 5
  )

  # Boilerplate entries that appear in nearly every release and are not features
  $skipPattern = '^(OS( version)? changes|\.NET|PowerShell updates|Azure Migrate|Documentation updates|Archival of)'

  $clean = {
    param ($Text)

    $Text = [System.Net.WebUtility]::HtmlDecode([Regex]::Replace($Text, '<[^>]+>', ' '))
    [Regex]::Replace($Text, '\s+', ' ').Trim()
  }

  # <li><p><strong>Title</strong>: description</p> [<ul><li>first sub item</li>]
  $itemPattern = '(?s)<li>\s*<p>\s*<strong>(.*?)</strong>\s*:?\s*(.*?)</p>(?:\s*<ul>\s*<li>(.*?)</li>)?'

  $seen = @{}

  foreach ($_item in [Regex]::Matches($Html, $itemPattern)) {
    $title = (& $clean $_item.Groups[1].Value).TrimEnd(':').Trim()

    if ($title -eq '' -or $title -match $skipPattern -or $seen.ContainsKey($title)) {
      continue
    }

    $seen[$title] = $true

    $preview = $title -match '\(preview\)'
    $title = ([Regex]::Replace($title, '\s*\(preview\)', '', 'IgnoreCase')).Trim()

    $summary = & $clean $_item.Groups[2].Value

    # Link sentences add nothing outside of the documentation
    $summary = ([Regex]::Replace($summary, '\s*(For more (information|details)|To learn more|Learn more)\b.*$', '')).Trim()

    if ($summary -eq '' -and $_item.Groups[3].Success) {
      $summary = ([Regex]::Replace((& $clean $_item.Groups[3].Value), '\s*(For more (information|details)|To learn more|Learn more)\b.*$', '')).Trim()
    }

    if ($summary.Length -gt 220) {
      $summary = ($summary.Substring(0, 220) -replace '\s+\S*$', '').TrimEnd(' ', ',', ';', ':') + '…'
    }

    [Ordered]@{
      'title' = $title
      'summary' = $summary
      'preview' = $preview
    }

    if ($seen.Count -ge $Maximum) {
      break
    }
  }
}

function Get-AzureLocalRelease {
  [CmdletBinding()]
  param (
    [Parameter(Mandatory=$false)]
    [ValidateNotNullOrEmpty()]
    [System.Uri]$Uri = 'https://learn.microsoft.com/en-us/azure/azure-local/release-information-23h2',

    [Parameter(Mandatory=$false)]
    [Switch]$SupportedReleases,

    # Skip retrieving feature highlights from the "What's new" documentation
    [Parameter(Mandatory=$false)]
    [Switch]$SkipFeatures,
    [Parameter(Mandatory=$false)]
    [ValidateSet('String', 'Version')]
    [String]$OutputType = 'String'
  )

  begin {}

  process {
    $baseUrl = $Uri.ToString().Substring(0, $Uri.ToString().Length - $Uri.ToString().Split('/')[-1].Length)

    $documentation = [String](Invoke-RestMethod -Uri $Uri)

    # Solution update ZIPs for limited connectivity scenarios. These are optional enrichment, so failures are not fatal.
    $solutionUpdateHash = @{}

    try {
      $solutionUpdateUri = 'https://raw.githubusercontent.com/MicrosoftDocs/azure-stack-docs/refs/heads/main/azure-local/update/import-discover-updates-offline-23h2.md'
      $solutionUpdatePattern = '\[(\d+\.\d+\.\d+\.\d+)\]\((https://[^)\s]+\.zip)\).*?\|\s*([0-9A-Fa-f]{64})\s*\|'

      foreach ($_match in [Regex]::Matches([String](Invoke-RestMethod -Uri $solutionUpdateUri), $solutionUpdatePattern)) {
        $solutionUpdateHash[$_match.Groups[1].Value] = [Ordered]@{
          'uri' = $_match.Groups[2].Value
          'fileHash' = $_match.Groups[3].Value.ToUpper()
        }
      }
    }
    catch {
      Write-Warning ('Solution update information could not be retrieved: {0}' -f $_)
    }

    # Feature highlights per release train from the "What's new" article. Optional enrichment, so failures are not fatal.
    $featuresByTrain = @{}

    if (-not $SkipFeatures) {
      try {
        $whatsNew = [String](Invoke-RestMethod -Uri ('{0}whats-new' -f $baseUrl))

        foreach ($_section in [Regex]::Matches($whatsNew, '(?s)<h2 id="features-and-improvements-in-(\d+)">(.*?)(?=<h2 |$)')) {
          $featuresByTrain[$_section.Groups[1].Value] = @(ConvertTo-AzureLocalFeatureHighlight -Html $_section.Groups[2].Value)
        }
      }
      catch {
        Write-Warning ('Feature highlights could not be retrieved: {0}' -f $_)
      }
    }

    # Both layouts are still published: inline "Supersedes" histories and separate "Superseded by" rows.
    $rowPattern = '(?s)<h[23]\b[^>]*>.*?</h[23]>|<tr>\s*<td>.*?</tr>'
    $buildPattern = '(\d+\.\d+\.\d+\.\d+)[^0-9]*?Availability date:\s*(\d{4}-\d{2}-\d{2})'

    # "New deployments of this software use the <strong>12.2610.1004.41</strong> build."
    $newDeploymentVersions = @([Regex]::Matches($documentation, 'New deployments[^<]*?use the\s*<strong>(\d+\.\d+\.\d+\.\d+)</strong>') | ForEach-Object { $_.Groups[1].Value })

    $versions = @{}
    $successors = @{}
    $standalone = @{}
    $supportStatus = $null

    foreach ($_row in [Regex]::Matches($documentation, $rowPattern)) {
      if ($_row.Value -match '^<h') {
        $heading = ($_row.Value -replace '<[^>]+>', '').Trim()
        $supportStatus = switch -Regex ($heading) {
          '^Supported versions of Azure Local$' { $true; break }
          '^Unsupported versions of Azure Local$' { $false; break }
          default { $null }
        }
        continue
      }

      $cells = @([Regex]::Matches($_row.Value, '(?s)<td>(.*?)</td>') | ForEach-Object { $_.Groups[1].Value })
      $offset = if ($cells.Count -eq 6) { 1 } else { 0 }
      if ($cells.Count -lt 5 -or $cells[$offset + 1].Trim() -notmatch '^\d+\.\d+$') { continue }
      $cell = [System.Net.WebUtility]::HtmlDecode(($cells[$offset] -replace '<[^>]+>', ' '))

      $builds = @([Regex]::Matches($cell, $buildPattern) | ForEach-Object {
        [PSCustomObject]@{
          'version' = $_.Groups[1].Value
          'availabilityDate' = $_.Groups[2].Value
        }
      })

      if ($builds.Count -eq 0) {
        Write-Warning ('Skipping table row without version and availability date: {0}' -f $cell.Trim())
        continue
      }

      $latestBuild = $builds[0]
      if ($null -eq $supportStatus) {
        throw ('No supported/unsupported table classification for {0}' -f $latestBuild.version)
      }

      if ($cell -match 'Superseded by:\s*(\d+\.\d+\.\d+\.\d+)') {
        $successor = $Matches[1]
        if ($successors.ContainsKey($latestBuild.version) -and $successors[$latestBuild.version] -ne $successor) {
          throw ('Conflicting supersession references for {0}' -f $latestBuild.version)
        }
        $successors[$latestBuild.version] = $successor
      }
      else {
        $standalone[$latestBuild.version] = $true
      }

      # First availability describes the history, not an inferred support deadline.
      $firstAvailabilityDate = $builds[-1].availabilityDate

      # Guard against typos in the documentation where a build is dated before the build it supersedes
      $availabilityDate = if ([DateTime]$latestBuild.availabilityDate -lt [DateTime]$firstAvailabilityDate) { $firstAvailabilityDate } else { $latestBuild.availabilityDate }

      $fullVersionString = $latestBuild.version
      $parts = $fullVersionString.Split('.')

      $linkPaths = @([Regex]::Matches($_row.Value, '<a href="([^"]+)"') | ForEach-Object { $_.Groups[1].Value.Replace('&amp;', '&') })

      $link = {
        param ($Pattern, $Fallback)

        $path = $linkPaths | Where-Object { $_ -match $Pattern } | Select-Object -First 1

        if ($null -eq $path) {
          $path = $Fallback
        }

        '{0}{1}' -f $baseUrl, $path
      }

      $osBuild = $cells[$offset + 1].Trim()

      $fullVersion = if ($OutputType -eq 'Version') { [Version]$fullVersionString } else { $fullVersionString }

      $hash = [Ordered]@{}

      $hash.Add('version', $fullVersion)
      $hash.Add('availabilityDate', $availabilityDate)
      $hash.Add('firstAvailabilityDate', $firstAvailabilityDate)
      $hash.Add('newDeployments', ($newDeploymentVersions -contains $fullVersionString))
      $hash.Add('osBuild', $osBuild)
      $hash.Add('osVersion', $(if ($osBuild -like '26100.*') { '24H2' } else { '23H2' }))
      $hash.Add('releaseTrain', $parts[1])
      $hash.Add('release', ('{0}.{1}.{2}' -f $parts[1], $parts[2], $parts[3]))
      $hash.Add('releaseShortened', ('{0}.{1}' -f $parts[1], $parts[2]))
      # Releases from 2408 onwards are "baseline releases"
      $hash.Add('baselineRelease', ([Int]$parts[1] -ge 2408))
      $hash.Add('endOfSupportDate', $null)
      $hash.Add('supported', $supportStatus)
      $hash.Add('supersedes', @($builds | Select-Object -Skip 1))
      $features = @()

      if ($featuresByTrain.ContainsKey($parts[1])) {
        $features = @($featuresByTrain[$parts[1]])
      }

      $hash.Add('features', $features)
      $hash.Add('solutionUpdate', $(if ($solutionUpdateHash.ContainsKey($fullVersionString)) { $solutionUpdateHash[$fullVersionString] } else { @{} }))
      $hash.Add('urls', [Ordered]@{
        'security' = (& $link '^security-update' 'security-update/security-update')
        'news' = (& $link '^whats-new' 'whats-new')
        'issues' = (& $link '^known-issues?' 'known-issues')
      })

      # The same version can be listed in more than one table
      if (-not $versions.ContainsKey($fullVersionString)) {
        $versions[$fullVersionString] = New-Object -TypeName PSCustomObject -Property $hash
      }
      elseif ($versions[$fullVersionString].supported -ne $supportStatus) {
        throw ('Conflicting support classifications for {0}' -f $fullVersionString)
      }
    }

    if ($versions.Count -eq 0) {
      throw ('No releases found at {0}, format or URL may have changed' -f $Uri)
    }

    $predecessors = @{}
    foreach ($version in $successors.Keys) {
      $seen = @{}
      $cursor = $version
      while ($successors.ContainsKey($cursor)) {
        if ($seen.ContainsKey($cursor)) { throw ('Cyclic supersession reference for {0}' -f $version) }
        $seen[$cursor] = $true
        $cursor = $successors[$cursor]
        if (-not $versions.ContainsKey($cursor)) { throw ('Missing superseding build {0} for {1}' -f $cursor, $version) }
      }
      $predecessors[$successors[$version]] = @($predecessors[$successors[$version]]) + @($version)
    }

    $releases = @(foreach ($version in $standalone.Keys) {
      # A repeated legacy table may still list a build that the new layout explicitly supersedes.
      if ($successors.ContainsKey($version)) { continue }
      $release = $versions[$version]
      $history = @{}
      $pending = [System.Collections.Generic.Queue[String]]::new()
      $pending.Enqueue($version)
      while ($pending.Count -gt 0) {
        $current = $pending.Dequeue()
        $item = $versions[$current]
        if ($current -ne $version) {
          $history[$current] = [PSCustomObject]@{ version = [String]$item.version; availabilityDate = $item.availabilityDate }
        }
        foreach ($ancestor in $item.supersedes) { $history[[String]$ancestor.version] = $ancestor }
        foreach ($child in @($predecessors[$current] | Where-Object { $_ })) { $pending.Enqueue($child) }
      }
      $release.supersedes = @($history.Values | Sort-Object { [Version]$_.version } -Descending)
      foreach ($ancestor in $release.supersedes) {
        if ($newDeploymentVersions -contains [String]$ancestor.version) {
          $ancestor | Add-Member -NotePropertyName newDeployments -NotePropertyValue $true -Force
        }
      }
      $release.firstAvailabilityDate = @($release.firstAvailabilityDate) + @($release.supersedes.availabilityDate) |
        Sort-Object | Select-Object -First 1
      $release
    }) | Sort-Object -Property @{ Expression = { [DateTime]$_.firstAvailabilityDate } }, @{ Expression = { [Version]$_.version } }

    if ($PSBoundParameters.ContainsKey('SupportedReleases')) {
      $releases | Where-Object { $_.supported }
    }
    else {
      $releases
    }
  }

  end {}
}
