#!/bin/zsh
# Compile Souffleur, installe l'app dans ~/Applications et l'outil de contrôle dans .build/release.
# Builds Souffleur, installs the app in ~/Applications and the check tool in .build/release.
#
# SOUFFLEUR_ID change l'identifiant de l'app (par défaut local.souffleur), SOUFFLEUR_APP son emplacement.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="${SOUFFLEUR_APP:-$HOME/Applications/Souffleur.app}"
ID="${SOUFFLEUR_ID:-local.souffleur}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Souffleur" "$APP/Contents/MacOS/Souffleur"
# Le modèle de dossier de contenu : copié dans ~/Documents/Souffleur au premier lancement, sans rien écraser.
cp -R modele "$APP/Contents/Resources/modele"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>Souffleur</string>
<key>CFBundleExecutable</key><string>Souffleur</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Souffleur follows your voice on the prompter.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Souffleur transcribes the call on this Mac.</string>
<key>NSScreenCaptureUsageDescription</key><string>Souffleur listens to the call audio. No image is used.</string>
</dict></plist>
PLIST
# Une signature stable garde les autorisations (micro, son, accessibilité) d'une version à l'autre.
# Sans certificat Apple Development, la signature ad hoc marche aussi, mais macOS redemandera les autorisations.
IDENTITE=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
codesign --force --sign "${IDENTITE:--}" --timestamp=none "$APP"
echo "Installée : $APP"
echo "Outil de contrôle : $(swift build -c release --show-bin-path)/souffleur-check --aide"
