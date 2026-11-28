#!/usr/bin/env bash
# =============================================================================
#  Speech Note — Ελληνική υπαγόρευση σε Ubuntu (Wayland / GNOME)
# =============================================================================
#
#  Τι κάνει:
#    • Εγκαθιστά Flatpak + Flathub + Speech Note
#    • Βάζει το Speech Note να τρέχει σε X11 (XWayland), ώστε το πρόχειρο
#      να δουλεύει και όταν η εφαρμογή είναι ελαχιστοποιημένη
#    • Το βάζει να ανοίγει αυτόματα στο login
#    • Φτιάχνει συντόμευση Ctrl+Alt+Space στο GNOME για υπαγόρευση
#    • Σε καθοδηγεί βήμα-βήμα στις ρυθμίσεις που θέλουν κλικ
#    • Κάνει backup / restore ρυθμίσεων ΚΑΙ μοντέλων (για να μην
#      ξανακατεβάζεις τίποτα σε επόμενη εγκατάσταση)
#
#  Χρήση:
#    chmod +x speechnote-setup.sh
#    ./speechnote-setup.sh install              # πλήρης εγκατάσταση με οδηγό
#    ./speechnote-setup.sh install --restore ~/speechnote-backup.tar.gz
#                                               # εγκατάσταση + επαναφορά backup
#    ./speechnote-setup.sh backup [αρχείο]      # backup ρυθμίσεων + μοντέλων
#    ./speechnote-setup.sh restore <αρχείο>     # επαναφορά backup
#    ./speechnote-setup.sh check                # έλεγχος ότι όλα είναι σωστά
#    ./speechnote-setup.sh uninstall            # αφαίρεση όλων
#
#  Τρέξ' το ως κανονικός χρήστης (ΟΧΙ με sudo). Θα σου ζητήσει κωδικό
#  μόνο για το apt.
# =============================================================================

set -euo pipefail

APP_ID="net.mkiol.SpeechNote"
APP_DATA="$HOME/.var/app/$APP_ID"
AUTOSTART_FILE="$HOME/.config/autostart/speechnote.desktop"
SHORTCUT_NAME="Υπαγόρευση (Speech Note)"
SHORTCUT_CMD="flatpak run $APP_ID --action start-listening-clipboard"
SHORTCUT_KEY="<Control><Alt>space"
SHORTCUT_KEY_HUMAN="Ctrl+Alt+Space"
MK_SCHEMA="org.gnome.settings-daemon.plugins.media-keys"
MK_ITEM_SCHEMA="org.gnome.settings-daemon.plugins.media-keys.custom-keybinding"
MK_BASE="/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings"

