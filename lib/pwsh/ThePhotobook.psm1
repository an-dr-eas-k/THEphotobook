#
# pwsh -wd (Get-Location) -command { ls ./media/working/ | %{ Write-ThePhotos -Path "$_/*" -Verbose > "./content.$($_.name.ToLower() -replace ' ','' ).tex" }; make -B }
#
# pwsh -wd (Get-Location) -command { ls ./media/ordered/ | %{ Write-ThePhotos -Path "$_/*" -SortProperty Path -Verbose > "./content.$($_.name.ToLower() -replace ' ','' ).tex" }; rm ./root.aux; make -B}
#

$script:MaxPicWidth = 170
$script:MaxNeighborRowWidth = 150
$script:MaxPageHeight = 160
$script:NeighborReferenceHeight = 115
$script:MaxMultiRowHeight = 115
$script:CaptionInTitle = $true

class AdditionalMetaData {

	[Nullable[int]]$FixedWidth
	[Nullable[int]]$FixedWidthDelta
	[Nullable[int]]$NeighborsWanted
	[Nullable[bool]]$ClearBefore

	# accepts a single JSON object or an array of objects; later entries override earlier ones
	[void] MergeJson([string]$json) {
		$entries = @($json | ConvertFrom-Json -ErrorAction Continue)
		foreach ($entry in $entries) {
			foreach ($prop in $entry.PSObject.Properties) {
				if ($prop.Name -eq "FixedWidth") {
					$this.SetFixedWidth($prop.Value)
				}
				elseif ($this.PSObject.Properties[$prop.Name]) {
					$this.($prop.Name) = $prop.Value
				}
			}
		}
	}

	hidden [void] SetFixedWidth($value) {
		if (($value -is [string]) -and ($value -match '^[+-]\d+$')) {
			$this.FixedWidthDelta = [int]$value
			$this.FixedWidth = $null
		}
		elseif ((($value -is [int]) -or ($value -is [long])) -and ($value -lt 0)) {
			$this.FixedWidthDelta = [int]$value
			$this.FixedWidth = $null
		}
		else {
			$this.FixedWidth = $value
			$this.FixedWidthDelta = $null
		}
	}
}

class ThePhoto {

	[string]$Path;
	[int]$Width;
	[int]$Height;
	[bool]$Upright;
	[datetime]$Date;
	[string]$Comment;
	[int]$OrderPos;
	[AdditionalMetaData]$MetaJsonFromComment;
	[System.Collections.ArrayList]$Messages = [System.Collections.ArrayList]::new()


	ThePhoto(	[System.IO.FileInfo]$Path	) {
		$this.Path = $Path
		try {
			$this.readTags($Path)
		}
		catch {
			"problem with image $path" | Write-Error
			$_ | ConvertTo-Json | Write-Error
		}
	}

	[datetime] readPhotoDate($dateString) {
		$errors = @()
		foreach ($f in @( 
				{ param($ds) [datetime]$ds }, 
				{ param($ds) [System.DateTime]::ParseExact($ds, 'yyyy:MM:dd HH:mm:ss', $null) },
				{ param($ds) [System.DateTime]::ParseExact($ds, 'dd/MM/yyyy HH:mm:ss', $null) })) {
			try {
				return $f.Invoke($dateString[0])[0]
			}
			catch [System.Exception] { 
				$errors += $_ 
			}
		}
		throw ("errors: ", $errors) 
	}

