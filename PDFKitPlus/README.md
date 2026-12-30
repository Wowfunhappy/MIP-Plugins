# PDFKitPlus

System-wide PDF additions for OS X 10.9 (AppKit apps including Preview, Quick Look in Finder/Mail/Open/Save panels, Safari, and Mail):

- **AES-256 Revision 6 (`V=5, R=6` / ISO 32000-2) password-protected PDFs.** Mavericks' CoreGraphics already decrypts `AESV3` content streams, but leaves R=6 password setup, Algorithm 2.B verification, permission mapping, and omitted crypt-filter `/Length` handling unfinished. PDFKit Plus completes those hooks in CoreGraphics using CommonCrypto, validates `/Perms` per ISO 32000-2 Algorithm 13, keeps accessibility extraction (`P & 0x200`) distinct from copying (`P & 0x010`), checks the owner password before the user password to match PDFKit, and retries non-ASCII UTF-8 passwords with NFKC normalization to work around Mavericks PDFKit's NFKD `_SASLPrep`.

The bundle is pure C (no Objective-C metadata), so it loads safely into garbage-collected apps as well. The CoreGraphics hooks target `x86_64` only; the `i386` slice is a no-op so 32-bit AppKit apps continue to load normally.

## Build and install

    ./build.sh

Copy `build/PDFKitPlus.bundle` into `/usr/share/mip/Bundles/` and relaunch your apps (including Finder for Quick Look).

Run `./tests/run.sh` to check the universal binary and test R=6/R=5 PDF unlocking through both `PDFDocument` (Preview) and `CGPDFDocumentUnlockWithPassword` (Quick Look's `PDF.qldisplay`).
