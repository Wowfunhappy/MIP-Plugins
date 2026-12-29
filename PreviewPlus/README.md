# PreviewPlus
Additions to Preview on OS X 10.9:

- **Choose how to find text.** Click the magnifying glass in the search field to choose **Any Word** (Preview's usual word search) or **Exact Match** (the complete phrase, including internal spaces and punctuation, ignoring whitespace at either end). Searches remain case insensitive. The choice applies to that window and reruns its current search. Starting a new search clears the previous match and navigation cache, so a search with no matches does not keep the old match selected. Exact Match scans PDF and QuickLook pages and uses Preview's existing results, highlights, and next/previous controls. As with Preview's normal search, matches are within a page. “Any Word” has its own translations; “Exact Match” reuses the translations of “exact match” from Apple Numbers (`arguments.strings`, `VLOOKUP_ARGUMENT_3_MODE_1`), bundled here so Numbers is not required.

- **The Move tool is back, as in Snow Leopard.** Drag the page or image around with the hand. Turn it on with **Tools › Move Tool** or with the **Move** button in the toolbar, which comes after Zoom. If you have customized your toolbar, add the button from View › Customize Toolbar. It stays on until you pick another tool or click the button again. Mavericks still had this tool, but only while you held Option-Space. Snow Leopard's ⌘1 shortcut isn't included, because Mavericks uses ⌘1 for Continuous Scroll.

- **Markdown and SVG files open in Preview** when QuickLook can show them. Preview shows them the way it shows Office and iWork files, through their QuickLook generator. SVG's generator is built in. Markdown needs one installed, such as QLMarkdown. A type is only added when a generator is registered for that type itself, so Markdown isn't shown as plain text. Preview becomes the default app for each type it opens.
- **Hold Shift while resizing a pasted image to stretch it.** Without Shift, images keep their proportions as usual. The stretch stays when you let go, and it is what gets saved.
- **The pointer is an arrow over an image's scroll bars**, as it is over a PDF's. The current tool's pointer, such as Rectangular Selection's crosshair or the Move tool's hand, applies only over the image area.
- **Modern password-protected PDFs (AES-256 / Revision 6 / ISO 32000-2) open in Preview.** Mavericks' CoreGraphics already decrypts AESV3 content streams, but leaves R=6 password setup, Algorithm 2.B verification, permission mapping, and omitted crypt-filter `/Length` handling unfinished. PreviewPlus completes those hooks in CoreGraphics using CommonCrypto (and retries non-ASCII UTF-8 passwords with NFKC normalization to work around Mavericks PDFKit's NFKD `_SASLPrep`).

Modern image formats (WebP, AVIF, JPEG XL, HEIF/HEIC, QOI) are not part of this plugin: [ImageIO Plus](https://github.com/wowfunhappy/image-io-plus) adds them to the system itself.

## Build and install

    ./build.sh

Copy `build/PreviewPlus.bundle` into `/usr/share/mip/Bundles/` and relaunch Preview.

Run `./tests/run.sh` to check the find menu, matching, PDF highlights, translations, the pointer over an image's scroll bars, and AES-256 Revision 6 password-protected PDFs against the installed Mavericks Preview and CoreGraphics frameworks in isolated test processes.
