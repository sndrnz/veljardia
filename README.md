<img src="assets/icon.png" width="64" height="64" alt="">

# veljardia

Created in [T3 Code](https://t3.codes).

## Ardia profile apps for Velja

`./generate.sh` asks Ardia for its profiles and builds one `Ardia (<profile>).app` per profile
in `~/Applications/Veljardia`. Each app opens the links it receives in that profile, so Velja can list
it as a browser or use it as a rule target.

```bash
./generate.sh               # build or update the apps in ~/Applications/Veljardia
./generate.sh -n            # dry run: show what would be built or removed
./generate.sh -o ~/Apps     # put them somewhere else
./generate.sh --no-prune    # keep apps for profiles that were deleted or renamed
```

- Needs Ardia running and its `ardia` CLI (`~/.local/bin/ardia`, or set `ARDIA_CLI`). The
  script reads the profiles with `ardia call profiles.list`, and the apps open links with
  `ardia call` too: the front window switches to the profile and the link opens in a new tab.
  With no window open, the app opens a new one in that profile.
- Opening an app on its own (Finder, Raycast, the Dock) switches Ardia's front window to
  that profile and brings Ardia forward, without opening a tab.
- Run it again whenever you add, rename or delete a profile. Unchanged apps are skipped.
- Apps target a profile by its ID, so a renamed profile keeps working even before you rerun.
- Each app's icon is Ardia's icon as Finder shows it (including a custom icon picked in
  Ardia's settings) with a badge in the profile's theme gradient and icon, as set in Ardia
  (`ardia call profiles.list`). The script rebuilds them when you change any of those, or
  the system's icon style. If Finder or Velja keep showing an old icon, restart them.
- If the CLI fails, the app still opens the link in Ardia, just without choosing a profile.
- Logs go to `~/Library/Logs/ArdiaProfileOpener.log`.
- The app source is in `src/main.swift`, the icon renderer in `src/make-icon.swift`.
