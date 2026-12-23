FLAVOR=com.jdan.kanban.board COLS=100 ROWS=15

setup() {
  cat > "$DEMO/launch.md" <<'MD'
# Launch plan

## Todo

- [ ] Write the announcement post and get it reviewed
- [ ] Fix the login bug
  Seen on Safari only.
- [ ] Update the screenshots

## Doing

- [ ] Record a two-minute demo video
- [ ] Test the installer on a clean machine
  Try an older version of macOS too.

## Done

- [x] Pick a name
- [x] Register the domain
- [x] Set up the mailing list
MD
  echo "{\"path\":\"$DEMO/launch.md\"}"
}

pose() { keys right; }
