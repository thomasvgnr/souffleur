# For AI assistants

If the user wants Souffleur set up for them, follow `SETUP-WITH-AI.md`. File formats are in `docs/FORMATS.md`, design choices in `docs/DESIGN.md`.

Personal content never goes into this repository: it belongs in the user's content folder (`~/Documents/Souffleur` by default). The `modele/` folder is the neutral template copied on first launch; keep it fictional.

The Windows version is in `windows/` (Python, see `windows/README.md`); it reads the same content folder. Build the Mac version with `./build.sh` (it installs the app in `~/Applications`, or in `$SOUFFLEUR_APP`). Check with `.build/release/souffleur-check`. The code and its comments are in French.
