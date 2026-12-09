_ThePhotobook_ is a set of latex styles and scripts to fastly sketch simple photobooks ready to print from pdf.

A ```pwsh``` module is attached that stiches your photos together, ordered based on the time the photo was taken (unless present, file modification time is taken). Various style options are applied depending on e.g. your photo orientation.

The ```latex``` style sheet surrounds the photos with a little border that encloses photo date and description.

## Example

The github version includes example files. See the ```./media/``` folder that contains few files.

The ```./content/``` folder holds the final [photobook](./content/root.copy.pdf) produced from the example photos.

You see, photos with their date, the description, the style of upright shots, and the cronologic ordering.

## Usage

1. You manually populate photos into the ```/media``` folder.
1. You create symbolic links to content/media folder with `new-ThePhotoSymbolicLink`
1. Use your preferred photo viewer and add exif metadata to coordinate the generation process
   * the photo title to annotate the photos (caption text)
   * use the following JSON tags in the comment exif tag
     * Generated rows use the same full width (170 mm by default). Images share a height capped at `MaxRowHeight` (123 mm by default); any unused width is distributed evenly between the photos in double and triple rows. Single photos retain their aspect ratio within the width and height caps.
     * PicHeight (positive int): overrides the row's default maximum image height in millimeters, including allowing a value greater than `MaxRowHeight`. For a group, the lowest explicitly configured PicHeight is used.
     * Non-empty legacy `FixedWidth` and `FixedWidthDelta` metadata is ignored, with a warning.
	 * NeighborsWanted (int): number of neighbors to search for upright pics. Default: 1
	 * ClearBefore (bool): clears the page before adding the picture
	 * BgColor (string): background color of the picture area (not the caption bar), a color name defined with `\definecolor`, e.g. `"giesrot"`. Use `"page"` to take the current page color (requires `\THEsetpagecolor` in `root.tex` instead of `\pagecolor`). For a group of photos, the first photo that sets it colors the picture areas of the whole row
	 * the tags can be given as a single JSON object or as an array of objects; later entries override earlier ones with the same key
	 example to allow easy pasting in your project:
	 ```
	 {'NeighborsWanted': 0}
	 ```
	 or as an array:
	 ```
	 [
		{
			'PicHeight': 230,
			'NeighborsWanted': 0,
			'ClearBefore': false,
			'BgColor': 'page'
		}
	 ]
	 ```
   * Photos annotated the old way (caption in the comment tag, JSON in the title tag) can be processed with the `-LegacyFields` switch of `Write-ThePhotos`.
   * Set Picture time to 00:00:00 if you want to omit the date tag. 
   * `Write-ThePhotos -FullWidth <mm>` overrides the generated rows' default full width (170 mm). A direct `\photoNouveauM` call can set `fullwidth`, `picheight`, `gap=auto`, and `bgcolor` in its optional key list.
1. Import the attached ```pwsh``` module
	```
	Import-Module -Force lib/pwsh/ThePhotobook.psm1
	```
1. Call 
	```
	Write-ThePhotos ./media/ > ./content.tex
	```
	within the ```./content/``` folder.
1. Call ```make``` to compile your first version of the photobook.
   By default, `root.copy.pdf` remains a full-resolution copy of `root.pdf`.
   To create a smaller copy with color and grayscale images downsampled to
   300 DPI (JPEG quality 90; monochrome images use 600 DPI), run
   `make COMPRESS_PDF=1`. This option requires
   [Ghostscript](https://ghostscript.com/); set `GS` if its executable is not
   named `gs`.

## Requirements

Install latex, pwsh, and jhead. Ghostscript is only required when using
`make COMPRESS_PDF=1`.

The module needs [MetadataExtractor](https://github.com/drewnoakes/metadata-extractor-dotnet) and [XmpCore](https://github.com/Microsoft/XmpCore) (.NET 8 runtime). On first import, `Import-MetadataExtractor` downloads the NuGet packages `metadataextractor` 2.9.3 and `xmpcore` 6.1.10.1 from `api.nuget.org` into `lib/pwsh/metadataextractor` (requires internet access). To avoid the download, place the extracted packages there manually.