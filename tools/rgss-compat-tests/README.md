# rgss_compat tests (Pokémon Uranium on mkxp-z)

Tests for `packaging/mkxp-z/preload/rgss_compat.rb` with the real scripts and
data of a game, under Ruby 3.1 (the Ruby of mkxp-z), on the PC.

Game files are not in the repo. Set up a work folder `$D`:

```sh
D=/path/to/work; mkdir -p $D/in $D/data $D/tools
cp <SD>/Roms/RPGMaker/pokemon-uranium/Uranium.rgssad $D/in/
cp tools/rgss-compat-tests/* $D/tools/
cp packaging/mkxp-z/preload/rgss_compat.rb $D/tools/
cp .cache/mkxp-z-src/scripts/preload/win32_wrap.rb $D/tools/
python3 -I $D/tools/rgssad.py $D/in/Uranium.rgssad Data/Scripts.rxdata $D/Scripts.rxdata
python3 -I $D/tools/rgssad.py $D/in/Uranium.rgssad Data/dexdata.dat  $D/data/dexdata.dat
python3 -I $D/tools/rgssad.py $D/in/Uranium.rgssad Data/messages.dat $D/data/messages.dat
```

Run one test: `docker run --rm -v $D:/u ruby:3.1-slim ruby /u/tools/<test>.rb`

| Test | Checks |
|---|---|
| `cache_test.rb` | all scripts compile after the preload; Essentials BitmapCache (Thread.critical); TEMP paths |
| `input_test.rb` | GetAsyncKeyState input from the gamepad (trigger once, hold, release) with Uranium's Input module |
| `linker_test.rb` | Marshal.load from StringInput; RGSS Linker; FmodEx falls back to RGSS Audio |
| `data_test.rb` | StringInput#getc bytes on dexdata.dat; messages.dat loads |
| `screen_test.rb` | Settings script resizes the screen to DEFAULTSCREENWIDTH x HEIGHT |
| `bytes_test.rb` | Ruby 1.8 byte index (`read(1)[0]`, `rstr[0]==0xFB`): all scripts compile, prints each changed line, AudioUtilities play time of a real OGG (copy one from the game's `Audio/BGM` to `$D/audio/t.ogg`) and of generated MP3/WAV |
| `entry_test.rb` | Essentials text entry uses the on-screen keyboard (USEKEYBOARDTEXTENTRY false) |
| `case_test.rb` | Files found whatever the case of their names (load_data, FileTest, File.open), as on Windows |
| `mapview_test.rb` | Map view 0: SynchronizedTilemap passes static autotiles (paths) to the mkxp-z Tilemap; MAPVIEWMODE 1 -> 0 |
| `controls_test.rb` | Uranium's own key config (PSystem_SetControls): every button incl. L/R (Page Up/Down), START = menu, SELECT = F5, a remapped key |
| `procreturn_test.rb` | Ruby 1.8 `return` in proc { } -> `next` (Ripper): all scripts compile, Uranium's surf handler (PField_HiddenMoves) returns instead of LocalJumpError |
| `scan.rb` | lists lines that may still use Ruby 1.8 byte semantics (`scan.rb /u/Scripts.rxdata`) |
| `check2.rb`, `show.rb`, `runtime.rb` | older helpers: preload diff per script, show script lines, word-wrap regex at runtime |

`show.rb /u/Scripts.rxdata <script> <from> <to>` prints script lines; script numbers are those in the
mkxp-z log (`054:* SpriteWindow:929`).