	[void] readTags([System.IO.FileInfo]$path) {
		$meta = $null
		try {
			$meta = Read-PhotoMetadata -Path $path
		}
		catch {
			"could not read metadata of $path : $_" | Write-Error
		}
		$this.Width = $meta.Width
		$this.Height = $meta.Height
		$this.Upright = $this.Height -gt $this.Width
		$captionTag = $script:CaptionInTitle ? $meta.Title : $meta.Comment
		$jsonTag = $script:CaptionInTitle ? $meta.Comment : $meta.Title
		$this.Comment = ("$captionTag" -replace ("&", "\&") -replace ("digital camera", "")).Trim()
		$jsonTag = ($jsonTag ?? "").Trim()
		if ($jsonTag.StartsWith("{") -or $jsonTag.StartsWith("[")) {
			$this.MetaJsonFromComment = [AdditionalMetaData]::new()
			$this.MetaJsonFromComment.MergeJson($jsonTag)
		}
		elseif ($jsonTag.Length -gt 0) {
			$this.Messages.Add("ignoring non-JSON control tag: $jsonTag") | Out-Null
		}
		if ($meta.Date) {
			$this.Date = $meta.Date
		}
		else {
			$this.Messages.Add("using LastWriteTime") | Out-Null
			$this.Date = $path.LastWriteTime
		}
	}

	[int] GetOptimalWidth() {

		$fixedWidth = $this.MetaJsonFromComment.FixedWidth
		if ($fixedWidth) {
			return $fixedWidth
		}

		$delta = [int]($this.MetaJsonFromComment.FixedWidthDelta ?? 0)
		if ($this.Height -le 0) {
			return $script:MaxPicWidth + $delta
		}
		return [Math]::Min($script:NeighborReferenceHeight / $this.Height * $this.Width, $script:MaxPicWidth) + $delta
	}

	[int] GetOptimalHeight() {
		if ($this.Width -le 0) {
			return 0
		}
		return $this.GetOptimalWidth() / $this.Width * $this.Height
	}

	[bool] ClearBefore() {
		return $this.MetaJsonFromComment.ClearBefore
	}
	
	[bool] RequestThirdNeighbor() {
		if ($this.MetaJsonFromComment.NeighborsWanted -eq 2) {
			return $true
		}
		return $false
		# -and ($pmd.GetOptimalWidth() + $other.GetOptimalWidth() -lt $script:MaxPicWidth)) {
	}

