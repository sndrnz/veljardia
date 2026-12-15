<img src="assets/icon.svg" width="64" height="64" alt="">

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

- Run it again whenever you add, rename or delete a profile. Unchanged apps are skipped, so
  macOS won't ask again for permission to control Ardia.
- Apps target a profile by its ID, so a renamed profile keeps working even before you rerun.
- Each app asks once for permission to control Ardia. Click Allow.
- Logs go to `~/Library/Logs/ArdiaProfileOpener.log`.
- The app source is in `src/main.swift`.
