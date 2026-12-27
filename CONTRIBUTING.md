# Contributing to Baseline

Thanks for helping out! Baseline is a small project; keep changes focused.

## Workflow
1. Fork the repo and create a branch (`git checkout -b my-change`).
2. Make your change in small, well-described commits (explain the why).
3. Run `make check`; it must pass. There is no XCTest because only the Command
   Line Tools are required; new cases go in `Sources/SelfTest.swift`.
4. Open a pull request describing what changed and how you tested it (macOS
   version, Mac model).

## Code guidelines
- One file per widget family, one entry per widget in `Sources/Catalog.swift`.
- Clock faces live in `Sources/ClockFaces.swift` and share one width.
- A widget that can widen sets `stretch` in the catalog and uses `item.extra` to show more.
- Widgets are 34 points tall and share one row; keep them narrow.
- Ask for a permission only when the user clicks the widget that needs it.
- Look up private functions with `dlopen`/`dlsym`, and work without them.
- Interface text goes through `tr("português", "English")` in `Sources/Lang.swift`.
- Match the surrounding style; no new dependencies without discussion.

## Debugging
- `open ~/Applications/Baseline.app --args --report /tmp/baseline.png` saves an
  image of the strip and a `.json` with its readings after about 10 seconds. The
  image can show your agenda and music, so look at it before sharing.
- `open -n ~/Applications/Baseline.app --args --demo -idioma en --report "$PWD/demo.png"`
  renders the strip with sample data, safe to share. Add `mostradores`, `largos` or
  `miniaturas` after `--demo` for the clock faces, wide widgets or window previews.
- Force a language: `defaults write local.luis.baseline idioma en` (or `pt`).
- Settings: `defaults read local.luis.baseline`.

## Ideas
- Now playing for other players.
- More interface languages.
- Different widgets on each display.