# ---------- Εμφάνιση ---------------------------------------------------------
if [[ -t 1 ]]; then
  B=$'\e[1m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; C=$'\e[36m'; N=$'\e[0m'
else
  B=""; G=""; Y=""; R=""; C=""; N=""
fi

step()  { echo; echo "${B}${C}==> $*${N}"; }
ok()    { echo "  ${G}✔${N} $*"; }
warn()  { echo "  ${Y}!${N} $*"; }
fail()  { echo "  ${R}✘${N} $*" >&2; }
die()   { fail "$*"; exit 1; }
yes_()  { echo "     ${G}[ΝΑΙ ✔]${N} $*"; }
no_()   { echo "     ${R}[ΟΧΙ ✘]${N} $*"; }
pick()  { echo "     ${C}[ΕΠΙΛΕΞΕ]${N} $*"; }
info()  { echo "     $*"; }

pause() {
  echo
  read -rp "  ${B}➜ Πάτα Enter όταν τελειώσεις...${N} " _ </dev/tty || true
}

ask_yn() {  # ask_yn "ερώτηση" -> 0 για ναι
  local a
  read -rp "  ${B}$1 [ν/Ο]: ${N}" a </dev/tty || true
  [[ "$a" =~ ^([νΝyY]|ναι|Ναι|yes)$ ]]
}

# ---------- Έλεγχοι ----------------------------------------------------------
preflight() {
  [[ $EUID -ne 0 ]] || die "Μην το τρέχεις με sudo. Τρέξ' το ως κανονικός χρήστης."
  command -v apt-get >/dev/null || die "Αυτό το script είναι για Ubuntu/Debian."
  if [[ "${XDG_CURRENT_DESKTOP:-}" != *GNOME* ]]; then
    warn "Δεν βλέπω GNOME (XDG_CURRENT_DESKTOP='${XDG_CURRENT_DESKTOP:-}')."
    warn "Η συντόμευση πληκτρολογίου φτιάχνεται μόνο σε GNOME — θα την παραλείψω."
  fi
}

is_gnome() { [[ "${XDG_CURRENT_DESKTOP:-}" == *GNOME* ]] && command -v gsettings >/dev/null; }

# Τυπώνει τα paths των custom συντομεύσεων του GNOME, ένα ανά γραμμή
list_paths() {
  python3 -c 'import ast,sys
s=sys.argv[1].replace("@as ","")
print("\n".join(ast.literal_eval(s)))' "$(gsettings get "$MK_SCHEMA" custom-keybindings)"
}

# ---------- 1. Flatpak + Flathub ---------------------------------------------
install_flatpak() {
  step "1/6  Flatpak και Flathub"
  if command -v flatpak >/dev/null; then
    ok "Το Flatpak είναι ήδη εγκατεστημένο ($(flatpak --version))"
  else
    info "Εγκατάσταση Flatpak (θα ζητήσει τον κωδικό σου)..."
    sudo apt-get update
    sudo apt-get install -y flatpak
    ok "Εγκαταστάθηκε το Flatpak"
    FIRST_FLATPAK=1
  fi
  flatpak remote-add --user --if-not-exists flathub \
    https://dl.flathub.org/repo/flathub.flatpakrepo
  ok "Το Flathub είναι διαθέσιμο"
}

# ---------- 2. Speech Note ---------------------------------------------------
install_app() {
  step "2/6  Speech Note"
  if flatpak info "$APP_ID" >/dev/null 2>&1; then
    ok "Το Speech Note είναι ήδη εγκατεστημένο — ελέγχω για ενημερώσεις"
    flatpak update -y "$APP_ID" || warn "Δεν μπόρεσα να ενημερώσω (δεν πειράζει)"
  else
    info "Κατέβασμα Speech Note (αρκετά MB, κάνε λίγη υπομονή)..."
    # Αν το Flatpak υπάρχει ήδη σε system επίπεδο με flathub, δοκίμασε κι αυτό
    flatpak install --user -y flathub "$APP_ID" \
      || flatpak install -y flathub "$APP_ID"
    ok "Εγκαταστάθηκε το Speech Note"
  fi
}

# ---------- 3. X11 override (για να δουλεύει το πρόχειρο) -------------------
apply_override() {
  step "3/6  Λειτουργία X11 για το Speech Note"
  info "Σε Wayland, μια εφαρμογή στο παρασκήνιο δεν μπορεί πάντα να γράψει στο"
  info "πρόχειρο. Κόβουμε στο Speech Note την πρόσβαση στο Wayland ώστε να τρέχει"
  info "μέσω XWayland. Το υπόλοιπο σύστημα μένει κανονικά σε Wayland."
  flatpak override --user --reset "$APP_ID"
  flatpak override --user --nosocket=wayland "$APP_ID"
  local d
  d=$(flatpak run --command=sh "$APP_ID" -c 'echo "$DISPLAY"' 2>/dev/null || true)
  if [[ -n "$d" ]]; then
    ok "Το Speech Note βλέπει οθόνη X11 (DISPLAY=$d)"
  else
    warn "Το Speech Note ΔΕΝ βλέπει οθόνη X11. Το πρόχειρο ίσως δεν δουλεύει"
    warn "όταν η εφαρμογή είναι ελαχιστοποιημένη. (Επαναφορά: $0 uninstall)"
  fi
}

# ---------- 4. Autostart -----------------------------------------------------
install_autostart() {
  step "4/6  Αυτόματη εκκίνηση στο login"
  mkdir -p "$(dirname "$AUTOSTART_FILE")"
  cat >"$AUTOSTART_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=Speech Note
Comment=Τοπική αναγνώριση φωνής (υπαγόρευση)
Exec=flatpak run $APP_ID
Icon=$APP_ID
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=5
EOF
  ok "Δημιουργήθηκε: $AUTOSTART_FILE"
}

# ---------- 5. Συντόμευση GNOME ----------------------------------------------
# Βρίσκει (ή φτιάχνει) slot custom-keybinding χωρίς να πειράξει τις δικές σου.
install_shortcut() {
  step "5/6  Συντόμευση πληκτρολογίου $SHORTCUT_KEY_HUMAN"
  if ! is_gnome; then warn "Όχι GNOME — παραλείπεται."; return; fi

  local list path p cmd i
  list=$(gsettings get "$MK_SCHEMA" custom-keybindings)
  path=""

  # Υπάρχει ήδη δική μας;
  for p in $(list_paths); do
    cmd=$(gsettings get "$MK_ITEM_SCHEMA:$p" command 2>/dev/null || true)
    if [[ "$cmd" == *"$APP_ID"* ]]; then path="$p"; break; fi
  done

  if [[ -z "$path" ]]; then
    i=0
    while [[ "$list" == *"$MK_BASE/custom$i/"* ]]; do i=$((i + 1)); done
    path="$MK_BASE/custom$i/"
    local newlist
    newlist=$(python3 -c 'import ast,sys
s=sys.argv[1].replace("@as ","")
l=ast.literal_eval(s); l.append(sys.argv[2]); print(str(l))' "$list" "$path")
    gsettings set "$MK_SCHEMA" custom-keybindings "$newlist"
  fi

  gsettings set "$MK_ITEM_SCHEMA:$path" name    "$SHORTCUT_NAME"
  gsettings set "$MK_ITEM_SCHEMA:$path" command "$SHORTCUT_CMD"
  gsettings set "$MK_ITEM_SCHEMA:$path" binding "$SHORTCUT_KEY"
  ok "Συντόμευση: $SHORTCUT_KEY_HUMAN → $SHORTCUT_CMD"
}

# ---------- Εκκίνηση εφαρμογής -----------------------------------------------
launch_app() {
  flatpak kill "$APP_ID" >/dev/null 2>&1 || true
  sleep 1
  nohup flatpak run "$APP_ID" >/dev/null 2>&1 &
  disown || true
  sleep 3
}

# ---------- 6. Οδηγός ρυθμίσεων μέσα στην εφαρμογή ---------------------------
guide_gui() {
  step "6/6  Ρυθμίσεις μέσα στο Speech Note (με κλικ)"
  info "Ανοίγω το Speech Note. Ακολούθησε τα βήματα — το script περιμένει."
  launch_app

  echo
  echo "  ${B}── Βήμα Α: Κατέβασμα ελληνικού μοντέλου ──${N}"
  info "1. Πάτα το κουμπί ${B}Languages${N} (διαχείριση γλωσσών/μοντέλων)."
  info "2. Βρες ${B}Ελληνικά / el${N} → καρτέλα ${B}Speech to Text${N}."
  info "3. Θα δεις τρεις επιλογές:"
  pick "Ελληνικά (WhisperCpp) / el   ← μπες εδώ"
  no_  "Ελληνικά (FasterWhisper)     (χωρίς επιτάχυνση σε Intel)"
  no_  "Ελληνικά (DeepSpeech ITML)   (παλιό, πολλά λάθη)"
  info "4. Μέσα στο WhisperCpp πάτα ${B}Download${N} στο:"
  pick "Large-v3 Turbo   (αν υπάρχουν παραλλαγές, προτίμησε q5/q8)"
  no_  "Tiny / Base / Small   (πολλά λάθη στα ελληνικά)"
  no_  "Large-v3 (σκέτο)      (πολύ αργό σε αυτό το laptop)"
  info "5. Περίμενε να ολοκληρωθεί το κατέβασμα (~0.5–1.5 GB)."
  pause

  echo "  ${B}── Βήμα Β: Επιλογή μοντέλου ──${N}"
  info "Στην κεντρική οθόνη, κάτω στο Speech to Text, διάλεξε:"
  pick "Ελληνικά (WhisperCpp) Large-v3 Turbo"
  pause

  echo "  ${B}── Βήμα Γ: Settings → Speech to Text ──${N}"
  info "Μενού ☰ → ${B}Settings${N} → καρτέλα ${B}Speech to Text${N}:"
  pick "Audio input device: Auto (ή το μικρόφωνό σου)"
  pick "Listening mode: One sentence"
  no_  "Restore punctuation        (το Whisper βάζει μόνο του στίξη)"
  no_  "Echo mode"
  yes_ "Use note as context        (αν δεις επαναλήψεις, κλείσ' το)"
  no_  "Pause listening while processing"
  yes_ "Play tone when starting and stopping listening"
  no_  "Insert statistics"
  info "Πιο κάτω, ${B}Engine options${N} → καρτέλα ${B}WhisperCpp${N}:"
  pick "Profile: Best performance"
  no_  "Use Tiny model for automatic language detection"
  yes_ "Use hardware acceleration"
  pick "Hardware accelerator: Auto (Vulkan, 0, Intel Iris Xe)"
  info "   (Αν κολλάει: δοκίμασε 'OpenVINO, CPU' ή κλείσε την επιτάχυνση.)"
  pause

  echo "  ${B}── Βήμα Δ: Settings → Accessibility ──${N}"
  no_  "Use global keyboard shortcuts"
  info "   (Το πλήκτρο το χειρίζεται το GNOME. Αν βγει παράθυρο"
  info "    'Add Keyboard Shortcuts', πάτα ${B}Cancel${N}.)"
  yes_ "Allow external applications to invoke actions   ← ΑΠΑΡΑΙΤΗΤΟ"
  yes_ "Toggle behavior for actions"
  pause

  echo "  ${B}── Βήμα Ε (προαιρετικό): Settings → User Interface ──${N}"
  info "Αν υπάρχει επιλογή για ${B}system tray${N} icon, ενεργοποίησέ την,"
  info "για να μένει στο παρασκήνιο όταν κλείνεις το παράθυρο."
  pause
}

# ---------- Τελική δοκιμή ----------------------------------------------------
final_test() {
  step "Δοκιμή"
  info "1. Ελαχιστοποίησε το Speech Note (ΜΗΝ το κλείσεις)."
  info "2. Άνοιξε έναν browser ή επεξεργαστή κειμένου."
  info "3. Πάτα ${B}$SHORTCUT_KEY_HUMAN${N} → ακούς ήχο → μίλα."
  info "4. Περίμενε την ειδοποίηση 'Text copied to clipboard!'"
  info "5. Πάτα ${B}Ctrl+V${N}."
  echo
  info "Τιπς:"
  info " • Μην ξαναπατάς τη συντόμευση όσο επεξεργάζεται (θα την ακυρώσει)."
  info " • Στη μπαταρία είναι πιο αργό — βάλε power profile 'Performance'."
  info " • Κάνε backup τώρα που όλα δουλεύουν:  $0 backup"
}

# ---------- Backup / Restore -------------------------------------------------
do_backup() {
  local out="${1:-$HOME/speechnote-backup-$(date +%Y%m%d).tar.gz}"
  [[ -d "$APP_DATA" ]] || die "Δεν βρέθηκαν δεδομένα στο $APP_DATA"
  step "Backup ρυθμίσεων + μοντέλων"
  flatpak kill "$APP_ID" >/dev/null 2>&1 || true
  info "Μέγεθος: $(du -sh "$APP_DATA" | cut -f1) — περίμενε..."
  tar -czf "$out" -C "$HOME/.var/app" "$APP_ID"
  ok "Αποθηκεύτηκε: $out ($(du -h "$out" | cut -f1))"
  info "Κράτα το σε USB/cloud για την επόμενη εγκατάσταση."
}

do_restore() {
  local in="${1:-}"
  [[ -n "$in" && -f "$in" ]] || die "Δώσε υπαρκτό αρχείο backup: $0 restore <αρχείο>"
  step "Επαναφορά backup"
  flatpak kill "$APP_ID" >/dev/null 2>&1 || true
  if [[ -d "$APP_DATA" ]]; then
    mv "$APP_DATA" "$APP_DATA.old-$(date +%s)"
    warn "Τα τρέχοντα δεδομένα μετακινήθηκαν σε $APP_DATA.old-*"
  fi
  mkdir -p "$HOME/.var/app"
  tar -xzf "$in" -C "$HOME/.var/app"
  ok "Επαναφέρθηκαν ρυθμίσεις και μοντέλα"
}

# ---------- Έλεγχος ----------------------------------------------------------
do_check() {
  step "Έλεγχος εγκατάστασης"
  local errors=0
  if command -v flatpak >/dev/null; then ok "Flatpak"; else fail "Λείπει το Flatpak"; errors=1; fi
  if flatpak info "$APP_ID" >/dev/null 2>&1; then ok "Speech Note εγκατεστημένο"
  else fail "Λείπει το Speech Note"; errors=1; fi
  if flatpak override --user --show "$APP_ID" 2>/dev/null | grep -q '!wayland'; then
    ok "Override X11 (nosocket=wayland)"
  else fail "Λείπει το override X11"; errors=1; fi
  if [[ -f "$AUTOSTART_FILE" ]]; then ok "Autostart"; else warn "Δεν υπάρχει autostart"; fi
  if is_gnome; then
    local p found=0
    for p in $(list_paths); do
      if gsettings get "$MK_ITEM_SCHEMA:$p" command 2>/dev/null | grep -q "$APP_ID"; then
        found=1
        ok "Συντόμευση GNOME: $(gsettings get "$MK_ITEM_SCHEMA:$p" binding)"
      fi
    done
    [[ $found -eq 1 ]] || { fail "Λείπει η συντόμευση GNOME"; errors=1; }
  fi
  if pgrep -f "$APP_ID" >/dev/null; then ok "Το Speech Note τρέχει"
  else warn "Το Speech Note δεν τρέχει τώρα (η συντόμευση θέλει να τρέχει)"; fi
  echo
  info "Θυμήσου: μέσα στην εφαρμογή, Settings → Accessibility →"
  info "'Allow external applications to invoke actions' πρέπει να είναι ✔."
  [[ $errors -eq 0 ]] && ok "Όλα καλά!" || warn "Τρέξε: $0 install"
}

# ---------- Απεγκατάσταση ----------------------------------------------------
do_uninstall() {
  step "Αφαίρεση ρυθμίσεων"
  flatpak kill "$APP_ID" >/dev/null 2>&1 || true
  flatpak override --user --reset "$APP_ID" 2>/dev/null && ok "Αφαιρέθηκε το override X11" || true
  rm -f "$AUTOSTART_FILE" && ok "Αφαιρέθηκε το autostart"
  if is_gnome; then
    local list p keep=()
    list=$(gsettings get "$MK_SCHEMA" custom-keybindings)
    for p in $(list_paths); do
      if gsettings get "$MK_ITEM_SCHEMA:$p" command | grep -q "$APP_ID"; then
        gsettings reset-recursively "$MK_ITEM_SCHEMA:$p" || true
      else keep+=("$p"); fi
    done
    local newlist
    newlist=$(python3 -c 'import sys; print(str(sys.argv[1:]))' "${keep[@]}")
    gsettings set "$MK_SCHEMA" custom-keybindings "$newlist"
    ok "Αφαιρέθηκε η συντόμευση"
  fi
  if ask_yn "Να απεγκατασταθεί και η εφαρμογή μαζί με τα μοντέλα;"; then
    flatpak uninstall -y --delete-data "$APP_ID" || flatpak uninstall -y "$APP_ID"
    ok "Απεγκαταστάθηκε το Speech Note"
  fi
}

# ---------- Κύριο --------------------------------------------------------------
do_install() {
  local restore_file=""
  if [[ "${1:-}" == "--restore" ]]; then restore_file="${2:-}"; fi
  FIRST_FLATPAK=0

  echo "${B}Speech Note — εγκατάσταση ελληνικής υπαγόρευσης${N}"
  preflight
  install_flatpak
  install_app
  apply_override
  install_autostart
  install_shortcut

  if [[ -n "$restore_file" ]]; then
    do_restore "$restore_file"
    step "Έλεγχος μέσα στην εφαρμογή"
    info "Ανοίγω το Speech Note. Έλεγξε ότι στο Settings → Accessibility:"
    yes_ "Allow external applications to invoke actions"
    no_  "Use global keyboard shortcuts"
    launch_app
    pause
  else
    guide_gui
  fi

  final_test
  if [[ $FIRST_FLATPAK -eq 1 ]]; then
    echo
    warn "Επειδή εγκαταστάθηκε τώρα το Flatpak, κάνε μια επανεκκίνηση"
    warn "για να εμφανίζεται το Speech Note στο μενού εφαρμογών."
  fi
  echo; ok "${B}Τέλος!${N}"
}

case "${1:-}" in
  install)   shift; do_install "$@" ;;
  backup)    shift; do_backup "$@" ;;
  restore)   shift; do_restore "$@" ;;
  check)     do_check ;;
  uninstall) do_uninstall ;;
  *)
    sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'
    exit 1 ;;
esac
