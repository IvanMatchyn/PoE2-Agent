---
name: update-build
description: Update the saved copy of the user's PoE2 character in builds/ from their live character (via Path of Building's last import), a PoB export code, a pobb.in link or a saved PoB build, so damage tests use their real gear, tree and skills. Use when the user says they changed gear/tree/skills or asks to refresh/sync/update their build.
argument-hint: "[character name | PoB code | pobb.in link | path to .xml]"
---

# Update the user's build for headless PoB calculations

Goal: `builds/<CharacterName>.xml` in the project matches the character as it is now in the game.
All paths below are relative to the project root (the folder with CLAUDE.md).
Works for any character and any number of characters: each gets its own `builds/<CharacterName>.xml`.
PoB app folder: `%APPDATA%\Path of Building Community (PoE2)` (written `$POB_APP` below).

Arguments: `$ARGUMENTS`

## 1. Pick the source

- **Empty, or a character name** → the live character, through PoB's API dump (step 2a).
- **A PoB export code** (long base64-like string) → step 2b.
- **A `pobb.in/<id>` link** → download `https://pobb.in/<id>/raw` with curl (that's the export code), then step 2b.
  For other build sites (poe.ninja, pastebin), get the raw export code the same way and say which URL was used.
- **A path to a `.xml`, or the name of a build saved in PoB**
  (`%USERPROFILE%\Documents\Path of Building (PoE2)\Builds\`) → copy it to `builds\<name>.xml` and go to step 3.

## 2a. From the live character (default)

PoB writes the raw response from the official PoE API to `$POB_APP\poe_api_response.json`
each time it downloads something. This needs no login from Claude: the user's PoB app has the token.

   (PoB writes it to its working folder, normally `$POB_APP`; if it's not there, search
   `%APPDATA%` and `%LOCALAPPDATA%` for it. After login PoB first writes the character list there
   (`{"characters": [...]}`); only clicking an Import button writes the character.)
1. Check that file: when was it last changed, and does it contain `"character"` with
   `"equipment"` and `"passives"`? (Read it with PowerShell `ConvertFrom-Json` and print
   `.character.name`, `.level`, `.class`, `.league`. Don't print the whole file: it's large.)
2. If it's missing, holds the character list instead of a character, belongs to another
   character than the one asked for, or is older than the user's last change, tell the user to:
   open PoB (PoE2) → **Import/Export Build** tab → log in if asked → choose league and character →
   click **Import passive tree and jewels** or **Import items and skills** (either one downloads the whole character).
   They don't need to save the build in PoB. Then wait for them to confirm, and check again.
3. Copy it to `builds\_api\<CharacterName>.json` (keeps a history-free snapshot for later comparison).
4. Run from `pob\src`:
   `..\runtime\luajit.exe ..\..\tools\pob_import.lua ..\..\builds\_api\<CharacterName>.json ..\..\builds\<CharacterName>.xml`
   If the XML already exists, the import goes on top of it, so config options, main skill choice
   and skill-group settings are kept. Before overwriting, copy the old file to
   `builds\<CharacterName>.prev.xml` so the change can be compared.

## 2b. From a PoB export code

`.\tools\pob-decode.ps1 -Code "<code>" -Out builds\<name>.xml` (copy the old file to `.prev.xml` first).
The code carries its own config, so the config in the old file is replaced.
Read `<Build className= ascendClassName= level=>` from the XML to name it if the user didn't.

## 3. Check and report

1. Run `..\runtime\luajit.exe ..\..\tools\pob_calc.lua ..\..\builds\<name>.xml` (and the `.prev.xml`, if any) from `pob\src`.
2. Report briefly: character, level, class/ascendancy, league; main skill as PoB picked it;
   FullDPS / CombinedDPS, Life, ES, EHP, resistances; and what changed since `.prev.xml`.
3. Check the things that make numbers wrong, and ask the user about them:
   - Is the main skill the one they actually use? (The import guesses it. Change `mainSocketGroup`
     in `<Build>` or the skill setup in the XML if not.)
   - Config: enemy type (`enemyIsBoss`), charges, buffs, ailments on the enemy, etc. Defaults rarely
     match real play. Changes the user asks for go into the `<Config>` → `<ConfigSet>` `<Input>`
     elements; they are kept on later updates from the live character.
   - Uncapped resistances or other warnings PoB printed.

## Notes

- If the import errors out, show the error and the PoB version (`pob\manifest.xml`); the
  installed PoB app and `pob\` should be on the same version (see CLAUDE.md).
- Never ask for or handle the user's PoE password or OAuth token: only PoB logs in.