	[bool] IsNeighborDemanded() {
		return ($true `
				-and $this.MetaJsonFromComment `
				-and $this.MetaJsonFromComment.NeighborsWanted `
				-and ($this.MetaJsonFromComment.NeighborsWanted -ne 0) )
	}

	[bool] IsNeighborPossible() {
		if ($this.MetaJsonFromComment.NeighborsWanted -eq 0) {
			return $false
		}
		if ($this.GetOptimalWidth() -gt ($script:MaxPicWidth / 3 * 2)) {
			return $false
		}

		return $this.Upright
	}

	[bool] HasCaption($SuppressCaption = $false) {
		return (-not $SuppressCaption) -and ($this.Comment + $this.GetHumanDate()).Length -gt 0
	}
	
	[string] GetHumanDate() {
		if ($this.Date.ToLongTimeString() -eq "00:00:00") {
			return ""
		}
		if ($this.Upright -and $this.Comment.Length -gt 0) {
			return $this.Date.ToString("dd.MMM yy", [System.Globalization.CultureInfo]::InvariantCulture)
		}
		return Get-Date -Format "dd. MMMM yyyy" -date $this.Date
	}

	[string] ToString() {
		$validProperties = $this.GetType().GetProperties() | % Name | ? { $this.psobject.Properties[$_].Value }
		return $this | Select-Object $validProperties | ConvertTo-Json -Compress
	}

	[System.IO.FileInfo] GetPath() {
		return $this.Path -as [System.IO.FileInfo]
	}

	[string] GetOrderPos() {
		return '{0:d4}' -f $this.OrderPos
	}
}

function Read-ThePhotos {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory, ValueFromPipeline)]
		$Path,
		$SortProperty = "Date",
		[Switch]$LegacyFields
	)
	begin {
		$script:CaptionInTitle = -not $LegacyFields.ToBool()
		$OrderPos = 0
		$OrderIncrement = 10
	}
	process {
		@( 
			$Path `
			| Get-ChildItem -File `
			| % { write-debug "Processing file: $_"; $p = [ThePhoto]::new($_); $p | Write-Verbose; $p } `
			| Sort-Object -Property $SortProperty `
			| % { 
				$OrderPos += $OrderIncrement; 
				$_.OrderPos = $OrderPos;
				$_ 
			}
		)
	}
}

function Write-ThePhotos {
	[CmdletBinding()]
	param(
		[Parameter(Mandatory)]
		$Path,
		$SortProperty = "Date",
		$Culture = "de_de",
		$WinSize = 5,
		$First = $null,
		$Skip = $null,
		[Switch]$SuppressCaption,
		[Switch]$LegacyFields
	)
	[System.Threading.Thread]::CurrentThread.CurrentCulture = $Culture

	$jheadInput = $Path
	if ((($Path | Get-Item) -as [System.IO.DirectoryInfo])?.Exists) {
		$jheadInput = (Join-Path $Path "*")
	}

	$jheadCmd = "jhead -autorot $jheadInput *>&1"
	$jheadCmd | Write-Verbose
	Invoke-Expression $jheadCmd | Write-Verbose
	$photos = @(Read-ThePhotos -Path $Path -SortProperty $SortProperty -LegacyFields:($LegacyFields.ToBool()))

	$neededSpace = 0
	$pages = 0
	$skipPages = if ($null -ne $Skip) { [int]$Skip } else { 0 }
	for ($i = 0; $i -lt $photos.Length; $i++) {
		[ThePhoto]$pmd = $photos[$i]
		if (-not $pmd) {
			continue
		}
		$photos[$i] = $null
		[ThePhoto]$other = $null
		[ThePhoto]$third = $null
		if ($false `
				-or ($pmd.IsNeighborDemanded()) `
				-or ($pmd.IsNeighborPossible())) {
			$other = Find-Neighbor -StartPos $i -WinSize $WinSize -PhotoList ([ref]$photos)
		}

		if ($true `
				-and $other `
				-and $pmd.RequestThirdNeighbor()) {
			"%% searching for third neighbor primary is $($pmd.Path)"
			$third = Find-Neighbor -StartPos ($i + 1) -WinSize $WinSize -PhotoList ([ref]$photos)
		}

		if ($pmd.ClearBefore() || ((!!$other) ? $other.ClearBefore() : $false) || ((!!$third) ? $third.ClearBefore() : $false)) {
			if ($pages -ge $skipPages) { "\clearpage  % clearBefore" }
			$neededSpace = 0
			$pages++
		}
		elseif ($neededSpace -gt $script:MaxPageHeight) {
			if ($pages -ge $skipPages) { "\clearpage  % neededSpace: $neededSpace exeeds MaxPageHeight: $($script:MaxPageHeight)" }
			$neededSpace = 0
			$pages++
		}
		"% neededSpace: $neededSpace" 

		$neededSpace += Get-OptimalPhotoRowHeight -Photo $pmd -Other $other -Third $third
		if ($pages -lt $skipPages) {
			continue
		}
		if (($null -ne $First) -and (($pages - $skipPages) -ge $First)) {
			return
		}

		Write-PhotoSegment -Photo $pmd -Other $other -Third $third -SuppressCaption:($SuppressCaption.ToBool())
	}
}

function Get-PhotoRowWidth {
	param(
		[ThePhoto]$Photo,
		[ThePhoto]$Other,
		[ThePhoto]$Third
	)
	$configured = @($Photo, $Other, $Third) `
	| Where-Object { $_ -and $_.MetaJsonFromComment -and $_.MetaJsonFromComment.FixedWidth } `
	| ForEach-Object { $_.MetaJsonFromComment.FixedWidth }
	if (-not $configured) {
		return $script:MaxNeighborRowWidth
	}
	return ($configured | Measure-Object -Minimum).Minimum
}

function Get-OptimalPhotoRowHeight {
	param(
		[ThePhoto]$Photo,
		[ThePhoto]$Other,
		[ThePhoto]$Third
	)
	$photos = @($Photo, $Other, $Third) | Where-Object { $null -ne $_ }
	if (-not $photos) {
		return 0
	}
	$aspectRatioSum = 0.0
	foreach ($photo in $photos) {
		if (($photo.Width -le 0) -or ($photo.Height -le 0)) {
			return $script:MaxPageHeight
		}
		$aspectRatioSum += [double]$photo.Width / $photo.Height
	}
	return (Get-PhotoRowWidth -Photo $Photo -Other $Other -Third $Third) / $aspectRatioSum
}

function Find-Neighbor {
	[CmdletBinding()]
	param (
		$StartPos,
		$WinSize,
		$PhotoList
	)
	$r = @()
	$r += (($StartPos + 1)..($StartPos + $WinSize))
	foreach ($j in $r) {
		[ThePhoto]$other = $PhotoList.Value[$j]
		if ( $true `
				-and ($other) `
				-and ($other.IsNeighborPossible() -or $other.IsNeighborDemanded())) {
			$PhotoList.Value[$j] = $null
			return $other
		}
	}
}

function Write-PhotoSegment {
	param(
		[ThePhoto]$Photo,
		[ThePhoto]$Other = $null,
		[ThePhoto]$Third = $null,
		[Switch]$SuppressCaption
	)
	$rowWidth = Get-PhotoRowWidth -Photo $Photo -Other $Other -Third $Third
	$rowHeightOption = if ($Other) { "[$($script:MaxMultiRowHeight)mm]" } else { "" }
	$segments = @("\photoNouveauM$rowHeightOption{${rowWidth}mm}")
	foreach ($candidate in @($Photo, $Other, $Third)) {
		if (-not $candidate) {
			$segments += "{}{}"
			continue
		}
		$relativePath = $candidate.Path | Resolve-RelativePath
		$dateCaption = if ($candidate.HasCaption($SuppressCaption.ToBool())) { $candidate.GetHumanDate() } else { "" }
		$caption = "$dateCaption; $($candidate.Comment)"
		$segments += "{$relativePath}{$caption}`n% ThePhoto: $($candidate.ToString())"
	}
	$segments -join "`n  " | Write-Output
}

function Add-ThePhoto {
	[Cmdletbinding()]
	param(
		$OutputFile = "thePhotos.lst"
	)
	while ($true) {
		Read-Host -Prompt "put photo to clipboard > [ok]" | Out-Null
		$photo = Get-Clipboard
		if (-not ($photo -as [System.IO.FileInfo])?.Exists) {
			"$photo does not exist, ignoring..." | Write-Host
			continue
		}
		$photo >> $OutputFile
		"added $photo" | Write-Verbose
	}
}


function New-ThePhotoSymbolicLink {
	[Cmdletbinding()]
	param(
		$InputFiles = "*",
		[Parameter(Mandatory)]
		$OutputDir,
		$Prefix = ""
	)
	if (-not (Test-Path -Path $OutputDir)) {
		throw "Output directory $OutputDir does not exist"
	}
	Read-ThePhotos -Path $InputFiles `
	| % { 
		New-Item `
			-ItemType SymbolicLink `
			-Target ($_.Path | Resolve-RelativePath -ReferencePath $OutputDir) `
			-Name "./$($OutputDir)/$($Prefix)$($_.GetOrderPos())__$($_.GetPath().Name)" `
		| Out-Null
	} 
}

function Read-ThePhotoTags {
	[Cmdletbinding()]
	param(
		[Parameter(Mandatory)]
		$InputFile
	)
	$InputFile = $InputFile | Get-Item
	$InputFile.FullName | Write-Verbose
	Read-PhotoMetadata -Path $InputFile
}

function Read-PhotoMetadata {
	param([Parameter(Mandatory)][System.IO.FileInfo]$Path)
	if (-not $script:MetadataExtractorLoaded) {
		throw "MetadataExtractor is not available"
	}
	$dirs = [MetadataExtractor.ImageMetadataReader]::ReadMetadata($Path.FullName)
	$tag = { param($dirName, $tagName)
		$dirs | ? { $_.Name -eq $dirName } | % { $_.Tags } | ? { $_.Name -eq $tagName } | select -First 1 -ExpandProperty Description }
	$xmp = @{}
	$dirs | ? { $_.GetType().Name -eq "XmpDirectory" } | % { $_.GetXmpProperties().GetEnumerator() } | % { $xmp[$_.Key] = $_.Value }
	$toInt = { param($v) if ($v) { [int](($v -split " ")[0]) } else { 0 } }
	$firstInt = { param($pairs) foreach ($p in $pairs) { $v = & $toInt (& $tag $p[0] $p[1]); if ($v -gt 0) { return $v } } 0 }
	$date = $null
	$candidates = @((& $tag "Exif SubIFD" "Date/Time Original"), (& $tag "Exif IFD0" "Date/Time"), $xmp["exif:DateTimeOriginal"], $xmp["xmp:CreateDate"])
	foreach ($c in $candidates) {
		$parsed = [datetime]::MinValue
		if ($c -and ([datetime]::TryParseExact($c, "yyyy:MM:dd HH:mm:ss", $null, "None", [ref]$parsed) -or [datetime]::TryParse($c, [ref]$parsed))) {
			$date = $parsed
			break
		}
	}
	[pscustomobject]@{
		Width   = & $firstInt @(@("JPEG", "Image Width"), @("Exif SubIFD", "Exif Image Width"), @("Exif IFD0", "Image Width"), @("PNG-IHDR", "Image Width"))
		Height  = & $firstInt @(@("JPEG", "Image Height"), @("Exif SubIFD", "Exif Image Height"), @("Exif IFD0", "Image Height"), @("PNG-IHDR", "Image Height"))
		Date    = $date
		Title   = $xmp["dc:title[1]"] ?? (& $tag "IPTC" "Object Name")
		Comment = (& $tag "Exif SubIFD" "User Comment") ?? $xmp["exif:UserComment[1]"] ?? $xmp["dc:description[1]"] ?? (& $tag "Exif IFD0" "Image Description")
	}
}

function Import-MetadataExtractor {
	[Cmdletbinding()]
	param(
		$Version = "2.9.3",
		$XmpCoreVersion = "6.1.10.1"
	)
	$dir = Join-Path $PSScriptRoot "metadataextractor"
	$mdDll = Join-Path $dir "metadataextractor/lib/net8.0/MetadataExtractor.dll"
	$xmpDll = Join-Path $dir "xmpcore/lib/netstandard2.0/XmpCore.dll"
	if (-not ((Test-Path $mdDll) -and (Test-Path $xmpDll))) {
		foreach ($pkg in @(@("metadataextractor", $Version), @("xmpcore", $XmpCoreVersion))) {
			$target = Join-Path $dir $pkg[0]
			New-Item -ItemType Directory -Force $target | Out-Null
			$nupkg = Join-Path $target "$($pkg[0]).zip"
			Invoke-WebRequest -Uri "https://api.nuget.org/v3-flatcontainer/$($pkg[0])/$($pkg[1])/$($pkg[0]).$($pkg[1]).nupkg" -OutFile $nupkg
			Expand-Archive $nupkg -DestinationPath $target -Force
		}
	}
	try {
		Add-Type -Path $xmpDll
		Add-Type -Path $mdDll
		$script:MetadataExtractorLoaded = $true
	}
	catch {
		Write-Warning "MetadataExtractor could not be loaded: $_"
		$script:MetadataExtractorLoaded = $false
	}
}

Import-MetadataExtractor

Export-ModuleMember -Function Write-ThePhotos, Add-ThePhoto, Read-ThePhotos, New-ThePhotoSymbolicLink, Read-ThePhotoTags
