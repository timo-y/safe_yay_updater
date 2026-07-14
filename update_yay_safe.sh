#!/bin/bash
# Konfiguration: Mindestalter in Tagen
MIN_AGE_DAYS=5

# Farben für die Ausgabe
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# --- Abhängigkeiten prüfen ---
for cmd in yay curl jq; do
    command -v "$cmd" &>/dev/null || { echo -e "${RED}Fehler: '$cmd' ist nicht installiert.${NC}"; exit 1; }
done

echo "Prüfe auf AUR-Updates mit einem Mindestalter von $MIN_AGE_DAYS Tagen..."

# --- AUR-Updates ermitteln ---
mapfile -t updates < <(yay -Qu --aur 2>/dev/null | awk '{print $1}')

if [ ${#updates[@]} -eq 0 ]; then
    echo "Keine AUR-Updates verfügbar."
    exit 0
fi

echo "Gefundene Updates: ${#updates[@]} Pakete. Frage AUR-API ab..."

# --- Alle Pakete in einer einzigen API-Anfrage abfragen ---
api_url="https://aur.archlinux.org/rpc/?v=5&type=info"
for pkg in "${updates[@]}"; do
    api_url+="&arg[]=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$pkg'))")"
done

response=$(curl -s "$api_url")

if [ -z "$response" ]; then
    echo -e "${RED}Fehler: Keine Antwort von der AUR-API.${NC}"
    exit 1
fi

# --- Pakete auswerten ---
to_update=()
skipped=()
current_time=$(date +%s)

for pkg in "${updates[@]}"; do
    last_modified=$(echo "$response" | jq -r --arg p "$pkg" \
        '.results[] | select(.Name == $p) | .LastModified')

    if [ -z "$last_modified" ] || [ "$last_modified" = "null" ]; then
        echo -e "${YELLOW}Warnung: Kein Datum für '$pkg' gefunden. Wird übersprungen.${NC}"
        skipped+=("$pkg")
        continue
    fi

    age_days=$(( (current_time - last_modified) / 86400 ))

    if [ "$age_days" -ge "$MIN_AGE_DAYS" ]; then
        echo -e "${GREEN}[$age_days Tage] $pkg -> Wird aktualisiert.${NC}"
        to_update+=("$pkg")
    else
        echo -e "${RED}[$age_days Tage] $pkg -> Zu neu (noch $((MIN_AGE_DAYS - age_days)) Tag(e) warten).${NC}"
        skipped+=("$pkg")
    fi
done

# --- Update durchführen ---
echo ""
if [ ${#to_update[@]} -gt 0 ]; then
    echo -e "${GREEN}Starte Update für ${#to_update[@]} Pakete: ${to_update[*]}${NC}"
    if yay -S --aur --noconfirm "${to_update[@]}"; then
        echo -e "${GREEN}Alle Updates erfolgreich abgeschlossen.${NC}"
    else
        echo -e "${RED}Fehler beim Update! Bitte Ausgabe prüfen.${NC}"
        exit 1
    fi
else
    echo -e "${YELLOW}Keine Pakete bereit für das Update (alle zu neu oder Fehler).${NC}"
fi

echo -e "\nZusammenfassung: ${#to_update[@]} aktualisiert, ${#skipped[@]} übersprungen."
