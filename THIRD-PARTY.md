# What others made

Simeon's own code is under the [AGPL-3.0](LICENSE). These parts are other people's, under their own licences:

| What | Where | By | Licence |
|---|---|---|---|
| PDF.js | `src/vendor/pdfjs/` | Mozilla | Apache 2.0 (`src/vendor/pdfjs/LICENSE`) |
| JSZip 3.10.1 (with pako) | `local/mac-app/Resources/canvas/jszip.min.js` | Stuart Knightley and others | MIT or GPLv3, used here under MIT (the notice is in the file) |
| Jost | `src/fonts/jost.woff2`, `desktop/ui/fonts/jost.woff2` | The Jost Project Authors | SIL Open Font License 1.1 ([OFL.txt](OFL.txt)) |
| Obsidian skills | `local/course_context/assets/obsidian_skills/` | Steph Ango | MIT (its `LICENSE`) |
| Pixel Squirrel, which Simeon was drawn from | `src/simeon_frames.json` | [alizard](https://opengameart.org/content/pixel-squirrel) | CC0 |

Flashcards are scheduled with FSRS-6, the algorithm by the
[open-spaced-repetition](https://github.com/open-spaced-repetition) project.

The Claude, ChatGPT and Ollama logos belong to Anthropic, OpenAI and Ollama. They show which assistant is connected,
aren't covered by Simeon's licence, and don't mean any of them made or approved Simeon.

What the apps download when they're built (Rust crates, Python and npm packages) is listed in `desktop/src-tauri/Cargo.lock`,
`desktop/package-lock.json` and `local/`, each under its own licence.
