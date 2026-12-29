# CLAUDE.md — Ratscal (Godot 4)

This file is the handoff context for Claude Code working autonomously in this
repository. It was compiled at the end of a long iterative session with
Claude in claude.ai that built this project's networking, game loop, and
first mini-game from scratch. Read it fully before making changes — several
sections document bugs that were already found and fixed once; re-introducing
them would be a regression, not new work.

Where this file says "VERIFIED", it means tested end-to-end with two or more
real networked game instances. Where it says "sandbox-verified", it means
Claude tested it with automated/headless Godot instances but it has not yet
been exercised in the user's real running game. Where it says "NOT VERIFIED",
treat it as unconfirmed and check before relying on it.

---

## 1. Project Overview & Theme

**Ratscal** is a Godot 4.x party game about social deception over the
phone — think a call-center/scammer aesthetic layered on party-game
mechanics (Jackbox/Mario-Party style: a sequence of short mini-games with a
shared scoreboard across a match).

- Engine: Godot 4.x (built and tested against 4.5.1 / 4.6.2).
- Multiplayer: peer-to-peer over **Epic Online Services**, via the **GD-EOS**
  GDExtension plugin (https://github.com/Daylily-Zeleen/GD-EOS, MIT
  license), EOS SDK version **1.19.0.7**.
- Visual language (graphics overhaul, 2026-10-12 — brief in
  `docs/PROMPT_GRAPHISMES.md`): lo-fi, dark and worn, desaturated except a
  red-pink accent — one strong red-pink lamp over a red rotary phone, film
  grain + vignette, pixel font (VT323) UI on near-black square panels. The
  3D rooms are still built in code: furniture is modeled from primitives,
  surfaces use CC0 textures (§8). The 3D model files are the avatars'
  (§4c): the rat and Quaternius's CC0 animation library — plus, since
  2026-11-23, three props modeled in Blender for the project (the red
  phone, its handset, the hanging lamp's shade, §8).
- The shared house (2026-10-13, §4c): a motel-corridor hall with the 8
  players' rooms around it, real doors, players visible to each other as
  standing rats. Infrastructure for mini-games; the first one played there
  is "Pair ou impair" (Game_C, §4d).
- "La radio" (Game_D, 2026-10-16, §4e): back in the standard room, the
  phone turns anonymous (secret rooms, disguised voices) — who is who?
- "La roulette russe" (Game_E, 2026-10-17, §4f): everyone in the hall, one
  revolver, one bullet; the dead go to their room. Plus, for every house
  game, the HALL VOICE (§4c): players in the hall talk live, positional,
  without the phone.
- "Le clown" (Game_F, 2026-10-17, §4g): everyone shut in their room,
  dressed as a clown — all alike but one; a real mirror to see yourself,
  the phone to compare.
- "On fait la paire" (Game_G, 2026-10-17, §4h): everyone in their room,
  name one other player on the radio; only mutual choices score.
- "Le nombre du milieu" (Game_H, 2026-10-17, §4i): everyone in their room,
  a number on the radio; closest to the average wins.
- "Le vote bienveillant" / "Le vote malveillant" (Game_I / Game_J,
  2026-10-17, §4j): everyone in the hall, vote by aiming at a rat; the
  counts float under the names; the most voted +2 / -2.
- "La patate chaude" (Game_K, 2026-10-20, §4l): everyone in their room,
  E opens ANY door in this game; a bomb with a secret fuse goes from rat
  to rat hand to hand; it goes off: -3, burnt; survivors +2.
- "Le Black Jack du rat" (Game_L, 2026-10-20, §4m): everyone in their
  room, a hand of cards on the radio, draw / stand / swap a card with
  another player (negotiated on the phone); closest to 21 wins.
- "Les chaises musicales" (Game_M, 2026-10-20, §4n): in the hall, one
  chair fewer than players; the music stops, E on a chair; the one left
  standing is out each round.
- The intro cinematic (2026-10-20, §4k, brief `docs/PROMPT_CINEMATIQUE.md`):
  30 s at the start of every match (host's lobby option), local to each
  player, skippable (hold Space): our rat loses everything at the SCAM
  CASINO, two bodybuilder rats throw him into his room, the radio says
  "win the game". GameManager's INTRO state waits for everyone.
- In-game menu (2026-10-19, owner): Escape (or O) in every scene with a
  player opens `scripts/options_overlay.gd` — REPRENDRE, QUITTER LA PARTIE
  (`NetworkManager.leave_session()`, second click to confirm; the host is
  told it ends the game for everyone), QUITTER LE JEU (second click), and
  every setting in tabs Son / Commandes / Affichage (`options_ui.gd
  make_tabs()`, the same block as the main menu's OPTIONS, which also got
  a QUITTER LE JEU button). The match doesn't pause. Escape only opens it
  when no other window is open (phone, a mini-game sheet, the dances
  wheel: they close on Escape); the lobby / scoreboard overlay doesn't
  count, the menu goes over it.
- Renamed **Ratscal** (rat + rascal, owner 2026-10-19) everywhere: titles,
  project.godot `config/name` (so user:// is now
  `%APPDATA%/Godot/app_userdata/Ratscal`; this PC's settings.cfg was
  copied over), the export (`Build_Windows/Ratscal.exe`), and the EOS ids
  (`PRODUCT_NAME` "Ratscal", `SOCKET_ID` "RatscalCall", `LOBBY_BUCKET_ID`
  "RatscalRooms"): builds from before the rename can neither see nor join
  new rooms — everyone needs the new build. Only the project FOLDER is
  still `...\Documents\scam-lines` (a path, not renamed yet).
- Playtest feedback pass (2026-10-19, first real 4-player match): the
  >1170-byte packet loss fixed (§2), rebindable keys + sensitivity
  (`Controls`, §2), Two Buttons 5 × 30 s with the couples on the bubble
  (§4), the middle number -100..100 (§4i), 16-character names, the rat
  icon on the .exe (§8), Tab scores in every game and the optional 15 s
  tutorial before each round (§3), quieter default ambience / music (§9),
  and the owner's easter egg: a player named skydream (and variants), joss
  or josselain sees the 3D world upside down (`scripts/easter_egg.gd` +
  `scripts/flip_screen.gd`, added by player_look.gd; local only, the UI
  stays the right way up so menus remain clickable).
- Playtest feedback pass #2 (2026-10-24, owner): other players' voices
  +12 dB (`VoiceChannel.VOICE_BOOST_DB`, phone + hall); the tutorial lasts
  30 s and EVERY player may vote PASSER — it's skipped at 80 %
  (`GameManager.TUTORIAL_SKIP_RATIO`, `tutorial_skips`); sound devices in
  the options (Son tab: "Sortie" / "Entrée (micro)", AudioManager
  settings `output_device` / `input_device`, applied to AudioServer);
  number fields only accept digits / minus / one comma
  (`minigame_middle.number_chars`); calls last 15 s
  (`CallManager.MAX_CALL_SECONDS`, server-ended "Temps écoulé", a
  countdown on the call strip — headless tests have no limit unless they
  set `max_call_seconds`); the intro's skip is a VOTE (the cinematic goes
  on until everyone skipped or it ends, §4k); third person during an
  emote (§4c Emotes); musical chairs: a chair during the music = out, and
  standing still during the music = out (§4n); the bomb's blast burns
  everyone within 2.5 m in the same zone (§4l). This overturns the old
  "only a player hanging up ends a call" rule (owner's choice).
- Quality-of-life pass (2026-11-16, owner picked the list; all
  sandbox-verified only, `scripts/dev/qol_test.gd`, step 3q):
  - WHO IS SPEAKING: `VoiceChannel.is_speaking(id)` (a received packet
	over `SPEAK_RMS` marks its sender for `SPEAK_HOLD_MS` 350 ms; the id is
	the one the packet came with, anonymous during La radio) → three
	dancing bars on the call strip (`scripts/voice_meter.gd`,
	`call_ui.voice_meter`) and a green "<))" above a rat's name
	(`rat_avatar._speak_label`) for the hall voice / my call.
  - RULES IN TAB: scoreboard_peek.gd has a second column with
	`GameManager.game_rules()` of the game being played / in its tutorial
	(`rules_game_id()`).
  - ROUNDS + SELECTION: the host picks 5 / 10 / 15 rounds in the lobby
	("-" / "+" next to TOURS, `GameManager.ROUND_CHOICES`,
	`request_set_rounds`, `state["total_rounds"]`, read `total_rounds()` —
	`TOTAL_ROUNDS` is only the default); the rounds and the selected
	mini-games are remembered in user://settings.cfg [game] `rounds` /
	`selected_games` (never headless).
  - "PAS RÉPONDU": `scripts/answer_reminder.gd` — a blinking band + one
	`ui_error` in the last 20 s while my answer is missing (La radio: sheet
	incomplete; Le clown, On fait la paire, Le nombre du milieu, the votes;
	Les deux boutons: the last 10 s of a manche). A new answer-type
	mini-game adds `AnswerReminder.attach(self, live_seconds_left, missing,
	text)` after `_build_hud()`.
  - DISPLAY OPTIONS: autoload `VideoSettings` (§2, §8): field of view
	60–100°, grain, vignette, glow, the lamp's shadows, vsync, max fps —
	"Affichage" tab, [video] in settings.cfg, applied live.
  - FADE: autoload `Transition` (§2): `GameManager._change_scene_everyone`
	fades to black (0.22 s out, 0.4 s in), and shows "TOUR n / N" + the
	game's name for 0.7 s when entering a mini-game.
  - ACCENTS on the remaining HUD / menu strings (TÉLÉPHONE, Décrocher,
	COOPÉRER, [Échap], HÉBERGER, EOS errors...). Internal reason codes
	("deja assis", "trop tot"...) are identifiers: unchanged.
  - SPECTATOR VIEW (§4c): the roulette's dead press V (`spectate` action)
	to watch the hall from two fixed cameras.
  - RECONNECTION (§3): a player who crashed joins the room again
	mid-match and gets their score back (by name); the menu offers
	"REVENIR DANS « code »".
- Audit + game feel pass (2026-12-29, owner: "améliore le jeu dans sa
  globalité [...] un maximum de game juice"): **§10** — read it before
  touching the UI, a mini-game's start / end, the rats or the loading. What
  was found and why: `docs/AUDIT_2026-12.md`; mini-game ideas for the owner
  to pick from: `docs/IDEES_MINIJEUX.md`.
- Second pass the same day (owner): points counted like Balatro (effects only),
  pushing the others (C), five more mini-games (Game_N to Game_R): **§11**.
- Topology: always **host-as-player** (a "listen server"). There is no
  working dedicated-server mode currently — see §6.

---

## 2. Networking & Authentication Architecture

### Plugin
- `res://addons/gd-eos/` — GD-EOS GDExtension. Windows + Linux binaries only
  (macOS/Android/iOS were stripped to save space; re-download the full
  release from the repo above if those platforms are ever needed).
- No Project Settings "enable plugin" step — GDExtensions load automatically
  once `gd-eos.gdextension` is present. Restart the editor after first adding
  it.

### Credentials
- `res://.env` (gitignored, NOT committed) holds `PRODUCT_ID`, `SANDBOX_ID`,
  `DEPLOYMENT_ID`, `CLIENT_ID`, `CLIENT_SECRET`, `ENCRYPTION_KEY`. Read at
  runtime by `NetworkManager._cfg()`. Fallback consts in the script are
  intentionally empty — if `.env` is missing, EOS init fails loudly with a
  clear error rather than silently using placeholder values.
- **Exports**: `.env` is not a Godot resource, so the Windows preset lists
  it in `include_filter=".env"` (export_presets.cfg) — without that, the
  exported .exe has no credentials and EOS init fails. The credentials end
  up readable inside the .pck; that's inherent to any EOS game client, so
  keep the portal's client policy a minimal game-client one. Init/login
  failures are kept in `NetworkManager.last_login_error` and shown on
  main.gd's boot screen (they used to hang it silently).

### Authentication
- **Default path, used by all real players**: `EOSConnect` anonymous
  "device ID" login — no Epic account, no browser popup. This is what
  `NetworkManager.login_async()` does when its dev-auth fields are empty.
- **`EOSAuth` / Epic-account login exists ONLY as a local-testing escape
  hatch**, not a real player path. It is used when
  `NetworkManager.dev_auth_token_override` is non-empty, or when
  `--dev-auth-id=` / `--dev-auth-token=` command-line flags are present
  (checked in both `OS.get_cmdline_args()` and `OS.get_cmdline_user_args()` —
  Godot's "Customize Run Instances > Launch Arguments" field does not
  reliably land in the latter, so both are checked).
- If using the EOSAuth path: it requires Epic's **Dev Auth Tool**
  (`Tools/EOS_DevAuthTool.exe` in the full EOS SDK download — a separate
  download from GD-EOS) and, for an **unreleased** product, the test Epic
  account must be added as an organization member or to a **Player Group**
  in the Developer Portal, or login is rejected with "you don't have access
  to use this application." Scope requested is `AS_BasicProfile` only — do
  not add `AS_FriendsList`/`AS_Presence`, they require portal permissions
  this project doesn't need and aren't used anywhere in the code.

### ⚠️ Known dead end — do not re-attempt
EOS's anonymous device-id credential is cached **per Windows user profile**,
not per Godot process (confirmed directly from Epic's own Connect interface
docs: "stored locally in the keychain of the currently logged-in player of
the local device"). An earlier attempt to isolate it via
`EOSPlatform_Options.cache_directory` keyed on the OS process id (there's
still a vestigial `UNIQUE_CACHE_PER_PROCESS` const in `network_manager.gd`)
**did not work** — two instances on one PC still got the identical device id
and Product User ID even with different cache directories. If local
multi-identity testing is needed again, use one of:
1. **Separate Windows user accounts** (what this project actually uses —
   see "Testing Workflow" below), or
2. The Dev Auth Tool path above, accepting its Developer Portal setup cost.

### Testing Workflow (current, working approach)
- The project lives at a **shared/public path**
  (`C:\Users\Public\Documents\scam-lines`), not inside any one user's private
  `Documents` folder — Windows profiles are private by default, so a second
  Windows user account couldn't open a project under the first user's
  `Documents` otherwise.
- Host: log in as the normal Windows user, open the project, click
  "Héberger".
- Client: Start menu → account icon → **Switch account** (NOT "Sign out" —
  that would kill the host's session; Switch keeps it running in the
  background) → log into `TestPlayer2` → open the same shared project path
  → "Rejoindre" with the same room code.
- Both instances leave the "Dev Auth Token" field blank — plain anonymous
  `EOSConnect` login, since each Windows profile now gives a distinct device
  identity on its own.
- `res://scripts_extra/eos_diagnostic.gd` + `.tscn` exist as a standalone
  scene (open it directly, F6 "Run Current Scene") that checks the
  GDExtension loaded, prints which `.env` values were picked up (masked),
  and attempts a real login — useful first stop when something's not
  working, without needing a full host/join cycle to isolate login problems.

### Autoloads (Project Settings → Autoload)
In dependency order:
1. `NetworkManager` — `res://autoloads/network_manager.gd`
2. `CallManager` — `res://autoloads/call_manager.gd`
3. `VoiceChannel` — `res://autoloads/voice_channel.gd`
4. `GameManager` — `res://scripts/game_manager.gd`
5. `WindowMode` — `res://autoloads/window_mode.gd`: the game starts
   fullscreen (`display/window/size/mode=3`, borderless), F11 toggles
   fullscreen / windowed (owner's request 2026-10-12). Windowed dev
   harnesses (screenshot_ui, perf_scenes) call `WindowMode.force_windowed()`
   so their captures and timings stay at 1152x648.
6. `AudioManager` — `res://autoloads/audio_manager.gd` (2026-10-13): every
   sound setting, the music, the phone's sounds, the interface clicks, the
   match jingles (§9).
7. `Controls` — `res://autoloads/controls.gd` (2026-10-19): every key is
   an InputMap action registered here (`ACTIONS`: move_*, interact,
   phone_answer, phone_hangup, shoot_self, scoreboard, emotes (Ctrl, the
   wheel), emote_grid (H, the grid), options,
   fullscreen, skip_cinematic — Space, held 1 s in the intro, §4k),
   rebindable in the options' "Commandes" tab
   (`scripts/controls_ui.gd`), plus mouse sensitivity / invert Y; saved in
   user://settings.cfg [controls]. **Code reads actions, never keycodes**
   (`event.is_action_pressed("interact")`); only Escape stays fixed. The
   dev tests send keycode events (KEY_E, KEY_F...), which match the default
   bindings. Text that names a key uses `Controls.key_name(action)`
   (player_look.gd rewrites every "Appuyez sur E" prompt with it).
   `spectate` (V, 2026-11-16): the house's spectator view (§4c).
8. `VideoSettings` — `res://autoloads/video_settings.gd` (2026-11-16):
   the "Affichage" options (`DEFAULTS`: fov 75, grain, vignette, glow,
   shadows, vsync, max_fps 0), [video] in user://settings.cfg, defaults
   headless. `set_setting()` applies at once: the player's camera (group
   `"player_camera"`, player_look.gd reads `fov()` in `_ready`), DecorKit's
   ONE screen-effect material (`DecorKit.screen_fx_material()`), every
   WorldEnvironment (group `"world_env"`, `DecorKit.add_environment`), the
   hanging lamp's shadow (group `"shadow_lamp"`; in the house
   `house.refresh_visibility` decides: `n == me and VideoSettings.shadows()`).
9. `Transition` — `res://autoloads/transition.gd` (2026-11-16): the fade
   around the match's scene changes. `change_scene(path, title, subtitle)`;
   a second call while fading out retargets it; `cancel()` (called by
   `NetworkManager.leave_session`) drops a pending change. `enabled` is
   false headless (tests change scene at once) and screenshot_ui /
   perf_scenes turn it off. **GameManager is the only caller**; a scene
   change that must be instant keeps `change_scene_to_file`.
10. `Juice` — `res://autoloads/juice.gd` (2026-12-29): every shared game
   feel effect (§10). Cosmetic, local, headless-safe (`counts` for tests).

### ⚠️ EOS drops packets over 1170 bytes — FragmentingPeer
Found in the host log of the first real 4-player match (2026-10-19):
`Failed to send packet. Packet size exceeds limits.` (GD-EOS
`EOSMultiplayerPeer::_put_packet`). GD-EOS does NOT split big packets: they
are LOST, reliable or not. GameManager's state carries the match history,
so after a few rounds its broadcast stopped reaching the clients — stale
scoreboards, and the final results only ever showed on the host. Fix, for
every RPC at once: `scripts/net/fragmenting_peer.gd`, a
MultiplayerPeerExtension wrapping the real peer (`NetworkManager.use_peer()`
installs it — host_game_async / join_game_async AND every dev test's ENet
peer, so tests run the game's stack; `NetworkManager.raw_peer()` = the
peer under it). Packets ≤ 1100 bytes pay 1 header byte; bigger ones are
cut into reliable pieces `[1][msg u32][index u16][count u16]` and put back
together by index. `stats` = split / joined / pieces (tests).
`scripts/dev/test_three.sh` (step 13): host + 2 clients, a CLIENT↔CLIENT
call relayed by the host (each side measures the other's test tone) and a
2.2 KB FINAL_RESULTS state that must reach both clients whole.
The owner also reported "A talks to B, B to C, but A can't talk to C";
the host-side relay counters in that log looked healthy and the 3-instance
test passes over ENet — not reproduced on EOS yet (§7).

### NetworkManager — key API
- `players: Dictionary` — peer_id(int) → `{"name": String, "room": int}`,
  kept in sync across all peers via `_sync_player_list` RPC.
- `login_async() -> bool` — idempotent; called once automatically from
  `_ready()` (fire-and-forget) so login is usually already done by the time
  the menu shows, and again (safely, no-op if already done) by host/join.
- `host_game_async(room_code: String) -> Error` — creates an EOS lobby
  (`LPL_PUBLICADVERTISED` + `enable_join_by_id = true`, so it's both
  listable AND joinable by typed code), starts an `EOSMultiplayerPeer`
  server. Host always ends up as peer 1.
- `join_game_async(room_code: String) -> Error` — joins by lobby id
  directly (no search round-trip needed for this path), resolves the lobby
  owner's product user id, connects as client.
- `search_rooms_async() -> Array` — returns open rooms as
  `[{"id": String, "members": int, "max_members": int}, ...]` for the lobby
  browser UI.
- `use_peer(peer)` / `raw_peer()` — see the FragmentingPeer section above.
- `leave_session(reason := "")` (2026-10-19) — leave the game WITHOUT
  quitting: leaves the EOS lobby (the host destroys it), closes the peer,
  back to `OfflineMultiplayerPeer`, clears `players`, resets CallManager
  (`reset_session()`) and GameManager (`reset_session()`), loads
  main.tscn, which shows `last_leave_reason` once. Called by the in-game
  menu's QUITTER LA PARTIE and, deferred, on `server_disconnected` (the
  host left: every client is sent back with a reason — before, they stayed
  stuck in a dead room). `in_session()`. Tested by `test_leave.sh` (step
  14 of check_project.sh: the client leaves through Escape + confirm,
  joins again, then the host leaves and the client lands on the menu).
- `MAX_NAME_LENGTH := 16`, `clean_name(raw)` — the server truncates /
  trims every submitted name (`_register_player`); main.gd's field has the
  same `max_length`.
  The name is remembered between sessions: main.gd saves it on every
  keystroke (cleaned, not when empty) to user://settings.cfg [player] name
  and fills the field with it at launch (2026-10-19, owner).
- `SOCKET_ID := "RatscalCall"` — **must stay alphanumeric only** (see §6,
  item 2). This is the EOS P2P "port"; it just needs to match on both ends,
  which a constant does trivially.
- `NetworkManager.players` + `multiplayer.is_server()` / peer id `1` is the
  entire authority model — there is no separate "who is host" concept
  anywhere else in the codebase.
- `scripts/server.gd` (old headless dedicated-server launcher) is **not**
  updated for EOS and does not work against the current `NetworkManager`
  API. Parked, not deleted, in case dedicated-server support is revisited.

---

## 3. Core Gameplay Loop (GameManager)

`res://scripts/game_manager.gd`, pure state/logic, **no UI code at all** —
mirrors `CallManager`'s existing shape (server-authoritative dict, broadcast
RPC, client-side mirror).

### State machine
	MatchState enum: LOBBY, GAME_ROUND, SCOREBOARD, FINAL_RESULTS, TUTORIAL, INTRO

- `LOBBY` — players are in `room.tscn`; host picks mini-games from the pool
  and starts the match once `MIN_PLAYERS` is met.
- `INTRO` (2026-10-20, appended after TUTORIAL for the same reason) — when
  `state["intro"]` is on (host's checkbox "Cinématique d'intro (30 s)" next
  to the tutorial's, `request_set_intro`, remembered in [game] intro, OFF
  headless like the tutorial), DÉMARRER sends everyone to `INTRO_SCENE`
  (`scenes/intro_cinematic.tscn`, §4k) instead of the first round. Each
  player's cinematic sends `request_intro_done()` when it ends or is
  skipped (`_rpc_intro_done`, any_peer + call_local, kept in
  `state["intro_done"]`); the server calls `_srv_end_intro()` →
  `_srv_advance_to_next_round()` (so the tutorial, if on: then it changes
  everyone to room.tscn itself) once every player of
  `NetworkManager.players` is in the list (`_srv_check_intro`, also on
  `player_list_changed`: someone leaving), or after
  `intro_safety_seconds` (INTRO_SECONDS 30 + INTRO_MARGIN_SECONDS 12; tests
  shorten it). `intro_seconds_left` is synced as a duration,
  `intro_progress()` = [done, players] for the wait screen. A client
  stuck in room.tscn during INTRO sees "CINÉMATIQUE — En attente..."
  (game_ui.gd `_draw_intro_wait`).
- `TUTORIAL` (2026-10-19, appended last so the other values keep their
  numbers) — when `state["tutorial"]` is on (host's checkbox in the lobby,
  `request_set_tutorial`, remembered in user://settings.cfg [game]; headless
  runs always start with it OFF so the tests aren't slowed), each round
  starts with `TUTORIAL_SECONDS` (30 since 2026-10-24) in room.tscn: game_ui.gd's
  `_draw_tutorial()` shows the next game's icon, name and
  `MINIGAME_RULES[id]` lines, a countdown (`tutorial_seconds_left`, synced
  as a duration) and PASSER for everyone (`request_skip_tutorial` = a vote,
  `state["tutorial_skips"]`; the round starts at `tutorial_skips_needed(n)`
  = ceil(80 % of n) votes). The
  server's `_process` then calls `_srv_begin_round()` (GAME_ROUND + scene
  change). **A new mini-game needs its MINIGAME_RULES entry**, and changing
  a game's rules means updating its lines.
- `GAME_ROUND` — scene is switched (via `change_scene_to_file`) to whichever
  mini-game's `.tscn` is next.
- `SCOREBOARD` — scene switches **back to `room.tscn`** (see critical note
  below), overlay shows round + cumulative scores, host advances.
- `FINAL_RESULTS` — same scene as Scoreboard (no extra scene change needed),
  the full-screen RECAP (`scripts/recap_ui.gd`, owner's request and
  references 2026-10-17): one page per round played — the game's icon
  and name, "Tour n / N", every player (badge = initial on a coloured
  square, same order on every page) with their running total and that
  round's points as blocks popping out one by one (gold gains, red losses,
  `MAX_BLOCKS` 12 then "+67"), what scored bottom right
  (`GameManager.MINIGAME_REASONS`: "+5 A SURVÉCU") — pages advance by
  themselves, or with < > / the arrow keys / CLASSEMENT; the last page is
  the final ranking with the host's "Retour au lobby" (resets to `LOBBY`).
  Local to each peer (built from the synced `state["history"]`).

- Tab (held), every scene: `scripts/scoreboard_peek.gd`, the match
  totals before this round AND (owner 2026-10-25) "VOIX DES JOUEURS": a
  slider per other player, 0..200 % (0 = muet), with - / + — my own mix,
  `VoiceChannel.set_peer_volume(peer, factor)`, applied to that player's
  phone line and hall voice (`_apply_peer_volumes`, on top of
  VOICE_BOOST_DB), saved BY NAME in user://settings.cfg [voice_volumes]
  (peer ids change per session). Interactive while held (in
  player_look.gd's `_is_ui_open()`: cursor shown, camera frozen; full-rect
  STOP); release = gone. In room.tscn Tab first hides the lobby overlay
  (game_ui.gd), the panel shows while that overlay is hidden. Not applied
  to La radio's anonymous line (no name there).
  Since 2026-11-16 a second column shows the RULES of the mini-game being
  played or in its tutorial (`rules_game_id()`, `_build_rules()`).
- `request_state()`: game_ui.gd asks the server for its state again when a
  client enters room.tscn (insurance against a lost broadcast).

### Reconnection (2026-11-16)
- A player whose game crashed / lost the connection joins the same room
  again (main.gd's "REVENIR DANS « code »": the last room JOINED is kept
  in [player] `last_room` — `NetworkManager.saved_last_room()` /
  `save_last_room()`, cleared by a voluntary leave or a failed rejoin; or
  the normal REJOINDRE). They get a NEW peer id.
- Server: `GameManager._srv_on_player_registered` (on
  `NetworkManager.player_registered`, emitted BEFORE the player list is
  synced) — outside LOBBY, `returning_peer(names, name, connected, new)`
  finds a player of the match with that NAME who is no longer connected;
  `migrate_peer(state, old, new)` (both static, pure) moves score, last
  round, history, name, intro / tutorial votes to the new id, and the
  player gets their old room back if nobody took it (`_match_rooms`,
  server only). An unknown name joining mid-match starts at 0. Two
  connected players may share a name: only a DISCONNECTED one is matched.
- The newcomer lands in room.tscn. If a mini-game is running they do NOT
  enter it (every mini-game fixes its player list in `_ready`): game_ui.gd
  shows "PARTIE EN COURS" (`_draw_round_wait`, after `WAIT_PANEL_SECONDS`
  1.5 s in GAME_ROUND while in room.tscn — the normal case is a scene
  change within the fade) with the scores; Tab hides it, the phone works.
  They score 0 for that round and follow the next scene change.
- Known rough edges (accepted for now): while waiting, that client's log
  gets "node not found" errors for the mini-game's RPCs (harmless);
  Les deux boutons draws its pairs from `NetworkManager.players`, so a
  waiting newcomer can be someone's (absent) partner for a manche.
- The HOST leaving still ends the game for everyone (listen server).

### Constants / contract
- `MIN_PLAYERS := 2`
- `TOTAL_ROUNDS := 10` — the DEFAULT; the match's length is
  `GameManager.total_rounds()` (`state["total_rounds"]`, host's choice
  among `ROUND_CHOICES` 5 / 10 / 15).
- `MINIGAME_SCENES` — Dictionary mapping pool id → scene path:
  - `"Game_A"` → `res://scenes/minigame_two_buttons.tscn` (real mini-game, §4)
  - `"Game_B"` → `res://scenes/minigame_slot_machine.tscn` (real mini-game, §4b)
  - `"Game_C"` → `res://scenes/minigame_pair_impair.tscn` ("Pair ou
	impair", §4d, real mini-game in the shared house). It REPLACED the
	"Hall libre" demo (`minigame_hall_free.tscn`, owner's choice
	2026-10-13), which stays in the project, out of the pool, still loaded
	directly by interaction_test / screenshot_ui for the house checks. The
	old generic `minigame_placeholder.tscn` (random scores) is no longer in
	the pool either; kept, unreferenced, for loop experiments.
  - `"Game_D"` → `res://scenes/minigame_radio.tscn` ("La radio", §4e,
	standard room, anonymous phone). It CUTS a call in progress on entry
	(owner's exception for this game only), so a test that checks a call
	holds through a whole match must not draw it (test_call.sh picks
	Game_A + Game_B, the house / pair tests Game_C).
  - `"Game_E"` → `res://scenes/minigame_roulette.tscn` ("La roulette
	russe", §4f, the house's hall). It cuts calls on entry too, and only
	the dead may phone (CallManager.call_filter).
  - `"Game_F"` → `res://scenes/minigame_clown.tscn` ("Le clown", §4g, the
	house, everyone in their room). Calls hold (base rule).
  - `"Game_G"` → `res://scenes/minigame_pair.tscn` ("On fait la paire",
	§4h, the house, everyone in their room). Calls hold.
  - `"Game_H"` → `res://scenes/minigame_middle.tscn` ("Le nombre du
	milieu", §4i, same setting). Calls hold.
  - `"Game_K"` → `res://scenes/minigame_bomb.tscn` ("La patate chaude",
	§4l, the house, everyone in their room, any door opens). Calls hold.
  - `"Game_L"` → `res://scenes/minigame_blackjack.tscn` ("Le Black Jack du
	rat", §4m, the house, everyone in their room). Calls hold.
  - `"Game_M"` → `res://scenes/minigame_chairs.tscn` ("Les chaises
	musicales", §4n, the hall, its own music). Calls hold.
  - `"Game_I"` / `"Game_J"` → `res://scenes/minigame_vote_good.tscn` /
	`minigame_vote_bad.tscn` ("Le vote bienveillant" / "malveillant",
	§4j: ONE script, `minigame_vote.gd`, the scene sets `malicious`).
- `MINIGAME_REASONS` — pool id → what scored, for the recap ("+5 a
  survécu"; `game_reason(id)`). Add one with every new pool entry.
- `state["history"]` — one entry per finished round `{round, game_id,
  scores {peer (String): points}}` (appended in `_srv_finish_round`),
  `state["names"]` — every starting player's name (kept for leavers);
  both reset at match start / back to the lobby.
- `MINIGAME_NAMES` — pool id → display name ("Les deux boutons", "Machine
  à sous", "Pair ou impair", "La radio", "La roulette russe", "Le clown", "On fait la paire", "Le nombre du milieu", "Le vote bienveillant", "Le vote malveillant"); `GameManager.game_name(id)` is what the
  lobby tiles and the scoreboard print (the id when it has none). Add
  a name with every new pool entry.
- `MINIGAME_ICONS` — pool id → its 24×24 pixel-art icon
  (`assets/icons/games/`, drawn by `scripts/dev/make_game_icons.py` in the
  game's palette, auto dark outline); `GameManager.game_icon(id)` (falls
  back to `unknown.png`, a "?"). A new mini-game gets an icon function in
  that script + an entry here; interaction_test checks every pool id has
  one.
- The lobby screen (game_ui.gd `_draw_lobby`, redone 2026-10-16 after a
  reference the owner sent): "JOUEURS : n  MAX : 8  TOURS : 10" counters,
  the players as name tags (host in accent), then ONE TILE PER MINI-GAME
  (`_game_tile`: the icon at 3x with nearest filtering + the name; in the
  match = lit with an accent border, out = dimmed + "RETIRÉ"). The host
  clicks a tile to take the game out / put it back
  (`request_toggle_game`, server-validated; a refused click — the last
  game — is undone by the redraw), the others see the same tiles
  disabled. Then DÉMARRER. The scoreboard shows the played game's icon +
  name. Labels inside a flow container need `AUTOWRAP_OFF` (with word
  wrap they shrink to one letter wide).
- `LOBBY_SCENE := "res://scenes/room.tscn"`
- `state` dict (read-only mirror, client-side): `match_state`,
  `current_round`, `selected_games`, `current_game_id`, `scores`,
  `last_round_scores`.
- Round selection uses a **shuffle bag** (`_srv_draw_next_game`): all
  selected games get played once before any repeats, reshuffling when
  exhausted — not naive random (can repeat immediately) or a fixed cycle
  (predictable).
- **The entire integration contract for any future mini-game**:
	  GameManager.finish_round({peer_id: points, ...})
  called once, from that mini-game's **server-side instance only**, when it
  decides the round is over. The mini-game needs zero other awareness of
  rounds, other players' totals, or networking beyond this one call.
- Host-only actions (`request_start_match`, `request_toggle_game`,
  `request_next_round`, `request_return_to_lobby`) are validated
  server-side by checking the RPC sender is peer id `1` — this has been
  explicitly tested by having a client call these directly (bypassing the
  UI) and confirming they're silently rejected with zero state change.

### ⚠️ Critical, already-fixed bug — do not regress
`game_ui.gd` (the Lobby/Scoreboard/Final Results overlay) only exists as a
child of `room.tscn` (attached via `player_look.gd`'s `_setup_game_ui()`).
**`_srv_finish_round()` in `game_manager.gd` must call
`_change_scene_everyone.rpc(LOBBY_SCENE)` when entering `SCOREBOARD`** or the
overlay has no scene to render into — the match would silently hang with no
visible UI after a mini-game ends. This was missed in an earlier pass (the
state transition was correct but the scene never actually changed) and was
only caught by checking actual scene-reload counts in a test, not just
state-dict values. If you ever rewrite this function, keep that call.

---

## 4. Mini-Game #1: "The Two Buttons" (Prisoner's Dilemma)

Files: `res://scripts/minigame_two_buttons.gd` (root logic + 3D scene
construction; its player uses the shared `player_look.gd`, see "Base
gameplay" below), `res://scenes/minigame_two_buttons.tscn` (minimal — a bare `Node3D`
with the script attached; everything else is built procedurally in
`_ready()` from the shared decor kit, same as `room_visuals_setup.gd` — §8).

### Mechanics
- Owner's vocabulary: a **manche** = one turn, a **tour** = one whole
  mini-game (and the scoreboard's "Tour X / 10"). `TURN_SECONDS := 30.0`,
  `TURN_COUNT := 5` → `TOTAL_SECONDS` 2:30 (owner 2026-10-19: "au moins 30 s
  par manche", 5 manches; it was 6 × 15 s); the tour ends after the 5th
  manche (counted, not a second float timer). `REVEAL_SECONDS := 5.0`
  (previous manche's result stays on the bubble into the next one).
- Timers are synced as **durations** (`turn_seconds_left`,
  `match_seconds_left` at broadcast time), never `Time.get_ticks_msec()`
  timestamps — those are per-process, so the host's meant nothing on a
  client (the client's timer was wrong, and only redrawn per broadcast).
  `_refresh_live_hud()` counts down locally every frame on every peer.
- Each turn: `_draw_pairs()` shuffles connected players into pairs, benching
  one on an odd count. Avoids repeating the immediately-previous turn's
  pairing when mathematically possible (bounded 8 retries; with exactly 2
  players a repeat is the *only* possible pairing, so it correctly falls
  back to that rather than looping forever). Bench rotation avoids benching
  the same player twice in a row when there's another option.
- Payoff (`_resolve_pair`, balance audit 2026-10-17 — owner's choices):
  both cooperate → **+2/+2** (`POINTS_COOPERATE`); one betrays while the
  other cooperates → **+4 to the betrayer / 0** (`POINTS_BETRAY`); both
  betray → **0/0**; no button pressed (`CHOICE_ABSENT`, the default) → **0
  for the absent player, +1 for their partner** (`POINTS_ABSENT_PARTNER`),
  whatever the partner chose. (Before: 3/3, 6/0, and absent = betray — an
  AFK player earned twice what a cooperator did.)
- `_accumulated` (per-player total across the whole 2-minute mini-game) is
  handed to `GameManager.finish_round()` exactly once, at the end.

### In-world objects (built in `_ready()`: the SAME standard room as
room.tscn — `DecorKit.build_room_shell` + `DecorLayout.furnish_standard_room`,
6 × 5 m, furnished along the walls — so it feels like the same place; see §8)
- The standard room's red phone on its buffet (north wall), `StaticBody3D`
  in the `"interactable_phone"` group, at about `(0, 0.93, -2.2)`. It's
  the **shared phone**: E opens the full roster, any player can call any
  other — pairing does NOT restrict who you can call (owner's design).
- Two arcade buttons on pedestals (`DecorProps.arcade_button`): green
  `"interactable_button_cooperate"` at `(-0.9, 1.0, 0.3)`, red
  `"interactable_button_betray"` at `(0.9, 1.0, 0.3)` (the cap; the whole
  pedestal is in the group too), glowing ring + billboard `Label3D`
  COOPERER / TRAHIR.
- Rules sheet: a big handwritten paper pinned on the south wall (opposite
  the phone) under a picture light — `_wall_sign` is its `Label3D`, static
  rules only. The COUPLES are NOT on it any more (owner 2026-10-19: "chiant
  de devoir se retourner"): they're on the bubble in front (below) and my
  partner on the HUD.
- HUD (`CanvasLayer`, no buttons): top-center black "TV band" with the big
  mini-game clock (`_clock_label`), "Manche n / 5 — s" under it
  (`_timer_label`, read by interaction_test) and "Votre partenaire : X" /
  "Sur le banc cette manche" (`_partner_label`, gold); own score top-left.
- The bubble in free-text mode (`bubble_lines()`, `BUBBLE_WIDTH_M` 2.5):
  "MANCHE n / 5 — LES COUPLES", every pair ("> VOUS + Bob" first), the
  bench, my previous manche's result during the reveal, then every match
  total "(+last manche)" two per line. Each client writes its own text
  (no networking). An empty line collapses in the Label3D: use " ".
- Score bubble (`scripts/score_bubble.gd`, owner's choice 2026-10-12): a 3D
  billboard comic speech bubble floating mid-room above the buttons with
  every player's "match total (+points gained in the LAST manche)", sorted,
  live. Reusable: add it and call `set_points(points_this_minigame,
  gained_last_manche)` on each sync — or `set_lines([...])` for free text
  instead of the scores (`[]` = back to the scores; `width_m` before
  add_child for longer lines). "Pair ou impair" uses the free text.
- Pressing a button plays a LOCAL-only effect (cap sinks + glows, colored
  light burst, "Vous avez choisi : ..." on the HUD) — never networked, so
  choices stay secret. Pressing again / while benched shows why nothing
  happened.

### Base gameplay shared by every scene (owner's rule, 2026-10-05)
"Le gameplay de base reste pour tous les jeux": every scene with a player
has the same movement and the same phone; a mini-game only ADDS its own
things (here: the pairing, the wall sign, the two pedestals).
- `scripts/player_look.gd` is the ONE player controller (room.tscn attaches
  it; mini-games `set_script()` it before `add_child()`): ZQSD/WASD +
  mouse-look, `RayCast3D` interaction, "Appuyez sur E" prompt.
- E on any `"interactable_phone"` opens `scripts/call_ui.gd`: every other
  player with their line status + APPELER. Every line reads "Chambre N —
  Name" (their room, `NetworkManager.players[id]["room"]`, sorted by room;
  owner's request 2026-10-16), in the panel and the call strip
  (`call_ui.line_label(id)`); in CallManager's anonymous mode (§4e) only
  "Chambre N", the secret room. A mini-game may forbid some calls:
  `CallManager.call_filter` (server, `(caller, target) -> reason`, "" =
  allowed; the roulette's "only the dead"), reset in its `_exit_tree()`.
  A call strip stays on screen
  while not idle: **F** décrocher, **G** refuser / annuler / raccrocher.
  Escape closes the panel; it also closes itself when a call connects.
- While CALLING / IN_CALL the player holds the red handset to the ear
  (`scripts/handset_view.gd`, under the Camera3D, created by
  player_look.gd) with a comic bubble "Appel... / En attente..." then
  "Allo ?" (owner's request, 2026-10-12). Visual only, not a modal UI.
- E on a room's door (`"interactable_door"`, `scripts/house/room_door.gd`)
  is base gameplay too, handled by player_look.gd itself: outside the house
  the door is locked ("Porte fermée à clé", the leaf rattles); in the house
  `house_doors.gd` decides (§4c).
- Mini-game interactables: set `player.interaction_handler = self` and
  implement `get_interaction_prompt(target) -> String` ("" = none) and
  `interact(target)`. A mini-game's own modal window: implement
  `is_modal_open() -> bool` on the handler, player_look.gd's
  `_is_ui_open()` asks it (cursor shown, camera blocked). Set `player.show_match_overlay = false` (game_ui.gd
  only belongs in room.tscn).
- New mini-game checklist: the standard room (`DecorKit.build_room_shell`,
  `DecorLayout.furnish_standard_room` — brings the phone — plus
  `DecorKit.add_environment` and `add_screen_fx`), player via
  player_look.gd, its own interactables via the handler, the score bubble
  (score_bubble.gd), a case in `scripts/dev/interaction_test.gd`, a view
  in `scripts/dev/screenshot_ui.gd`, and its lobby icon + display name +
  recap legend (`MINIGAME_ICONS` / `MINIGAME_NAMES` / `MINIGAME_REASONS`, §3). Keep the middle of the room and the
  south wall for the mini-game's own things; keep the east wall (door) free.
  A mini-game played in the shared house builds `house.gd` instead of the
  standard room (§4c).
- `interact_distance := 2.5`; the phone is ~3.8 m from spawn `(0, 0, 1.6)`,
  players walk up. interaction_test finds the phone/buttons through their
  groups, so moving them needs no test change.

---

## 4b. Mini-Game #2: "Machine à sous" (pure gambling)

Files: `res://scripts/minigame_slot_machine.gd` (rules, server draw, RPCs,
HUD), `res://scripts/slot_machine_view.gd` (the machine as THIS player sees
it: reel, lever, result pop, jackpot / de-jackpot shows, sounds — no game
logic, no networking), `res://scenes/minigame_slot_machine.tscn` (bare
`Node3D`), the cabinet itself in `DecorProps.slot_machine()` (§8).
Owner's choices (2026-10-13): 45 s, ~3 s per draw, playing is optional,
live score bubble + announcement of other players' ±67, Kenney CC0 sounds.

### Rules
- A slot machine at `(0, 0, -0.35)` in the standard room, facing spawn.
  E on the machine (cabinet, ledge or lever — one StaticBody3D in
  `"interactable_slot_machine"`) pulls the lever. As many draws as you
  like during `GAME_SECONDS := 45.0`, one at a time: `SPIN_SECONDS := 2.0`
  (lever → reel stopped) + `RESULT_SECONDS := 1.0`, or
  `SPECIAL_RESULT_SECONDS := 2.5` for ±67.
- ONLY THE LAST DRAW COUNTS (owner, 2026-10-17): draw as often as you
  like until 0:00; your score for the round is your last draw's result
  (0 if you never played), each draw replacing the previous one — server
  `_totals` / `_revealed`, the HUD "n pts (dernier tirage)", the bubble.
- Lots: `PRIZE_WEIGHTS` — THE single constant (prize → weight out of
  1000), read by the server draw, the reel faces and the paytable printed
  on the machine. Symmetric, so the expected value of a draw is exactly 0
  (a player can choose never to play):

  | Lot | Weight |
  |---|---|
  | -5 / +5 | 15 each (1.5 %) |
  | -3 / +3 | 60 each (6 %) |
  | -2 / +2 | 120 each (12 %) |
  | -1 / +1 | 180 each (18 %) |
  | 0 | 250 (25 %) |

  Balance audit 2026-10-17 (owner): "from -5 to +5" — the ±67 and ±10
  are gone (the machine explained 86 % of the final ranking's variance).
  The ±67 shows below stay in the view, unused (`JACKPOT`); the reel and
  the paytable follow the table by themselves.

- Each player has "their" machine: same scene for everyone, each client
  only animates its own draws (no synced avatars anyway). Others' results
  show in the score bubble (title "+ dernier tirage") when their reel
  stops, and ±67 also as a HUD banner "X : JACKPOT ! +67" + a jingle.

### RPC flow (server authority, §5)
1. Client E → `view.start_spin()` (lever + free-spinning reel, result
   unknown) → `_rpc_request_spin` (`any_peer, call_local` — the host's own
   draws take the same path).
2. Server validates (phase "play", known player, `_busy_until` not
   reached = anti-spam/one draw at a time), draws with the static
   `draw_prize(rng)`, adds it to `_totals` immediately, locks the player
   until the end of that draw's show, sends `_rpc_spin_result(prize,
   total)` to THAT player only (or `_rpc_spin_refused(reason)`).
3. Client: `view.stop_on(prize, cb)` — the reel decelerates (cubic
   Hermite, ~2 s from the pull) and stops ON the server's prize; only then
   do the HUD score and the player's own bubble line change (no spoiler).
4. Server, `SPIN_SECONDS` after the draw: "reveals" it — `state["totals"]`
   / `last_gains` broadcast (bubble), `_rpc_announce` to everyone for ±67.
   The spinning client overrides its own bubble line with what its own
   reel has shown.
5. A client entering the scene asks for the state (`_rpc_request_state`):
   the host's first broadcast leaves while clients are still loading the
   scene (an RPC to a node that doesn't exist yet is dropped).
- End: at 0:00 phase "closing" — no new draw accepted ("Temps écoulé").
  A draw started before 0:00 COUNTS (its points were added when drawn)
  and the server waits for every running show to end, then calls
  `GameManager.finish_round(totals)` ONCE (signal `round_finished` fires
  with it, for tests) with every player in `NetworkManager.players`
  (0 if they never played; someone who left keeps their draws).
- Negative scores: GameManager has no floor; `score_bubble.gd` and
  `game_ui.gd` now print the gain as `(%+d)` ("(-10)", not "(+-10)").

### Presentation
- Cabinet (`DecorProps.slot_machine`): lacquered red cabinet, lit
  paytable glass, coin tray, console ledge, ONE reel (cream drum turning
  around x behind a chrome window, a Label3D per lot, red payline), a
  small teal message screen, "SCAM CASINO" marquee with two sets of
  chasing bulbs, pink neon edges, lever on the right side (pivot,
  rotation.x). Materials that get animated are the machine's own
  instances (`_own_emissive`), never the kit's shared ones.
- Result: big VT323 billboard above the machine (`pop`, no depth test):
  pops, bounces, fades rising — green gain, red loss, cream 0.
- +67: gold strobe on the machine's light, neon/payline blinking, bulbs
  racing gold, coin fountain from the crown + coins spilling from the tray
  (CPUParticles3D), "JACKPOT ! +67" pulsing, 8-bit fanfare + coins.
- -67: red pulsing "beacon" light, machine shaking, sparks out of the
  window (3 bursts), neon flickering then dying, screen glitching then
  "-67 // ERREUR", "DÉ-JACKPOT -67" trembling, boom + falling jingle +
  alarm. ±10: stronger light flash / small shake.
- Lights: the machine adds ONE (its `MachineGlow` omni) → room = 7; the
  flashes animate that same light, never an extra one.
- HUD: gold TV band (clock + "Tirages : n" / "Temps écoulé — derniers
  tirages..."), own score top-left, refusal feedback, announcement banner.
- Delayed effects in the view go through its own `_schedule()` list (not
  scene-tree timers), so nothing fires on a freed scene.

---

## 4c. The shared house: hall + 8 rooms, doors, rat avatars (2026-10-13)

Brief: `docs/PROMPT_HALL.md`. Owner's choices (2026-10-13): the motel
corridor below, only the owner opens their door (from inside), an open door
stays open until the scene ends, the lobby (`room.tscn`) stays a single
room, Game_C becomes the "Hall libre" demo (replaced by "Pair ou impair",
§4d, the same day), names above the rats, rats pass through each other, the
rat holds the handset during a call, no phone in the hall.

### Files
- `scripts/house/house.gd` — the house itself (Node3D): builds the 8 rooms
  (`DecorKit.build_room_shell` + `DecorLayout.furnish_standard_room(room, n)`,
  the SAME standard room, numbered door) and the hall (`decor_hall.gd`),
  zones / layers / visibility, spawns. Children `HouseDoors`, `Avatars`.
- `scripts/house/house_doors.gd` — server-authoritative door state + RPCs.
- `scripts/house/room_door.gd` — one door (hinge, leaf body, prompt, swing).
- `scripts/house/avatar_sync.gd` — pose packets, host relay, one rat per
  other player (`house.peer_zone(peer)`: where anyone is, from their rat).
  `scripts/house/player_aim.gd` — pointing at another player from afar
  (roulette, votes). `rat_avatar.set_tag(text)` — a line under the name. `rat_avatar.gd` — the rat view (model, clips,
  interpolation, name, emotes). `rat_outfit.gd` — denim jacket (painted,
  `assets/shaders/rat_denim.gdshader`), sunglasses, head pitch, phone arm
  (custom `SkeletonModifier3D`, analytic two-bone IK). `emote_wheel.gd` —
  the Ctrl emote wheel, `emote_grid.gd` — the H emote grid (§ Emotes).
- `scripts/decor/decor_hall.gd` — the hall's shell and props (§8).
- `scripts/minigame_hall_free.gd` + `scenes/minigame_hall_free.tscn` —
  "Hall libre", the demo (out of the pool since §4d took Game_C): house
  with doors allowed, a clock, `finish_round` with 0 for everyone after
  `GAME_SECONDS := 90.0`. Still the scene interaction_test's house checks
  and screenshot_ui's `house_*` / `rat_*` shots load directly.

### Using it from a mini-game
	const House := preload("res://scripts/house/house.gd")
	house = House.new(); house.doors_allowed = true; add_child(house)
	DecorKit.add_environment(self); DecorKit.add_screen_fx(self)
	# build the player (player_look.gd, script before add_child), then:
	house.place_player(player)        # own room, room.tscn's spawn/facing
- `house.doors.set_allowed(bool)` (server) changes the rule mid-game.
- Anything the mini-game adds in a room or the hall must get that zone's
  layer: `house.assign_zone(node, zone)` (0 = hall, n = room n), or it's
  lit by the hall lights only. A light added in a room is turned off when
  the room is seen from outside, unless `house.keep_light(light)`.
- `House.room_transform(n)`, `spawn_transform(n)`, `door_world_z(n)`,
  `zone_at(pos)`; `house.room_nodes`, `door_nodes`, `local_zone()`,
  `is_zone_visible(zone)`, signal `local_zone_changed`.

### Plan (house frame = hall floor center, -z = north)
- Hall `HALL_SIZE` 4.5 × 3.2 × 20.8 m (94 m², ceiling 3.2 m vs 2.8 in the
  rooms). Rooms `ROOM_PITCH` 5.2 m apart along z, 4 per side, at
  x = ±5.37. West rooms (odd numbers 1, 3, 5, 7, north to south) are
  unrotated; east rooms (2, 4, 6, 8) turned 180°, so every door (room
  local east wall, z = +1) opens on the hall. Doors are therefore staggered
  by 2 m between the two sides (accepted by the owner).
- Room number = `NetworkManager.players[id]["room"]`; spawn = room local
  `(0, 0, 1.6)` facing the phone, as in room.tscn.
- The middle of the hall (|x| < 1.65) is kept free for mini-games; props
  are along the walls, in the corners, on the ceiling.

### Doors (server authority, §5)
- The doorway is real in EVERY room now (`DecorKit.DOOR_CENTER_Z`,
  `DOOR_SIZE` 0.9 × 2.05, `wall_with_doorway()`), the leaf turns on its
  hinge into the room (`OPEN_ANGLE` ~93°, 0.9 s tween), its collision
  (`AnimatableBody3D`, group `"interactable_door"`, meta `"door"`) turns
  with it. Outside the house a door has no controller: locked.
- Flow: E on MY door → `house_doors._rpc_request_open(room)` (any_peer,
  call_local) → server checks allowed + the sender's room IS that room +
  still shut → `open_rooms` → `_sync(open_rooms, allowed)` to everyone
  (call_local) → each peer swings its leaf. A late loader asks
  `_rpc_request_state` (no swing on that first state). A refused request
  rattles the leaf locally. Doors never close again during the scene; the
  next scene starts with all doors shut.
- Prompts: "Appuyez sur E pour ouvrir votre porte" / "Porte fermée à clé"
  (not allowed, or no house) / "Chambre N — fermée" (someone else's) / ""
  (open: nothing to do).
- The door node lives under `House/Doors` (always drawn, on the hall's AND
  its room's layer), not in its room's subtree; its sconce light stays in
  the room.

### Avatars
- Every OTHER player is a rat (`avatar_sync.gd` keeps one per entry of
  `NetworkManager.players`); the local player stays first-person.
- Each peer is the authority on its own pose (cosmetic, never used for a
  score or a door). 20 Hz (`SEND_HZ`), only when it changed + a keep-alive
  every 0.5 s, unreliable: `_rpc_pose_up(packet)` to the host (call_local),
  host validates (known sender, 33-byte packet, finite, in bounds) and
  relays `_rpc_pose_down(sender, packet)` to the others, like the voice.
  Packet = u32 seq, u32 sender ms, 3 f32 position, f32 yaw, f32 head pitch,
  f32 ground speed (from the actual displacement), u8 flags (the emote,
  below): 33 bytes.
- `rat_avatar.gd` buffers snapshots, estimates the sender clock offset (the
  lowest seen, drifting up 2 ms/s) and shows the pose `INTERP_DELAY_MS`
  (110) in the past, interpolated (lerp / lerp_angle), extrapolating ≤ 250
  ms past the newest. Clip by speed: idle < 0.4 m/s < walk < 2.6 m/s < jog,
  `speed_scale` matched to `CLIP_SPEED`.
- Model: `MODEL_SCENES` = the rat ("Rat Dancing", Darkamemaster,
  Sketchfab, CC-BY 4.0, `assets/models/rat/rat.gltf` = its scene.gltf
  renamed; 4 174 triangles, Mixamo rig) or, if it's missing, Quaternius's
  CC0 mannequin. Both imported with Godot's humanoid retargeting (`.import`
  → `retarget/bone_map` → a `BoneMap` written by
  `scripts/dev/make_bone_maps.gd`, which reads the rat's joint names from
  the glTF: "mixamorig:Hips_01" → Godot's "mixamorig_Hips_01"), so the
  skeleton is `%GeneralSkeleton` with `SkeletonProfileHumanoid` bone names
  and the Quaternius clips (`assets/models/ual/`) play unchanged. The rat
  also has `fix_silhouette` (threshold 1°) so its arms / spine reach the
  profile's T-pose. Scaled to `HEIGHT` 1.72 m (from its skinned vertices
  at rest), hips over the origin, turned to face -z (glTF faces +z).
- ⚠️ The rat's glTF stores a dance frame as its joints' rest (its bind
  pose is a clean standing rat), so every clip plays with the head turned
  and leaning. **The owner likes it ("on dirait qu'il est défoncé",
  2026-10-13): don't "fix" it** (rewriting the joints to the bind pose was
  tried and reverted).
- Outfit (`rat_outfit.gd`), measured on the model itself (skinned vertices
  at rest = bone global rest × bind pose × vertex, `rest_points()`, cached
  per mesh): the denim jacket is PAINTED on the skinned mesh — a copy of
  it with a vertex-color mask from the skin weights (r = torso, shoulders,
  arms down to a hem; g = light collar at the neck; b = rolled cuffs), drawn
  by `assets/shaders/rat_denim.gdshader` (twill, wear from the fur, orange
  seams), one mesh + material shared by every rat, so it bends with the
  body. Sunglasses on the head bone, over the eyes, found in the texture
  (the darkest head vertices, split at the widest gap across x, nose
  excluded — `head_info()`), dark lenses with a faint pink sheen. Built in
  skeleton space (+z front, +y up), then moved to head-bone space: the
  head bone's own axes aren't reliable on this rig.
  `PoseTweaks` (SkeletonModifier3D, after the animation): head pitch split
  neck 40 % / head 60 %, and while CALLING / IN_CALL (from
  `CallManager.roster_states`) the right arm reaches the red handset at the
  ear (blended in 0.35 s).
- A rat is on its zone's layer (lit by the room / hall it stands in) and
  hidden when that zone isn't drawn. It's drawn for its first 3 frames
  anyway (at its spawn, behind the local room's walls): a skinned mesh's
  first draw costs ~20 ms, 7 at once was a 134 ms hitch.

### Emotes (owner's request, 2026-10-13; the grid + 4 new + music 2026-10-20)
- The list: `RatAvatar.EMOTES` = [id, label, source clip, loops]:
  1 "La danse du rat" (the rat model's own 18.2 s Mixamo dance, WHOLE —
  Sketchfab exported it 4 times, identical; it used to be cut in 4 "Danse
  1..4"), 2 "Disco" (UAL `Dance`), 3 "La boxe" (`Punch_Jab`), 4 "La chaise
  invisible" (`Sitting_Idle`, sitting on nothing), 5 "Faire le mort"
  (`Death01`, holds its last frame), 6 "La danse du dragon" (2026-11-16,
  owner: the dancing-dragon meme's side-to-side bounce — no clip exists,
  so `rat_avatar._sway_dance()` BUILDS it once on the UAL skeleton: from
  Idle's first pose, bones turned in skeleton space — hips roll, spine
  counters, head leans, forepaws out and pumping, knees bouncing every
  `SWAY_BEAT` 0.42 s, hips lowered so the lower foot stays on the floor;
  source "@sway" in EMOTES; its music file would be `dragon.ogg`, the
  owner's to add — the meme's tune is a commercial game's music, not
  bundled). `emote_library()` = "emote/1..6";
  they loop until the player moves (no time limit any more). While I do
  one I'm in THIRD PERSON (owner 2026-10-24, `house._update_third_person`):
  my own rat (`house.self_rat`, `rat_avatar.is_self`: no name, footsteps or
  3D music) does it, a camera `TP_DISTANCE` 2.6 m behind (the mouse still
  turns me: it orbits; a ray keeps it in front of walls); moving stops the
  emote (also offline) and puts the first-person camera back. Append new
  ones at the END (the index is what the packet carries, max 15).
- Two ways to pick, same list, only in the house (`house._add_emote_wheel`
  adds both to the local player): HOLD Ctrl = the wheel
  (`scripts/house/emote_wheel.gd`, opens in the middle, point a sector,
  release Ctrl or click; released in the middle / Escape: nothing), H
  (`emote_grid` action) = the grid (`scripts/house/emote_grid.gd`: a tile
  per emote with its music file or "(pas de musique)", click = that emote;
  H / Escape close). Both modal (player_look.gd `_is_ui_open()`,
  options_overlay.gd `_other_window_open()`), neither opens over the phone
  or the other. A HUD line says "<emote> — bougez pour arrêter" (the
  player doesn't see their own rat).
- Music (the owner chooses it): one file per emote in
  `res://assets/music/emotes/` (`AudioManager.EMOTE_MUSIC_DIR`), named
  after the emote's id (`danse_du_rat`, `disco`, `boxe`, `chaise`, `mort`
  + .ogg / .mp3 / .wav — `LISEZ-MOI.txt` there); none = silence.
  `AudioManager.emote_music(id)` (looping copy, cached;
  `emote_music_overrides` for tests). Others hear it from the dancing rat
  (`rat_avatar.emote_music`, AudioStreamPlayer3D, bus Music, full within
  4 m, up to 22 m) only while that rat is drawn (sound follows sight); the
  dancer hears it 2D (`house.local_emote_music`). Both stop with the emote.
  The folder is empty so far: nothing has been heard.
- Sync: no RPC — the pose packet's flags byte (`house.emote_flags()`):
  low 4 bits = emote 1..15, high 4 bits = a counter (doing the same one
  again restarts it), 0 = none. Moving (> `WALK_SPEED`) clears it on the
  sender (`stop_emote()`). Receivers play `emote/N` (blend 0.3 s) + its
  music; locomotion clips wait until the flags drop to 0. Repeated in every
  packet (and the 0.5 s keep-alive), so a lost packet or a late loader
  still sees the emote.

### Hall voice (owner's request 2026-10-17, every house game)
- A player standing in the HALL talks live with everyone else in the hall,
  without the phone; someone in a room hears none of it and isn't heard
  ("si une personne est dans une chambre, elle n'entendra pas les
  autres"). Positional (owner's choice): the voice comes out of the
  speaker's rat, full within ~4 m (`HALL_UNIT_SIZE`), audible end to end
  (`HALL_MAX_DISTANCE` 24 m).
- VoiceChannel: house.gd calls `set_hall_active(local zone == hall)`; the
  mic packets (same 20 ms 16 kHz PCM as calls) with some sound in them
  (`HALL_GATE_RMS` + 300 ms hang: silence isn't sent) go to the host
  (`_rpc_hall_up`, unreliable); the host relays to every OTHER player whose
  zone is the hall (`house.peer_zone()`: positions are the players' own,
  like poses — trust as for avatars) → `_rpc_hall_down` → each receiver
  plays it on an AudioStreamPlayer3D (generator) under the speaker's rat,
  bus `VoiceHall` (no phone filter; the "voice" slider moves it too). A
  call and the hall work at the same time (the mic feeds both).
- Opening the microphone blocks 125-320 ms (WASAPI). Since 2026-12-29 it
  stays open for the WHOLE session (`VoiceChannel._on_session_changed`:
  opened on entering a room, closed on leaving), because every pick-up of
  the phone and every house game froze that long; `keep_mic_open` (house.gd)
  only matters without a session (dev scenes). Nothing is sent unless in a
  call or the hall.
- Bandwidth: 32 KB/s up per speaker; the host sends each to up to 6 others
  — the gate keeps it to actual speech. Tests: `get_hall_stats()` (per
  speaker rx + measured test tone).

### Spectator view (2026-11-16)
- For a player with nothing left to do in a house game ("La roulette
  russe": the dead, in their shut room). The mini-game sets
  `house.spectator_allowed = true` for the LOCAL player
  (minigame_roulette.gd `_teleport_home`); the `spectate` action (V)
  cycles `spectator_view` 0 (my eyes) → 1 → 2 (`SPECTATOR_VIEWS`: two
  fixed cameras near the ends of the hall, looking at its middle) → 0.
- View only: the player stays in their room, `player_look.frozen` (no
  movement, look or interaction; F / G and the menus still work). So the
  zone, the phone and the HALL VOICE are unchanged — the dead still hear
  none of the living (owner's rule) — but the hall is drawn
  (`refresh_visibility`: `is_spectating()` counts as seeing the hall) and
  `house.sees_hall()` replaces `local_zone() == HALL_ZONE` wherever a
  sound is "heard where it's seen" (the roulette's shots and beeps).
- Not offered in the chairs (the eliminated stay in the hall) or the bomb
  (the burnt keep walking).

### Sound follows sight (2026-10-13, §9)
- What a zone emits is heard only while that zone is drawn: a room's
  ambient sources (`Ambient_*`, ambient_player.gd) stop when the room isn't
  drawn (`_set_zone_audible`), a rat's footsteps only while it's visible,
  another player's phone rings in their room (`_remote_bells`, from
  `CallManager.roster_status_changed`) only while that room is drawn.
- Doors opening are heard only where they can be seen
  (`house_doors.is_audible()`: my own door, or I'm in / looking at the
  hall). From a shut room you hear nothing of the others — consistent with
  "Pair ou impair"'s "you only know what you see" (§4d). Don't add a
  through-the-wall sound without asking the owner: it would leak who opened.
- `house.gd` is in the `"house"` group (AudioManager finds MY room's phone
  through it); `surface_at(pos)` = "carpet" in the hall, "wood" in rooms.

### Visibility + light budget (Compatibility renderer)
- Zones: hall = render layer 1 (bit 0), room n = bit n. A zone's lights
  have `light_cull_mask` = its bit only: unshadowed lamps never light
  through a wall. Doors = hall | room bits; moving things (rats, the local
  handset) switch to the zone they're in.
- Drawn: a room if I'm in it, or its door is open and I'm in the hall or in
  a room whose door is open; the hall if I'm in it or my door is open.
  Only the lamp of the room I'm in casts shadows (none in the hall).
- Max 32 lights drawn at once (`max_renderable_lights` default; raising it
  to 64 cost a 400 ms first-frame hitch on room.tscn after warm-up — don't).
  So a room seen from outside keeps only its lamp spot + fill: worst case
  8 × 2 + hall 6 = 22, or 26 from inside a room with its door open. Max 8
  lights per mesh still holds: hall meshes see the hall's 6, rooms their 6
  (+2 for a mini-game).

### ⚠️ Two bugs found here — don't reintroduce
- `call_local` RPCs hand the HOST its own arguments by reference:
  `_sync(open_rooms)` called on the host received `open_rooms` itself, so
  `open_rooms.clear()` emptied the input. Copy an Array/Dictionary argument
  before mutating the variable it may alias.
- An `AnimatableBody3D` with `sync_to_physics = true` keeps its
  physics-side transform across `reparent()` and snaps back to it every
  physics frame (the doors' collision stayed at room-local coordinates
  after moving under `House/Doors`). Door leaves use `sync_to_physics =
  false`.

---

## 4d. Mini-Game #3: "Pair ou impair" (open your door or not, 2026-10-13)

Brief: `docs/PROMPT_PAIR_IMPAIR.md`. Files: `scripts/minigame_pair_impair.gd`
(rules, server count, RPCs, HUD, bubbles), `scenes/minigame_pair_impair.tscn`
(bare `Node3D`), pool id `Game_C` (replaced "Hall libre"). Built on the
shared house (§4c): `House.new()`, `doors_allowed = true`, `place_player()`.

### Rules (the owner's)
- "Going out" = opening your OWN door (E, the usual house_doors.gd flow).
  Once open you count as out, whatever you do next: positions are never
  looked at. Doors never close again (§4c), so opening is final.
- At 0:00 the open doors are counted. EVEN number → everyone who opened
  `+POINTS` (2). ODD → everyone who opened `-POINTS`. Shut door → 0.
  Nobody opened → 0 for all (0 is even, but nobody's concerned).
- Base gameplay unchanged: phone in every room, calls, rats, dance wheel —
  the point is to call each other to agree… or betray.

### Owner's choices (2026-10-13)
- One round, `GAME_SECONDS := 60.0`; the last `FINAL_COUNTDOWN` (10)
  seconds the clock turns red, jumps on each second, one beep per second.
- No live counter: players only know what they see (rats in the hall, open
  doors from their own doorway) and what they're told on the phone. The
  HUD only says MY door's state (top-left).
- The end has suspense: "Portes verrouillées" (`COUNT_INTRO_SECONDS` 1.5),
  then each open door counted one by one, by room number
  (`COUNT_STEP_SECONDS` 1.0, a "clac" each, HUD "n portes ouvertes" +
  "Chambre N — name"), then the verdict (`VERDICT_SECONDS` 4.5): "N PORTES
  OUVERTES : PAIR !" (green) / "IMPAIR !" (red) / "AUCUNE PORTE OUVERTE",
  and "Vous : +2 / -2 / 0 (porte fermée)". `count_seconds(n)` = the whole
  end, 15 s max with 8 doors.
- ONE bubble per room (`score_bubble.gd` in free-text mode, room-local
  `BUBBLE_POSITION`, assigned to that room's zone, `bubbles[n]`): the rule
  during the round; during the count the doors counted so far ("Ch.N
  name ??"), then the verdict with each opener's ±2. No bubble in the hall
  (its middle stays free).
- A player who opened then left still counts in the parity and keeps
  their points (like the slot machine's leavers).
- Display name "Pair ou impair" (`GameManager.MINIGAME_NAMES`).

### Server flow (§5)
- Opening: house_doors.gd only (`_rpc_request_open`, any_peer +
  call_local, server checks allowed / the sender's room / shut). The
  mini-game never receives an "I opened" from a client.
- `_ready()` (server): `_rooms` / `_names` = every player's room and name
  at the start — the score map, kept when someone leaves (a newcomer would
  get 0: not in the map).
- At 0:00 `_srv_start_count()`: `house.doors.set_allowed(false)` FIRST
  (anything arriving after is refused — the server decides on ARRIVAL
  time), then `compute_points(open_rooms.duplicate(), _rooms)`, the openers
  in room order (`opened_peers`), phase `"counting"` broadcast once with
  `opened` + `points` + `count_elapsed`. Clients play the count locally
  from that duration (`shown_doors()`, `verdict_reached()`); a late loader
  asks `_rpc_request_state` and lands at the right moment.
- `count_seconds(n)` later: `finish_round(points)` ONCE (signal
  `round_finished` first, for tests), plus 0 for anyone in
  `NetworkManager.players` not in the map.
- THE rule is `static func compute_points(open_rooms: Array, rooms:
  {peer: room}) -> {peer: points}` — pure (doesn't touch its arguments),
  every peer of `rooms` scored, an open room with no player not counted.
  Tested offline by `scripts/dev/pair_impair_score_test.gd`.
- `_sync_state` deep-copies what it receives (call_local hands the host
  its own snapshot, §4c's bug).

### Presentation
- HUD: red-accent TV band (clock + "Pair ou impair — E : ouvrir votre
  porte" / "— à 0:00 on compte les portes" / "Portes verrouillées — on
  compte !"), my door top-left ("Porte fermée : vous êtes dedans" /
  "Porte ouverte : vous êtes dehors", gold), the count / verdict block under
  the band.
- Sounds: reused Kenney files, no new asset (CREDITS.md): `tick_004` beeps,
  `metalLatch` lock at 0:00, `metalClick` per counted door, `threeTone2`
  PAIR, `zapThreeToneDown` IMPAIR, `bong_001` nobody. Non-positional
  `AudioStreamPlayer`s (3).
- No new light, material kind or shader: the bubble's quads and labels are
  already warmed up (no shader_warmup stage needed); perf_scenes confirms.
- `dev_play_show()` (perf): every door open, me in the hall, 7 rats walking.

---

## 4e. Mini-Game #4: "La radio" (who's behind which room?, 2026-10-16)

Brief: `docs/PROMPT_RADIO.md`. Files: `scripts/minigame_radio.gd` (rules,
server, RPCs, HUD, answers sheet, bubble), `scenes/minigame_radio.tscn`
(bare `Node3D`), the radio in `DecorProps.radio()` (§8), pool id `Game_D`,
icon `assets/icons/games/radio.png`. Standard room (not the house: rats,
their names, their rooms and the pose packets would give everyone away).

### Rules (the owner's)
- Each player gets a SECRET room for this game, drawn by the host: the
  lobby rooms shuffled with NO fixed point (nobody keeps their own: the
  normal phone shows "Chambre N — Name", that would give it away). Side
  effect accepted: you know Bob's secret room isn't his lobby one.
- The game is played on the PHONE, as usual but anonymous: it lists
  "Chambre N" only, you call a room, a room calls you. Every voice is
  disguised (pitch per secret room). The radio in the middle makes NO
  sound: it only explains the bubble above it (the voices "come out of
  it"); its cloth and dial glow while a voice passes through my phone.
- A call in progress on entry is CUT ("Ligne coupée : la radio commence"):
  otherwise I'd know who I'm talking to. This game only; calls made during
  the game hold until someone hangs up (they're relabeled to real ids at
  the end, back in the lobby).
- Goal: put a name behind every other room. E on the radio = the answers
  sheet (modal), one name per room ("<" / ">" cycle "?" + the other
  players), changeable until 0:00. My own room never counts.
- One round: `game_seconds(n)` 90 s up to 4 players, 120 s above (owner:
  "1min30 voire 2 min, il faut appeler tout le monde"). Last 10 s: red
  clock + a beep per second.
- At 0:00 the answers lock, the rooms are revealed one by one (1 s each,
  "clac"), then the verdict: the player(s) with the most right answers —
  at least one — get `WIN_POINTS` (5); a tie: ALL of them get 5 (owner).
  Everyone else 0. Nobody right: nobody scores (owner, 2026-10-16).
  Playable from 2 players (owner),
  trivial there.

### Server flow (§5)
- `_ready()` (server): `draw_rooms(lobby_rooms, rng)` (static, pure, a
  uniform derangement by rejection), `CallManager.end_all_calls()`,
  `CallManager.set_anonymous(secret)`, state broadcast, my own room to me.
- The table stays on the server until 0:00. The synced `state` holds the
  phase, the clock, the list of rooms in play — never who is where; each
  client gets ITS OWN room only (`_rpc_private(room, answers)`, also the
  ack of its answers). Late loader: `_rpc_request_state` → state + private.
- Answers: `_rpc_submit_answers(answers)` (any_peer, call_local) → the
  server keeps only rooms in play, not the sender's own room, guesses that
  are players and not the sender; refused once the phase is "reveal".
- At 0:00 `_srv_start_reveal()`: phase FIRST, then `compute_points(secret,
  answers)` / `correct_counts()` (static, pure), broadcast once WITH the
  table. `reveal_seconds(n)` later: `set_anonymous({})`, then
  `finish_round(points)` ONCE (+ 0 for anyone in NetworkManager.players
  not in the table; a leaver keeps their result and stays in the table).
- Rules tested offline by `scripts/dev/radio_score_test.gd` (step 3f).

### Anonymous phone (CallManager / VoiceChannel, reusable)
- `CallManager.set_anonymous({peer: room})` (server): every id sent to a
  client about a line becomes `anon_id(room)` = `ANON_ID_BASE (-1000) -
  room` (negative: never a peer id, never -1): roster, incoming call,
  CALLING / connected, peer removed, VoiceChannel's voice packets. Ids a
  client sends (`request_call`) are read as anonymous ones (`peer_of`).
  Each client learns only its own (`anon_self_id`), with `anonymous` and
  signal `anonymous_changed`; `roster_states` is cleared on each switch.
  A peer without a room (joined mid-game) has no line. `set_anonymous({})`
  relabels the calls still going on (`call_relabeled`: VoiceChannel keeps
  streaming, just re-addressed) and rebroadcasts the roster in real ids.
- `call_ui.gd` never looks a name up in that mode ("Ligne masquée" for a
  non-anonymous id), lists the anonymous roster by room.
- What could have leaked, and what hides it: the phone list / strip
  (anonymous labels); `local_with`, incoming / connected call ids, the
  roster and `_notify_peer_removed` (anonymous ids — a state change "peer 5
  CALLING" next to "room 3 calls me" would have tied them); the voice
  packets' sender id (translated by the host relay); client logs
  (VoiceChannel prints the anonymous id); the handset bubble (no name, never
  had one); the score bubble (free text, rooms only); the draw (random,
  derangement, not peer / lobby order); the house (not used). NOT hidden,
  inherent: the host is a player and holds the table (listen server); a
  player leaving mid-game ("Bob left" + "room 4 doesn't answer").

### Disguised voice (VoiceChannel.set_disguise)
- Sender side: an `AudioEffectPitchShift` on MY `VoiceCapture` bus, before
  the `AudioEffectCapture` — the voice leaves already changed. Native code,
  nothing for the host to compute (a host-side GDScript shift would cost
  up to 7 × 16 000 samples/s); the listener can't remove it, nor can the
  "Voix filtrées" setting (it only toggles the `Voice` bus); the speaker
  could, but would only unmask themselves (they could say their name).
  A determined listener could partly undo a known pitch shift by patching
  their client: fine for friends, not a security boundary.
- `DISGUISE_PITCHES` per secret room, alternately low / high, never within
  0.15 of 1.0: 0.78, 1.28, 0.84, 1.2, 0.72, 1.34, 0.8, 1.24. Set from
  `_rpc_private`, back to 1.0 in `_exit_tree()`. Nobody hears their own
  disguised voice (no sidetone) — open question for the owner.
- Test mode: while disguised, the `--voice-test-tone` is PLAYED on the
  VoiceCapture bus (generator at the real mix rate) and captured like a
  mic, so it goes through the shift; the Dummy driver does mix (measured:
  440 Hz × 1.25 → 550 Hz). The resampler then uses the real mix rate.

### Presentation
- The radio (`DecorProps.radio`, 0.64 × 1.15 × 0.34 m, cathedral cabinet,
  lit dial, cloth behind wooden slats) at `(0, 0, -0.35)`, group
  `"interactable_radio"`; the bubble (`score_bubble.gd`, free text, 1.9 m
  wide) right above it: "QUI EST QUI ?", one line per room ("??????",
  "VOUS" for mine), "Le plus juste : +5"; at the reveal the names appear
  room by room, then the verdict line.
- HUD: red-accent TV band (clock + status), top-left "Vous êtes la Chambre
  N" (gold) + "Réponses : k / n — E sur la radio", the reveal / verdict
  block LOW on the screen (the bubble is in the middle: under the band it
  covered it).
- No new light (the glow is emission on the radio's own materials), no new
  material kind, no new sound (reused Kenney files: `tick_004`,
  `metalLatch`, `metalClick`, `threeTone2`, `bong_001`). perf_scenes
  `--warmup`: 0 frames > 100 ms, ~280 img/s, `_ready` ~60 ms.
- `dev_play_show(reveal := true)` (perf / screenshots): the radio lit, and
  a full fake reveal of 8 rooms.

---

## 4f. Mini-Game #5: "La roulette russe" (2026-10-17)

Files: `scripts/minigame_roulette.gd` (rules, server, RPCs, HUD, aiming,
first-person gun), `scenes/minigame_roulette.tscn` (bare `Node3D`), the
revolver in `DecorProps.revolver()` (§8), the rats' gun / shot / death in
`rat_avatar.gd`, pool id `Game_E`, icon `assets/icons/games/roulette.png`.
Built on the house (§4c), doors NOT allowed.

### Rules (the owner's, 2026-10-17)
- Everyone starts in the HALL (`ring_transform(i, n)`: an ellipse in the
  hall's free middle, by sorted peer id, facing its center); the doors are
  locked: nobody can go home.
- A random player has the revolver: 6 chambers, ONE bullet. They shoot
  themselves (R) or someone else (aim at a rat + E or left click; a
  dedicated 12 m ray, `SHOOT_RANGE`, stopped by walls: the ring is wider
  than the usual 2.5 m reach). The chance THIS shot is real is on
  everyone's screen, big, top: 17, 20, 25, 33, 50, 100 % (1 / chambers
  left), with 6 pips.
  - Blank on themselves: they keep it and shoot again.
  - Blank on someone else: the gun is that player's.
  - Real: that player dies; the revolver is reloaded (17 %) and goes to a
	random survivor (owner's choice).
- `TURN_SECONDS` 10 s per shot (owner's choice), beeps on the last 3; at 0
  the shot goes off on the holder.
- The dead: their rat falls (UAL "Death01"), they wake up in their own
  room after `TELEPORT_DELAY` (shut: no view of the hall, no hall voice),
  and may phone — ONLY other dead players (`call_filter`). A call in
  progress on entry is cut (no private line between the living).
- One left alive: `WIN_POINTS` 5 to them, 0 to all (owner's choice). A
  player leaving mid-game is out (not dead); if they held the gun it goes
  to a survivor, cylinder unchanged.

### Server flow (§5)
- `_ready()` (server): `new_game(players, rng)` (static, pure: random
  holder, the bullet's chamber 0..5 uniform), `end_all_calls()`,
  `call_filter`. The bullet's chamber is the ONLY secret: never in `state`.
- `_rpc_shoot(target)` (any_peer, call_local) → `_srv_shoot()`: refused
  if not playing / during a shot's show / `refusal()` (not the holder, a
  dead or unknown target); else `shoot()` (static, pure) → broadcast with
  `last` = {id, shooter, target, real, holder_after, reloaded}; the show
  (`BLANK_SECONDS` 1.6 / `DEATH_SECONDS` 3.2) pauses the turn timer, then
  a fresh turn is broadcast. Refusals go back to the sender
  (`_rpc_refused`).
- `remove_player()` on `player_list_changed`; one alive → phase "end",
  `END_SECONDS` later `compute_points()` → `finish_round()` ONCE.
- Rules tested offline: `scripts/dev/roulette_rules_test.gd` (step 3g).

### Presentation
- HUD: red band with the chance (64 px) + the 6 pips (fired = dark) +
  "X a le pistolet — 7 s" / "VOUS avez le pistolet" (gold); alive / dead
  list top-left (">" = holder); the shot in the middle ("CLIC... à blanc"
  + who has it now / "BANG !" + who died); the holder's hint + a crosshair
  (red on a target); my death: red flash, then "Vous êtes mort —
  téléphonez aux autres morts".
- The holder's rat plays UAL "Pistol_Aim_Neutral" with the revolver in
  its right hand (BoneAttachment3D, scaled ×1.6 to read across the hall;
  the barrel follows where the rat faces — the hand bone's axes don't);
  "Pistol_Shoot" on a shot (+ a muzzle flash when real). First person: the
  revolver under my camera, recoil.
- Sounds (CREDITS.md): `gun_click` (blank, Kenney), `gun_bang` (real: a
  real .22 Magnum recording, OpenGameArt / kurt, CC0, downloaded with the
  owner's OK 2026-10-17), `gun_spin` (reload, Kenney), heard only in the hall
  (sound follows sight), `countdown_tick`, `jingle_round` for the winner.
- No new light / material kind (the flash is `DecorKit.emissive`):
  perf_scenes `--warmup` 0 frames > 100 ms, ~310 img/s, `_ready` ~475 ms
  (the house + the mic opening).
- `dev_play_show()` (perf): 7 rats in the ring, one aiming, one shot down.

---

## 4g. Mini-Game #6: "Le clown" (2026-10-17)

Files: `scripts/minigame_clown.gd` (rules, server, RPCs, HUD, answer
sheet, bubble), `scenes/minigame_clown.tscn` (bare `Node3D`), the costume
in `rat_outfit.gd` (`COSTUME`, `apply_costume()`), the mirror
`scripts/house/mirror.gd`, pool id `Game_F`, icon
`assets/icons/games/clown.png`. Built on the house (§4c), doors NOT allowed.

### Rules (the owner's, 2026-10-17)
- Every rat is a clown: `RatOutfit.COSTUME` = 6 parts (mask band, nose,
  hat, ruff, bow tie, suit), 3 options each, with what a player would say
  ("nez bleu", "chapeau melon noir"...). Everyone wears the same look
  (drawn each game) except ONE player, whose look differs in
  `ODD_CHANGES` = 3 parts (owner: one detail = too hard, everything = too
  easy, "entre les 2").
- Everyone starts in their own room, doors locked: nobody sees anybody.
  You see yourself in the MIRROR on your room's south wall (behind you at
  the spawn). The phone is the game: call, ask for descriptions (calls in
  progress hold, base rule).
- E on the radio in the middle of the room: the answer sheet (modal), name
  the odd clown (any player, yourself included), changeable until 0:00
  (owner's choice). The bubble above the radio shows your answer.
- `GAME_SECONDS` 210 (3:30, owner), last 10 s red clock + beeps. At 0:00
  the answers lock; "Et le clown différent est..." (2 s), then the name,
  the 3 parts that differed (and the others' version), who found; everyone
  who named them gets `WIN_POINTS` 5 (the odd one too if they named
  themselves), the others 0.

### Server flow (§5)
- `_ready()` (server): `draw_looks(players, rng)` (static, pure: base look,
  odd player, odd look, changed parts, peer → look). The table never
  leaves the server before 0:00: each client gets ITS OWN look only
  (`_rpc_private(look, answer)`, also the ack of its answer).
- `_rpc_answer(peer)` (any_peer, call_local): kept while playing, if both
  are players of the game. At 0:00 `_srv_reveal()`: phase FIRST, then
  `compute_points()` (static, pure), broadcast once with the odd one, both
  looks, the answers; `REVEAL_SECONDS` (9) later `finish_round()` ONCE.
  At the reveal every other rat puts on its real costume (cosmetic).
- Rules tested offline: `scripts/dev/clown_rules_test.gd` (step 3h).

### The mirror (mirror.gd) and my own rat
- A real planar mirror: a SubViewport sharing the World3D, its camera at
  the viewer's eye REFLECTED across the mirror plane, frustum projection
  whose near plane IS the glass (`set_frustum(height, offset, distance)`):
  the wall / the next room are clipped, the image maps 1:1 onto the quad
  (UV flipped left-right). The glass is on its own layer (`GLASS_LAYER`,
  bit 18) so its camera never sees it. A small lamp above it (one more
  light in MY room only: 7 there) lights the face you look at.
- The local player has no body; for the mirror the clown scene adds MY own
  rat (`rat_avatar.gd` `mirror_layer` = `SELF_LAYER`, bit 19): posed every
  frame from my player (`show_local()`, no network, no footsteps, no
  name), on that layer only — the main camera's cull mask excludes it, the
  mirror camera's includes it, my room's lights include it.
- Only MY room gets a mirror, a radio and a bubble (the others are never
  seen). perf_scenes `--warmup`: 0 frames > 100 ms, ~240 img/s (the room
  drawn twice), `_ready` ~500 ms.

### Presentation
- HUD: gold band (clock + status), "Votre réponse : X" top-left, a hint
  low ("Votre tenue : le miroir, derrière vous — E sur la radio"), the
  reveal block low on the screen.
- Costume geometry: measured on the rat's head (`head_info()`: eyes, head
  box), on the Head / Neck bones; the suit = the jacket's denim shader in
  the suit's colour (one material per colour, cached). `set_costume({})`
  = back to the denim jacket + sunglasses.
- Sounds: reused Kenney files (tick, latch, threeTone2, bong).

---

## 4h. Mini-Game #7: "On fait la paire" (2026-10-17)

Files: `scripts/minigame_pair.gd`, `scenes/minigame_pair.tscn` (bare
`Node3D`), pool id `Game_G`, icon `assets/icons/games/pair.png`. The
house (§4c), doors NOT allowed; like "Le clown" (§4g) without the mirror.

### Rules (the owner's, 2026-10-17)
- Everyone stays in their own room. E on the radio in the middle of the
  room: the sheet (modal) lists the OTHER players; name one, changeable
  until 0:00. The bubble above shows my choice.
- Only MUTUAL choices score: A named B and B named A → both `POINTS` (2).
  The owner's example: A → B, B → C, C → B: A 0, B and C +2. (His first
  sentence, "si A met B les 2 gagnent", read with the example as "and B
  put A".) Choosing yourself is refused. A triangle scores nothing.
- One round, `GAME_SECONDS` 150 (2:30), last 10 s red + beeps. The phone
  is the game (agree... or promise yourself to several people). Calls hold.
- The end: "Choix verrouillés", each player's choice shown one by one
  ("A -> B", `REVEAL_STEP_SECONDS` 0.8), then the pairs, "+2" on their
  lines, "Vous : +2 (paire avec X)" / "Vous : 0 (X a choisi Y)".

### Server flow (§5)
- `_rpc_choose(peer)` (any_peer, call_local): kept while playing, if both
  are players of the game and it isn't yourself; acknowledged to the
  sender ONLY (`_rpc_private`): nobody's choice is synced before 0:00.
- At 0:00 `_srv_reveal()`: phase FIRST, `compute_points(choices, players)`
  (static, pure, `mutual_pairs()`), broadcast once with every choice;
  `reveal_seconds(n)` later `finish_round()` ONCE (a leaver keeps a pair).
- Rule tested offline: `scripts/dev/pair_rules_test.gd` (step 3i).
- Only MY room gets the radio + bubble. perf_scenes `--warmup`: 0 frames
  > 100 ms, ~290 img/s.

---

## 4i. Mini-Game #8: "Le nombre du milieu" (2026-10-17)

Files: `scripts/minigame_middle.gd`, `scenes/minigame_middle.tscn`, pool
id `Game_H`, icon `assets/icons/games/middle.png`. Same setting as §4h
(the house, everyone in their room, doors locked, radio + bubble in MY
room only, calls hold).

### Rules (the owner's, 2026-10-17)
- E on the radio: a sheet with a TEXT FIELD (the first in a mini-game):
  type a number, Enter / VALIDER. From `MIN_NUMBER` -100 to `MAX_NUMBER`
  100 (owner 2026-10-19; it was "aucune limite" before), negative and
  decimals accepted ("3,5" or "3.5", spaces ignored), `MAX_DIGITS` 12;
  `parse_number()` returns an `error` ("Ce n'est pas un nombre", "Entre
  -100 et 100", "Trop de chiffres") shown under the field; the server also
  refuses a value out of range (`in_range()`). Changeable until 0:00.
- `GAME_SECONDS` 150 (2:30). At 0:00 the AVERAGE of every number given;
  the closest wins `POINTS` (3). The owner's example: 1, 70, 80, 1000 →
  287.75 → 80. A tie: all the closest win (my choice, like La radio's
  ties). No number: not in the average, 0. With only 2 numbers both are
  always as close (both win).
- The end: each number one by one, then "MOYENNE : X", "+3" on the
  winners' lines. Numbers shown as typed: whole without decimals, a comma
  for decimals, scientific from 1e15 (`format_number()`).

### Server flow (§5)
- The client parses, sends a float (`_rpc_submit`, any_peer, call_local);
  the server keeps it while playing if finite, from a player of the game;
  acknowledged to the sender only (`_rpc_private(has, value)`): nobody's
  number is synced before 0:00.
- At 0:00 phase FIRST, `compute_points()` (static, pure: `average()` —
  each term divided first, no overflow near 1e308 — `winners()` with a
  1e-12 relative tolerance), broadcast once with the numbers and the
  average; `reveal_seconds(n)` later `finish_round()` ONCE.
- Rules tested offline: `scripts/dev/middle_rules_test.gd` (step 3j).

---

## 4j. Mini-Games #9 and #10: "Le vote bienveillant" / "Le vote malveillant" (2026-10-17)

Files: `scripts/minigame_vote.gd` (both), `scenes/minigame_vote_good.tscn`
(`malicious = false`) and `scenes/minigame_vote_bad.tscn` (`malicious =
true`), pool ids `Game_I` / `Game_J`, icons `vote_good.png` /
`vote_bad.png`. The house (§4c), doors NOT allowed, everyone in the hall
(the roulette's ring, `Roulette.ring_transform`), hall voice on.

### Rules (the owner's, 2026-10-17)
- Vote for someone by aiming at their rat + E or click — the roulette's
  aiming, now shared: `scripts/house/player_aim.gd` (a 12 m ray from the
  camera + a body on every rat on layer 2; `targetable` callable). The
  roulette uses it too (no behaviour change, its tests re-run green).
- Changeable until 0:00 (my choice); you can't vote for yourself.
- Each player's count is shown above their rat, just under the name
  (`rat_avatar.set_tag()`, "n vote(s)", live: the server broadcasts the
  COUNTS on every vote; who voted for whom stays secret, my own vote is
  acked to me only). My count is on the HUD ("Votes pour vous : n").
- `GAME_SECONDS` 90 (1:30). At 0:00 the most voted (at least one vote; a
  tie: all of them — my choice) get +`POINTS` (2, benevolent) or -2
  (malicious); others 0. The end shows "NAME : +2 / -2" for `END_SECONDS`.

### Server flow (§5)
- `_rpc_vote(target)` (any_peer, call_local): kept while playing, both
  players of the game, not yourself → broadcast (counts) + private ack.
- At 0:00 phase "end" FIRST, `compute_points(votes, players, malicious)`
  (static, pure: `tally()`, `top_voted()`), broadcast; `END_SECONDS` later
  `finish_round()` ONCE.
- Rules tested offline: `scripts/dev/vote_rules_test.gd` (step 3k).

---

## 4l. Mini-Game #11: "La patate chaude" (2026-10-20)

Files: `scripts/minigame_bomb.gd` (rules, server, RPCs, HUD, first-person
bomb, explosion), `scenes/minigame_bomb.tscn` (bare `Node3D`), the bomb in
`DecorProps.bomb()` and `rat_avatar.set_holding_bomb()`, pool id `Game_K`,
icon `assets/icons/games/bomb.png`. The house (§4c), the roulette's shape
(§4f).

### Rules (the owner's idea, details mine — to review)
- Everyone starts in their own room, every door shut. In THIS game E opens
  ANY shut door (`house.doors_any_room` → `house_doors.any_room`: prompt
  "Appuyez sur E pour ouvrir la chambre N", the server skips its "your
  own room" check); open doors stay open (base rule).
- A random player has the bomb; its fuse is secret (`FUSE_MIN`..`FUSE_MAX`
  = 20..40 s, server only, never in `state`). The holder gives it to a rat
  within `PASS_RANGE` (2.2 m: `player_aim.gd` with `reach`, walls block):
  aim + E / click. No straight return to the giver for `NO_RETURN_SECONDS`
  (3). The fuse goes on across passes.
- It goes off: the holder is burnt (`BOOM_POINTS` -3, "BRÛLÉ" under its
  name, can't receive any more, still walks and phones) — and everyone
  still in within `BLAST_RADIUS` (2.5 m) in the same zone (owner
  2026-10-24; `in_blast()`, positions from the host's player / the
  clients' rats, `explode(g, nearby)`, the event's `nearby`). `BOOM_SECONDS`
  later a new bomb (new fuse) to a random player still in.
  `bombs_for(n)` = n - 1, at most `MAX_BOMBS` 3. At the end everyone never
  burnt gets `SURVIVE_POINTS` (+2).
- Calls hold (base rule), the hall voice works. Everyone sees on the HUD who
  has the bomb; the holder hears it tick (always the same pace: no clue).
- A leaver: out; holding it → to a random player still in, fuse unchanged;
  fewer bombs.

### Server flow (§5)
- Static, pure: `new_game`, `refusal`, `pass_bomb`, `explode`, `game_over`,
  `next_bomb`, `remove_player`, `compute_points` (tested offline:
  `scripts/dev/bomb_rules_test.gd`, step 3n). `_rpc_pass(target)`
  (any_peer, call_local) → `_srv_pass` → broadcast with `last` = {kind
  "pass" / "boom"}; the server ticks the fuse; `finish_round()` ONCE
  `END_SECONDS` after the last bomb.
- Positions are the players' own (like the roulette): the server doesn't
  check the 2.2 m.

### Presentation
- HUD: red band "LA PATATE CHAUDE — bombe n / N" + who has it, players in /
  burnt top-left, the holder's hint + crosshair. First person: the bomb
  under the camera, its spark flickering, a slight tremble. Explosion: a
  glowing fireball (kit emissive, scaled), the slot machine's spark burst,
  `bomb_boom`; mine: an orange flash. Heard / shown only where it's seen
  (sound follows sight). Sounds: reused Kenney files (`bomb_tick`,
  `bomb_pass`, `bomb_boom` in AudioManager.SOUNDS). No new light, material
  kind or shader: perf_scenes `--warmup` 0 frames > 100 ms, ~200-300 img/s.
- Checks: interaction_test (my door then another's with E, the bomb given
  from close only, no return, non-holder refused, explosion = BRÛLÉ,
  finish_round once {me +2, other -3}, the call holds); `test_bomb.sh`
  (step 16, two instances: the client opens its door then the HOST's,
  walks into room 1 and hands the bomb over; it goes off on the host:
  {host -3, client +2}; the fuse never reaches the client; call held).
  Screenshots `bomb_*` (`-- --bomb-only`) reviewed. Not played by humans:
  is 20-40 s right? should others see who has it?

---

## 4m. Mini-Game #12: "Le Black Jack du rat" (2026-10-20)

Files: `scripts/minigame_blackjack.gd`, `scenes/minigame_blackjack.tscn`,
pool id `Game_L`, icon `assets/icons/games/blackjack.png`. Same setting as
§4h/§4i (the house, everyone in their room, doors locked, radio + bubble in
MY room only, calls hold).

### Rules (the owner's idea, details mine — to review)
- One shared deck (52 = 4 of each rank, a fresh one if it runs out), two
  cards each. As = 1 or 11 (`hand_total()` takes the best), 2..10, Valet /
  Dame / Roi = 10 (ranks 1..13, `card_name()`; no suits).
- E on the radio: the hand sheet (modal). TIRER = one more card, over 21 =
  "sauté" (out, 0); RESTER = locked. Busted / standing are PUBLIC (the
  bubble lists each player's card count + "(reste)" / "(sauté)"); the
  cards are not.
- ÉCHANGER: pick one of your cards, then a player still playing → they see
  "X vous propose son 7. Donnez-lui une de vos cartes" (buttons "Donner
  …") or REFUSER; `OFFER_SECONDS` 20; one pending offer per player (as
  giver or receiver); ANNULER. A swap can bust either hand.
- `GAME_SECONDS` 120, or as soon as nobody is playing. Reveal hand by hand
  (`REVEAL_STEP_SECONDS` 1), the best total ≤ 21 wins `POINTS` 3, +1
  (`BLACKJACK_BONUS`) at exactly 21; ties: all; nobody ≤ 21: nobody.

### Server flow (§5)
- Deck, hands and offers are server-only (`_g`); each client gets ITS
  hand and offers (`_rpc_private(hand, offer_in, offer_out)`). RPCs (all
  any_peer + call_local): `_rpc_hit`, `_rpc_stand`, `_rpc_offer(to,
  index)`, `_rpc_answer(accept, index)`, `_rpc_cancel`; validated by the
  static, pure rules (`new_game`, `hit`, `stand`, `offer_refusal`,
  `offer`, `answer`, `cancel_offer`, `expire_offers`, `winners`,
  `compute_points` — `scripts/dev/blackjack_rules_test.gd`, step 3o).
  At the end phase "reveal" FIRST, hands + points broadcast once,
  `reveal_seconds(n)` later `finish_round()` ONCE.
- Checks: interaction_test (draw, my offer accepted, theirs → "Donner",
  nothing secret before the end, stand locks, finish_round once);
  `test_blackjack.sh` (step 17, two instances: the client offers its 8
  from its sheet, the host gives its 10 from its own, draws, both stand:
  19 = 19 → +3 each; no hand in the synced state before the end; call
  held). perf `--warmup` 0 frames > 100 ms. Screenshots `blackjack_*`
  (`-- --blackjack-only`). Not played by humans: 2 min enough? should
  busting stay public?

---

## 4n. Mini-Game #13: "Les chaises musicales" (2026-10-20)

Files: `scripts/minigame_chairs.gd`, `scenes/minigame_chairs.tscn`, pool id
`Game_M`, icon `assets/icons/games/chairs.png`. The house's hall (§4c),
doors locked, hall voice on, calls hold.

### Rules (the owner's idea, details mine — to review)
- Everyone in the hall, in a ring (`RING` 1.6 × 3.9 m) around a row of
  chairs back to back (`chair_transform()`: `DecorFurniture.chair`, its
  collision body in `"interactable_chair"`, meta "chair"):
  `chairs_for(n)` = players still in - 1.
- Round: "ready" (`READY_SECONDS` 3, "MANCHE n — x chaises pour y rats"),
  "music" for a SECRET time (`MUSIC_MIN`..`MUSIC_MAX` = 7..16 s, server
  only), "stop": E on a free chair → `_rpc_sit(chair)` — refused while the
  music plays, if out, already seated, taken, or if the player's position
  is more than `MAX_SIT_DISTANCE` (2.4 m, horizontal) from it. The server
  takes the position from the HOST's own player or from the client's RAT
  (its relayed poses, `house.avatars`) — "la position des rats". Seated:
  teleported onto it, frozen (`player_look` physics off) until the next
  round; everyone sees its rat sitting (`rat_avatar.set_pose_override(
  "emote/4")`: the "chaise invisible" clip, its music NOT played).
  When every chair is taken (or `STOP_SECONDS` 8) whoever stands is out
  ("ÉLIMINÉ" tag, a spectator), a chair goes, next round. The last one in
  wins.
- Points: `ROUND_POINTS` +1 per round survived, `WIN_BONUS` +3 to the
  winner. Nobody sat: everyone out, no winner.
- Music: the server draws a track per round among the owner's emote
  musics that exist (`AudioManager.emote_music_path`), else "saloon"
  (AudioManager.MUSIC), and a start offset; everyone plays the same on an
  AudioStreamPlayer (bus Music); the scene's own music context is "" (no
  Moil underneath).
- During the music (owner 2026-10-24): E on a chair = OUT at once ("trop
  tot", `eliminate()`), and you must keep walking: under `MOVE_SPEED`
  (0.6 m/s) for `still_limit` (2.5 s, after a `MOVE_GRACE` of 1.5 s) =
  out ("immobile"), from the positions (host's player / clients' rats).
  The last one in during the music → the end at once. `state["last_out"]`
  tells everyone who and why.

### Server flow (§5)
- Static, pure: `new_game`, `sit_refusal`, `sit`, `round_over`,
  `end_round`, `game_over`, `next_round`, `remove_player`,
  `compute_points`, the layout (`chair_transform`, `seat_transform`,
  `ring_transform`) — `scripts/dev/chairs_rules_test.gd`, step 3p. The
  music's length never leaves the server; `finish_round()` ONCE
  `END_SECONDS` after the end.
- Checks: interaction_test (1 chair for 2: music, sitting refused, too
  far refused, E from close = seated and frozen, the other out, finish
  once); `test_chairs.sh` (step 18: music on both, the client's early
  seat refused, after the stop it WALKS to the chair (real collisions) and
  sits — the server checked its rat; on the host its rat sits on the
  chair; host out: {host 0, client 4}; call held). perf `--warmup`:
  ~190 img/s; pass 1 alone shows a 110-130 ms first frame, like the
  roulette alone (the first house scene of a run), 0 in pass 2.
  Screenshots `chairs_music`, `chairs_stop` (`-- --chairs-only`).
  Not played by humans.

---

## 4k. The intro cinematic (2026-10-20)

Brief: `docs/PROMPT_CINEMATIQUE.md`. Files: `scripts/intro/intro_cinematic.gd`
(the director: sets, actors, camera, timeline, UI, skip, wait),
`scripts/intro/intro_rig.gd` (hands by two-bone IK + the bodybuilder
poses), `scenes/intro_cinematic.tscn` (bare `Node3D`), the casino in
`scripts/decor/decor_casino.gd` (+ `DecorProps.roulette_table`,
`floor_grate`, `casino_stool`), the bouncers in `rat_outfit.gd`
(`variant = "bouncer"`). Match flow: GameManager's `INTRO` (§3).

### The story, shot by shot (`SHOTS`, ~30 s, `GameManager.INTRO_SECONDS`)
- 0–2 card "Il était une fois un rat / qui croyait en sa chance." (VT323,
  flickering like a neon; the rain). 2–6.5 the casino: wide travelling,
  then his profile at the lever; the SOLDE counter (HUD) loses a bet per
  pull, 1 000 $ → 0, pulls faster and faster (`slot_machine_view.pull_lever()`
  while the reel still spins). 6.5–8.7 the DÉ-JACKPOT -67 show (the
  view's own, unused since the balance audit), he recoils (Hit_Chest).
  8.7–10.6 pockets turned out + shrug, the last coin bounces, rolls on its
  edge and drops into the floor drain. 10.6–12.4 on his knees
  (Fixing_Kneeling), the machine says "FAUCHÉ", sad pizzicato, the saloon
  music fades out. 12.4–15.3 the bouncers walk in from both sides
  (Walk_Formal, heavy steps), double biceps then "most muscular", camera
  flash each. 15.3–16.7 they grab his wrists and lift him (his legs pedal:
  Jog_Fwd in the air). 16.7–18.3 down the house's hall to HIS door.
  18.3–19.7 thrown in (a flip, A_TPose), flat on the rug (Death01's last
  frame). 19.7–20.9 the door SLAMS (`room_door.slam()`: visual, local —
  in the game a door still never closes). 20.9–29.7 the radio lights up
  (static), he gets up (Crouch_Idle → Idle), the bubble types the
  message (`RADIO_LINES`, `radio_text_at(t)` pure, 36 chars/s, complete at
  27.8 s), close-up on his face, then he turns to the red phone (one ring).
  29.7 black, "RATSCAL".
- Texts tightened from the brief: "TA LIBERTÉ ? GAGNE LE JEU." and
  "BONNE CHANCE. (ON RIGOLE : Y'EN A PAS.)". No spoken dialogue.
- Mise en scène: cuts + slow travellings (`_cam(from, look, fov, to,
  look2)`, smoothstepped), camera shake (`_shake_for`), letterbox bars,
  DecorKit's grain / vignette. The room is the LOCAL player's own number
  (`room_number`, from `NetworkManager.players`), so everyone sees their
  own door.

### How it's built
- Sets, far apart and only drawn when the camera is in them: the casino
  at `CASINO_ORIGIN` (decor_casino.gd: carpet, wallpaper, neon strips, the
  big "SCAM CASINO" sign, 4 decor machines without their glow light, the
  hero `slot_machine_view.gd`, stools, a roulette table under its lamp,
  velvet ropes, the drain; 5 lights), and the house: the real hall
  (`DecorHall`), the 7 other rooms' shut doors only, and the player's room
  furnished (+ the radio `DecorProps.radio` and a `score_bubble.gd`).
  Layers like house.gd: hall bit 0 (its lights cull to it), the room its
  bit, the door both; the rats switch as they cross the doorway. Sound
  follows the set (`Ambient_*` muted when not drawn).
- Actors = `rat_avatar.gd` puppets (no snapshots: `house` null, no name),
  clips from the cinematic's own library `cine/…` (`CINE_CLIPS`, UAL, root
  motion stripped), passed as `rat_avatar.extra_libraries` BEFORE
  add_child. ⚠️ Adding it with `anim.add_animation_library()` after the
  rat's `_ready` (its idle already started) crashed the engine natively
  (signal 11, a frame later, headless and windowed — found 2026-10-20 when
  the emote library grew); `extra_libraries` adds it with the others,
  before anything plays. Don't add an AnimationLibrary to a live rat. Each has an `intro_rig.gd` after PoseTweaks:
  `reach(side, world_point, weight)` (the lever's ball, the pockets, the
  carry grips), `pose = "biceps" / "crab"` + `pose_weight`.
- The bouncers: the same rat ×1.22, `outfit_variant = "bouncer"`: a white
  ribbed tank top painted like the jacket (`painted_mesh(..., "tank")`:
  torso bones only, bare shoulders, scooped neck, cached per kind; the denim
  shader with other colors — no new shader), sunglasses, a gold chain + "$"
  medallion, and `BOUNCER_BULK` (PoseTweaks `_pump()`: torso, shoulders,
  arms, neck scaled uniformly after the animation, a child joint keeps its
  place on its scaled parent; head ×0.8; `flex` swells it in the poses).
  The rig's rest pose makes them look up: their `head_pitch` is -0.6.
- Timeline: `_update(t)` enters every shot it passes (`_enter_shot`, the
  cut) and ticks the current one (`_tick_shot(lt)`); one-off cues fire once
  (`_cue`), late if a frame jumps (dev_speed). Coin and radio text are
  functions of `t`.

### Network / players (GameManager INTRO, §3)
- Nothing synced while it plays (deterministic). End or skip → `finished`
  (once), `GameManager.request_intro_done()`; since 2026-10-24 a skip is a
  VOTE: the cinematic keeps playing for that player ("Vous passez — elle
  s'arrête quand tout le monde passe (n / N)") until everyone has voted or
  watched it; both show "En attente des autres joueurs...
  (n / N)" until the server changes the scene. A late loader with less
  than `MIN_SECONDS_TO_PLAY` (4) before the safety limit goes straight to
  the wait.
- Skip: hold `skip_cinematic` (Space) `SKIP_HOLD_SECONDS` (1): a ring fills,
  "Maintenir ESPACE pour passer"; letting go empties it.
- Calls hold (the voice is the autoloads'); the scene adds the call strip
  (call_ui.gd: F / G), the Escape menu (options_overlay.gd: cursor shown
  while open) and the easter egg's flip.
- Music context "intro" (AudioManager: the saloon carries on), faded to
  silence at "broke"; sounds = existing files under new ids (`intro_*`
  in `AudioManager.SOUNDS`, nothing downloaded).

### Checks
- `scripts/dev/intro_test.gd` (step 3m, offline): shots in order, the
  radio's text complete 2 s before the end; DÉMARRER → INTRO → the scene,
  played at time_scale 8: `finished` once, not skipped, at 30 s, the round
  only after; holding 0.5 s doesn't skip, 1 s does (frozen, "(1 / 2)"),
  the round waits, the other leaves → round; safety limit 5 s → round,
  the cinematic cut mid-way.
- `scripts/dev/test_intro.sh` (step 15, two instances over ENet, a call
  IN_CALL with voice the whole time): the client skips at ~2.5 s and waits
  "(1 / 2)", the host watches to 30 s, the round starts right after the
  host's end; then a 6 s limit: the host skips, the client's cinematic is
  cut at 6 s, the round starts. ~50 voice packets/s throughout.
- `perf_scenes.tscn -- --warmup --only=intro`: 0 frames > 100 ms, ~300-550
  img/s (shader_warmup.gd has stages for a bouncer, the casino's meshes,
  the clips and the card fonts). Screenshots: `screenshot_ui.tscn --
  --intro-only` (`intro_*`, one per shot; `--intro-at=T1,T2` for others).

---

## 5. Key Guidelines & Code Conventions

(See also §10 for everything added on 2026-12-29.)

### Server authority
- Host is **always peer id `1`**, always a player (no dedicated-server
  support currently — see `scripts/server.gd` note in §2). "Is this the
  host" is checked as `multiplayer.is_server()` or `sender_id == 1`,
  interchangeably, throughout the codebase.
- State-changing actions go: client calls an RPC targeting the server →
  server validates → server mutates its own authoritative copy → server
  broadcasts the new state to everyone (including itself) → every peer's
  UI redraws from the broadcast copy. No peer ever trusts a value it
  computed locally for anything that affects scoring or match state.

### The `call_local` RPC gotcha — has already caused two real bugs
When the **host** calls `.rpc_id(1, ...)` — targeting itself — on an RPC
**not** marked `call_local`, Godot does nothing locally. This silently
broke `CallManager`'s original `request_roster` early in this project, and
`minigame_two_buttons.gd`'s `_rpc_submit_choice` later (the host's own
button presses never registered). The fix is always the same:

	@rpc("any_peer", "call_local", "reliable")

on anything a peer might call on itself. Default to `call_local` on every
new "any_peer" RPC unless there's a specific reason not to.

### Script attachment order
A node's script must be set **before** `add_child()` is called on it, not
after — `_ready()` (and anything relying on `@onready` vars) fires once,
the moment a node enters the tree, and never re-fires if the script arrives
later. This exact bug hit `minigame_two_buttons.gd`'s player-spawning code
(`add_child()` was called before `set_script()`, so the controller's
`_ready()` — which creates the interaction raycast and captures the mouse —
silently never ran). Pattern to follow, used throughout: build the node,
`set_script()` and set any script-defined properties, build and attach ALL
its children, **then** `add_child()` it into the live scene last.

### Mouse capture / UI-open aggregation
`player_look.gd` has a single `_is_ui_open()` check gating both the
"Escape/click recaptures the mouse" logic in `_unhandled_input()` and an
automatic `_sync_mouse_mode_to_ui()` call added to its existing `_process()`
that forces `Input.mouse_mode` to `VISIBLE` the instant any tracked UI opens
and back to `CAPTURED` the instant none are open. **Every UI surface that
should block camera input must be added to `_is_ui_open()`** — currently:
`_call_ui.is_open()` (the phone panel) and `_game_ui.is_blocking()` (Lobby/
Scoreboard/Final Results overlay, which just returns its own `.visible`;
Tab hides it so players can walk to the phone in the lobby, and it comes
back by itself on the next match-state change).
If a new overlay is added later, it needs an `is_open()`/`is_blocking()`-
style method and a line added to this check, or the old "click recaptures
the mouse instead of hitting a button" bug will come back for that overlay
specifically. Any `CanvasLayer` overlay meant to be modal (blocks the 3D
world) must also set its full-rect hit-test container to
`Control.MOUSE_FILTER_STOP`, not the default/`IGNORE` — `game_ui.gd` had
this backwards initially.

### Per-turn state resets in synced mini-games
A mini-game's `_srv_start_turn()` and `_srv_resolve_turn()` broadcast under
the **same** `turn_number` (start, then that same turn's resolution) —
**only `_srv_start_turn()` increments it**. UI/interaction code that wants
to reset per-turn state (like "have I already chosen this turn") on a
genuinely new turn must track the last-seen `turn_number` itself and only
reset when it changes, not on every incoming broadcast — otherwise the
resolution broadcast re-enables an already-locked choice. See
`_last_seen_turn_number` in `minigame_two_buttons.gd` for the pattern.

### EOS P2P socket ids
Must be alphanumeric only (`0-9A-Za-z`), non-empty, under 32 characters.
GD-EOS's socket constructor silently produces an empty internal name
otherwise, and `EOSMultiplayerPeer.create_server()`/`create_client()` both
fail with `ERR_CANT_CREATE`. This is why `NetworkManager.SOCKET_ID` is
`"RatscalCall"`, not something with a hyphen.

### Never break
- The autoloads and their script paths in Project Settings.
- Match scene changes go through `Transition.change_scene()` (GameManager
  does it); `NetworkManager.leave_session()` must keep calling
  `Transition.cancel()` first, or a change still fading would load a game
  scene after leaving.
- `NetworkManager.player_registered` is emitted BEFORE `_sync_player_list`:
  GameManager's reconnection changes the newcomer's room in that window.
- User-facing strings carry their accents; reason CODES compared by code
  or tests stay ASCII.
- `NetworkManager.use_peer()` to install a MultiplayerPeer — never
  `multiplayer.multiplayer_peer = ...` directly, or packets over 1170 bytes
  are lost again on EOS (§2).
- Keys go through `Controls` actions, never `event.keycode == KEY_X`
  (except Escape): a hardcoded key can't be rebound (§2).
- The bus names (`Music`, `Sfx`, `Ui`, `Ambience`, `Voice`, `VoiceHall`, and the muted
  `VoiceCapture` voice_channel.gd creates) — settings and players route by
  name. Every new sound goes through `AudioManager.SOUNDS` (or an
  `AmbientPlayer` in the decor) and gets a line in CREDITS.md.
- `res://.env` must stay gitignored; never hardcode real EOS credentials
  into any script.
- The `finish_round(scores: Dictionary)` contract — any new mini-game must
  call it exactly once, server-side, with the full match's point totals for
  that mini-game.

---

## 6. Verified vs. Not Yet Verified

**Verified with real, separate networked game instances (by the project
owner):** hosting, joining, the lobby/room browser, the basic call system,
and the mouse-capture-vs-click fix for the main Lobby overlay.

**Sandbox-verified only (by Claude, automated/headless Godot instances —
not yet exercised in the real running game):**
- The full 10-round `GameManager` loop end-to-end, including the
  scene-change-back-to-lobby fix.
- "The Two Buttons" scoring/pairing/bench-rotation math (2-player and
  3-player scenarios, hand-checked against the logs turn by turn).
- Raycast interaction detection for the phone and both buttons, using
  camera aiming that matches real mouse-look (yaw on the body, pitch on the
  head) — confirmed via real physics queries, not just logic review.
- The script-attachment-order fix for the mini-game's player spawn.
- Call system + voice pipeline (`scripts/dev/test_call.sh`, also step 4 of
  `scripts/dev/check_project.sh`): two headless instances over **localhost
  ENet, not EOS**. Once IN_CALL the host starts a real match:
  the call must stay IN_CALL with voice flowing through the whole match —
  both real mini-games (Two Buttons + slot machine, shuffle-bag order),
  each followed by its scoreboard in the room (4 scene changes, voice
  counted per phase) — ending only when the client presses G in the room —
  the owner's rule "only a player hanging up ends a call". In the slot
  machine the client pulls the lever once: the draw goes client → host →
  client over the network and must equal that round's score. Also with a synthetic tone instead of the mic and simulated
  44.1/48 kHz mix rates. Confirms state transitions, host relay, ~50
  packets/s each way, and correct pitch after resampling. `VoiceChannel`
  sends 16 kHz mono 16-bit PCM as unreliable RPCs via the host (no
  WebRTC); see its header comment.
- Same voice test (before the slot machine existed) against an **exported release .exe**
  (`test_call.sh --exe Build_Windows/Ratscal.exe`, launched via main.gd's
  `--dev-scene=` hook since release binaries refuse scene paths), and with
  the **real microphone + WASAPI** (`--real-audio`): 50 packets/s captured
  and delivered both ways, 0 loss. Note: ENet's packet throttle drops
  unreliable packets on RTT jitter (cost ~60% of host->client voice with a
  real mic); call_test.gd disables it — it's a test-transport artifact, the
  game runs on EOS P2P.

- "Machine à sous" (2026-10-13): interaction_test (aim, E draws, server
  records it, points hidden until the reel stops, second E and a direct
  RPC during the animation refused, whole 45 s at 30x with repeated draws,
  `finish_round` exactly once with every draw counted, no draw after the
  end), `slot_distribution_test` (100 000 draws with the server's
  `draw_prize`, every lot within 5 sigma of its weight, weights sum to
  1000 and are symmetric, step 3c of check_project.sh), the networked
  draw in test_call.sh, perf_scenes with `--warmup` (0 frames > 100 ms,
  jackpot show included via `dev_play_show()`), screenshots reviewed
  (`slot_*` + `view_slots_*`). Sounds only played on the Dummy driver
  (headless) — never heard. Not tested in an exported .exe, not played by
  a human, not over EOS.

- The shared house (2026-10-13, §4c): `interaction_test` (room.tscn's door
  locked; in "Hall libre": spawn in my room, only my room drawn; doors not
  allowed → E and a direct RPC refused; another player's door refused by the
  server; allowed → E opens my door, the leaf turns, the hall is drawn; I
  walk out through it and back with real collisions (move_and_slide — the
  controller doesn't move headless, no captured mouse); a shut door stops
  me; an open door stays open and offers nothing; phone in my room;
  `finish_round` once with 0 for all), `test_house.sh` (step 5 of
  check_project.sh: two headless instances over localhost ENet, a call
  IN_CALL with voice the whole time; each spawns in its room; the client's
  direct RPC on the host's door refused; the client opens its door with E,
  the host sees it open and swung; the client walks out and back; on the
  host its rat follows — poses relayed, interpolated (≈130 distinct
  positions for ≈25 packets, max 4 cm per frame), within 30 cm of where the
  client stopped, right zone, idle when stopped, handset at the ear; the
  host's rat hidden from the client (room 1 shut); round ends — since
  2026-10-13 test_house.sh plays Game_C = "Pair ou impair", so the client,
  out alone, gets -2 and the host 0 — back in the room the client hangs
  up). perf_scenes with `--warmup`
  (`minigame_hall_free.tscn`: 0 frames > 100 ms, ~330 img/s in my room,
  ~186 img/s worst case — 8 doors open, 7 rats walking in the hall — AMD
  Radeon integrated, 1152x648; with the real rat: ~320 img/s / ~190 img/s
  worst case, scene `_ready` ~310 ms). Emotes: interaction_test (Ctrl opens
  the wheel and blocks the camera, pointing right + release = emote 2 in
  the pose flags, moving stops it, release in the middle = nothing; since
  2026-10-20 also H opens the grid (modal, a tile per emote with its music
  or "pas de musique"), tile 3 = La boxe with its music (a stand-in file),
  moving stops both, H / Escape close; another player's rat doing emote 4
  in my room plays its music, silent once in its shut room),
  test_house.sh (the client dances with the wheel, the host's rat plays
  `emote/2` and has its music, silent: the host is shut in its room; then
  it stops when the client walks). Screenshots reviewed
  (`house_*`, `rat_*` incl. `rat_closeup`, `rat_emote_1..5_*`,
  `ui_emote_wheel`, `ui_emote_grid`; `rat_dragon_left / middle / right` for
  emote 6, a first pass tuned from these stills only — never seen in
  motion). Not over EOS, not played by a human,
  not in an exported .exe; no emote music has been heard (the owner's
  folder is empty).

- "Pair ou impair" (2026-10-13, §4d): `pair_impair_score_test` (step 3d of
  check_project.sh: the pure `compute_points` with 0, 1, 2, 3 and 8 open
  doors out of 8 players, non-openers 0, count order, arguments untouched,
  a leaver who opened keeps their points, an open room with nobody ignored,
  verdict texts, `count_seconds(8)` ≤ 15 s); interaction_test (the rule in
  my room's bubble and in room 2's, only mine drawn; E opens my door, I
  walk out into the hall and back in: still out (HUD + server state); at
  0:00 the doors are locked when the count is broadcast; the bubble shows
  "IMPAIR !" with "Moi -2"; `finish_round` once {1: -2, 2: 0}; second game
  with the other player out: after 0:00 my E and a direct RPC are refused
  ("portes non autorisees"), `finish_round` once {1: 0, 2: -2});
  `test_pair_impair.sh` (step 6: two headless instances over localhost
  ENet, a call IN_CALL with voice the whole time, two rounds of Game_C in
  one match: both open with E — the host's through call_local, the
  client's over the network — +2 / +2; only the host opens -2 / 0, and the
  client's open RPC sent straight to the server after it announced 0:00 is
  refused, its door stays shut, score unchanged; ~375 voice packets across
  both rounds; the client hangs up in the room). perf_scenes with
  `--warmup` (`minigame_pair_impair.tscn`, replaces hall_free in the list:
  0 frames > 100 ms, ~220-280 img/s in my room, ~170 img/s worst case — 8
  doors open, 7 rats, 8 bubbles; `_ready` ~330 ms). Screenshots reviewed
  (`pair_rule_bubble`, `pair_hall_round`, `pair_count`,
  `pair_verdict_odd`, `pair_verdict_even`; `ui_lobby` with the display
  names). Sounds only played on the Dummy driver — never heard. Not over
  EOS, not played by a human, not in an exported .exe.

- Sound (2026-10-13, §9): `audio_test` (step 3e of check_project.sh: the
  buses + the Voice effects, all 46 sounds (63 files) and both music
  tracks load, loops loop; a volume moves its bus, 0 mutes it, the phone
  filter toggles the effects, settings save + load in a test file; music
  context per scene, crossfade, "no music in mini-games"; a button / a
  checkbox play their sound; O opens / closes the options (modal); room.tscn
  has 5 ambient sources playing, 3 footsteps on wood over 4.4 m; the phone:
  RINGING rings in 2D and from MY phone in 3D, IN_CALL = pickup + line hiss
  + music -10 dB / ambience -6 dB, the other side hangs up = handset +
  busy, CALLING = rotary dial then ringback, I hang up = no busy; the house:
  only my room's sources play, the hall's and room 2's are stopped, another
  player's ringing phone is silent unseen, door 3 opening isn't heard from
  my shut room, mine is, a locked door rattles, carpet steps in the hall, a
  rat walking in front of me makes steps; one jingle per match state). The
  call / house / Pair ou impair two-instance tests all run with the
  AudioManager active. perf_scenes `--warmup` unchanged (0 frames > 100 ms,
  ~172 img/s worst case in the house). Screenshots `ui_options_menu`,
  `ui_options_game` reviewed. **Nothing has been heard**: headless =
  Dummy driver. Levels, the synthesized sounds' quality, the music choice
  and the phone filter's intelligibility need a human ear.

- "La radio" (2026-10-16, §4e): `radio_score_test` (step 3f: 14 000 draws
  for 2 to 8 players, every room once, never a fixed point, two swaps
  possible at 4 (uniform, not only cycles), argument untouched; all right
  7/7 with my own room ignored, all wrong, duplicates, a tie = both +5,
  nobody right = nobody, a leaver, 2 players); interaction_test (a call in
  progress cut on entry, secret room = the other one at 2, voice disguised,
  anonymous phone: panel "Chambre 1 — libre" without a name, strip "Appel
  vers Chambre 1", a real id shows no name, roster only anonymous ids; E on
  the radio opens the modal sheet, a bad direct RPC is cleaned, ">" puts
  "Autre" behind room 1; nothing secret in the state before 0:00; an answer
  after 0:00 refused; the bubble reveals then "GAGNANT : Moi"; finish_round
  once {1: 5, 2: 0}; anonymous mode and disguise off after the scene; and
  room.tscn's phone reads "Chambre 2 — Autre"); `test_radio.sh` (step 7:
  two headless instances over localhost ENet: the lobby call cut, secret
  rooms swapped, the client calls the other ROOM through the anonymous
  roster, the host answers, each measures the other's disguised test tone —
  client 561 Hz for 440 × 1.28, host 512 Hz for 660 × 0.78 — 17-18 ids
  received in anonymous mode, all anonymous, no table before 0:00; the
  client's right answer = {host: 0, client: 5}; the in-game call holds into
  the lobby, relabeled to real ids, voice still flowing; the client hangs
  up). perf_scenes `--warmup` (0 frames > 100 ms). Screenshots reviewed
  (`radio_bubble`, `radio_answers`, `radio_phone_anonymous`,
  `radio_in_call`, `radio_reveal`, `radio_verdict`, `radio_phone_named`,
  `ui_lobby_tiles`). The disguise has NEVER been heard on a real voice
  (intelligibility, how well it hides someone): needs the owner's ears.
  Not over EOS, not played by a human, not in an exported .exe.

- "La roulette russe" + the hall voice (2026-10-17, §4c / §4f):
  `roulette_rules_test` (step 3g: 17..100 %; 60 000 loads fired to the
  end — the real bullet at each shot 1 time in 6 and, after k blanks, the
  next real 1 / (6 - k) (0.167, 0.201, 0.246, 0.332, 0.502, 1.0); blank on
  myself keeps it, on someone else passes it; refusals; a death reloads
  and gives the gun to a living player; 300 games each at 2 and 8 players
  to the survivor (+5 / 0); leavers; arguments untouched; the ring inside
  the hall's free middle, facing its center); interaction_test (call cut,
  I start in the hall with the hall voice on, my door locked; holding the
  gun 17 %, aiming at the other's rat from 4.4 m + E: blank, gun passed,
  20 %, their rat holds it; my R / a direct RPC refused; a living player's
  call refused; their 10 s run out → the shot on them, real, their rat
  falls, finish_round once {1: 5, 2: 0}; then R on myself, real: I wake up
  in my room, hall voice off, {1: 0, 2: 5}; two dead may call each other);
  `test_roulette.sh` (step 8: two headless instances over localhost ENet:
  the lobby call cut; in the hall each hears the other's test tone through
  the hall voice, no call — host 660 Hz, client 440 Hz, ~98 packets in
  2 s; the client aims at the host's rat + E: blank, the gun goes to the
  host (20 %); the host presses R: real, its rat falls on the client's
  screen, it wakes up in room 1 and the hall voice stops both ways; the
  client's call to the dead host refused; no "bullet" in any state the
  client got; scores {host: 0, client: 5}; back in the lobby a call works
  again). perf_scenes `--warmup` all scenes 0 frames > 100 ms (the mic
  open on entering the hall WAS a 190 ms frame: fixed, §4c). Screenshots
  reviewed (`roulette_ring`, `roulette_rat_gun`, `roulette_holder_aim`,
  `roulette_bang`, `roulette_dead_room`). The hall voice has never been
  heard with a real mic (level of the gate, echo with speakers), not over
  EOS, not played by a human, not in an exported .exe.

- "Le clown" (2026-10-17, §4g): `clown_rules_test` (step 3h: 14 000 draws
  for 2 to 8 players — always 3 differences, only real options, the odd
  one ~1/n, each part ~1/2; points: all right, none, no answer, the odd
  one naming themselves, a leaver; 3:30); interaction_test (a call holds;
  my room, door locked; my look only, nothing secret synced before 0:00;
  my rat wears it, on the mirror-only layer; the mirror camera is the
  reflection of my eye; E on the radio → modal sheet → "Autre" kept by the
  server, an invalid / after-0:00 answer refused; reveal; finish_round once
  {1: 5, 2: 0}); `test_clown.sh` (step 9: two headless instances over
  localhost ENet, the lobby call IN_CALL with voice the whole game (~420
  packets); the client gets its 6-part look; the host names the client
  (the odd one), the client names the host, its change after 0:00 is
  refused; scores {host: 5, client: 0}). perf_scenes `--warmup`.
  Screenshots reviewed (`clown_mirror`, `clown_costumes`, `clown_closeup`,
  `clown_radio`, `clown_sheet`, `clown_reveal`). Not over EOS, not played
  by a human, not in an exported .exe.

- "On fait la paire" (2026-10-17, §4h): `pair_rules_test` (step 3i: the
  owner's example, a pair, choices not returned, a triangle, oneself, 4
  pairs at 8, a leaver, 7 000 random games of 2 to 8 against a brute-force
  count, 2:30); interaction_test (my room, door locked; E on the radio →
  the sheet without me → the other one kept; myself / an unknown peer
  refused; nothing synced before 0:00; mutual → the bubble announces the
  pair, finish_round once {1: 2, 2: 2}); `test_pair.sh` (step 10: two
  headless instances over localhost ENet, the lobby call IN_CALL with
  voice through two rounds: mutual +2 / +2; then the client's pick sent
  after 0:00 refused: 0 / 0; no choice synced before 0:00). perf_scenes
  `--warmup`. Screenshots reviewed (`paire_radio`, `paire_sheet`,
  `paire_reveal`). Not over EOS, not played by a human.

- "Le nombre du milieu" (2026-10-17, §4i): `middle_rules_test` (step 3j:
  the owner's example, ties, nobody, one number, negatives / decimals /
  ±1e300, what the field accepts and refuses, 7 000 random games against
  a brute-force count, 2:30); interaction_test (my room, door locked; E →
  the field: "abc" refused, "3,5" kept and the sheet closes; nothing
  synced before 0:00; a change after 0:00 refused; the bubble gives the
  average; finish_round once, the closest +3); `test_middle.sh` (step 11:
  two instances over localhost ENet, the call held through two rounds:
  10 and the client's "-2,5" (exact over the network) → +3 / +3; then the
  client's late number refused → 3 / 0). perf_scenes `--warmup` (one run
  showed a 105 ms first frame on the very first scene after the warm-up,
  two re-runs 67-71 ms: noise). Screenshots reviewed (`middle_radio`,
  `middle_sheet`, `middle_reveal`). Not over EOS, not played by a human.

- "Le vote" bienveillant / malveillant (2026-10-17, §4j):
  `vote_rules_test` (step 3k: tally, +2 / -2 to the most voted, ties,
  nobody, 7 000 random games of 2 to 8, both variants, against a brute
  force; 1:30); interaction_test (both scenes: in the hall, doors locked;
  aiming at a rat from 4 m + E votes, "1 vote" under its name; aiming at
  the other moves the vote; a vote for myself / after 0:00 refused;
  finish_round once: benevolent {3: +2}, malicious {me: -2});
  `test_vote.sh` (step 12: two instances over localhost ENet, Game_I +
  Game_J in shuffle-bag order, the call held: the voter aims at the
  other's rat + E and sees "1 vote" under its name; benevolent host +2;
  malicious client -2 with its vote sent after 0:00 refused). The roulette
  tests re-run green after the aiming moved to player_aim.gd. perf_scenes
  `--warmup` (0 frames > 100 ms, ~290 img/s). Screenshots reviewed
  (`vote_good_aim`, `vote_bad_end`). Not over EOS, not played by a human.

- The end-of-match recap (2026-10-17, §3): `recap_test` (step 3l:
  `build_pages()` running totals, a player missing from a round = 0;
  GameManager's history over 3 finished rounds and the final scores; at
  FINAL_RESULTS game_ui shows the recap, modal; page 1 "LA ROULETTE
  RUSSE" / "+5 A SURVÉCU", 5 blocks and total 5 once played out; the arrow
  key → page 2: -67 = 12 red blocks + "-67", total -62; pages advance by
  themselves to the ranking; 1st place, the host's button). Screenshots
  reviewed (`recap_roulette`, `recap_clown`, `recap_slots`,
  `recap_ranking`). Not seen at the end of a real 10-round match.

- Playtest feedback pass (2026-10-19): check_project.sh green with the
  new step 13 (`test_three.sh`: client↔client call through the host relay,
  tones measured both ways; a 2208-byte FINAL_RESULTS state split into 3
  pieces and reassembled on both clients) — every two-instance test now
  runs through FragmentingPeer too. middle_rules_test (the -100..100 limit
  and its messages), interaction_test (Two Buttons 5 × 30 s, "> VOUS +
  Autre" on the bubble, partner on the HUD, nothing on the wall sign).
  Screenshots reviewed: `ui_tutorial`, `ui_options_controls`,
  `two_buttons_bubble`, `ui_scoreboard_peek`, `ui_lobby_tiles`. NOT
  verified: FragmentingPeer over real EOS (it is plain GDScript over the
  same put/get_packet API, but untested on GD-EOS), rebinding / sensitivity
  / the easter egg's flip by a human, the tutorial in a real match.
  Exported Build_Windows/Ratscal.exe (2026-10-19): the rat icon is
  embedded (extracted back with System.Drawing) and `test_call.sh --exe`
  passes; the previous build is kept as Ratscal_backup_2026-10-17.exe.

- The intro cinematic (2026-10-20, §4k): `intro_test` (step 3m) and
  `test_intro.sh` (step 15) green, perf_scenes `--warmup` 0 frames > 100 ms,
  the 20 `intro_*` screenshots reviewed (and the bouncer checked front /
  side / posing in a throw-away probe). Its sounds were never heard (Dummy
  driver), nobody has watched it in motion at real speed in a real match,
  not over EOS, not in an exported .exe.

- Quality-of-life pass (2026-11-16): `qol_test` (step 3q of
  check_project.sh, offline): returning_peer / migrate_peer; a player
  re-registered under a new peer id mid-match gets score, history, name
  and room back (room given to someone else meanwhile: another one), a
  stranger starts at 0, nothing moves in the lobby; rounds 5 accepted, 7
  refused, FINAL_RESULTS after 5, no change outside the lobby;
  is_speaking (quiet packet no, loud yes, off after the hold) + the meter;
  the reminder only in the last 20 s and only while missing; VideoSettings
  clamps, sets the screen effect's grain to 0, saves and reloads; the Tab
  panel's rules column; game_ui's "PARTIE EN COURS" after 1.5 s; the
  spectator view in the house (V ignored unless allowed, hall 1, hall 2,
  back, player frozen, hall drawn, hall voice still off); Transition (black
  first, scene changed under it, gone after the title, cancel()).
  `test_reconnect.sh` (step 19, two instances over localhost ENet, a match
  of slot machines): the client, given 7 points, drops out mid-round and
  joins again under a new peer id; the host has its 7 points, name and room
  2 under the new id (old id gone); the client lands in room.tscn with the
  "PARTIE EN COURS" panel and its 7 points; the round ends: still 7; the
  host's next round takes the client into the mini-game with it.
  NOT verified: any of it by a human or on screen — the fade's feel, the
  "<))" and the bars with a real voice (is `SPEAK_RMS` 0.02 right for a
  quiet mic?), the spectator cameras' framing, the display options' effect
  on a slow PC, the lobby's rounds picker by click; reconnection over EOS
  (is a lobby still joinable mid-match after a crash, does EOS free the
  crashed member's slot in time?) and into a HOUSE mini-game in progress
  (only the slot machine was run).

**NOT verified at all:**
- `player_look.gd`'s mouse-capture patches are confirmed present in the
  file (2026-10-04), but not yet exercised in the running game.
- Avatar poses and door RPCs over real EOS P2P (packets are 33 bytes +
  RPC header, far under the 1170-byte limit — not observed on EOS).
- Actual WASD walking-into-interaction-range (only fixed-position raycast
  detection was tested).
- Voice with a **real microphone, real speakers, and real EOS P2P**
  (unreliable packets ~700 bytes, under EOS's 1170-byte limit — not yet
  observed on EOS itself).
- Dedicated-server mode (`scripts/server.gd`) under EOS — known broken, not
  attempted.

---

## 7. Backlog / Open Items

- (2026-11-16) QoL pass follow-ups: the reconnection over EOS, and during
  each house mini-game; a late joiner could enter the
  running mini-game for the simple ones (needs each game to accept a
  newcomer); the owner's other suggestions not done yet — mute key + mic
  level meter, smart tutorial (first time only), auto-advancing
  scoreboard, phone (missed calls, 1-8 speed dial, beep before the 15 s
  cut), a color per player, lobby (copy the code, private room, kick),
  resolution scale.

- (2026-10-19) "A talks to B, B to C, but not A to C" in the first real
  4-player match: not reproduced. The host log showed client↔client calls
  connected and relayed (~100 packets/s, almost no rejections) — whether
  the receiving clients played them is unknown (their logs weren't kept).
  The lost >1170-byte packets were a real bug (fixed, §2) but don't
  obviously explain it. Next time: ask the players for THEIR
  user://logs/godot.log ([VoiceChannel <id>] lines: rx per second).
- (2026-10-24) interaction_test's "Pair ou impair : impossible de rentrer
  dans ma chambre" failed once inside a full check_project.sh run, then
  passed 3 times alone: its walks have a fixed 4 s budget per point, so a
  busy machine can starve them. Watch it; give `_walk` more time if it
  repeats.
- (2026-10-19) That same host log had ~1000 "String formatting error:
  unsupported format character" lines, one per frame for a stretch of La
  roulette and later rounds — source not found (no bad literal in the
  scripts; maybe a format string built from a player's name). The log was
  rotated away by test runs before it could be pinned down: copy
  user://logs before running tests.

- (Fixed 2026-10-05) call_ui.gd had been overwritten with a copy of the
  match overlay on 2026-10-04 (no backup) — the phone UI was rewritten and
  the fixed overlay moved back to game_ui.gd. The room phone, Tab toggle,
  mini-game phone + pedestals are covered by `scripts/dev/interaction_test`
  (step 3b of check_project.sh); `test_call.sh` now drives calls through
  the real phone UI. Not yet played by a human.
- First-time shader compiles froze slower PCs on entering room.tscn /
  the mini-game ("ne répond pas" on the joining PC, 2026-10-05).
  `scripts/shader_warmup.gd` (started by main.gd) builds the decor kit's
  real props one per stage in a hidden SubViewport behind the menu — see
  §8 for keeping it in sync. `NetworkManager._process` logs any frame
  >= 500 ms as `[Perf] image bloquee` in user://logs/godot.log;
  `scripts/dev/perf_scenes.tscn` (windowed, optional `-- --warmup`) times
  first scene loads and the steady frame rate (vsync off). 2026-10-12, this
  PC (AMD Radeon integrated, 1152x648), fully furnished room: 0 frames
  > 100 ms after warm-up, ~230-260 img/s; scene `_ready()` 30-160 ms thanks
  to DecorKit's mesh cache (it was 500-800 ms without it — §8).
- Graphics overhaul follow-ups: the slower test PC's frame rate at 1080p is
  not measured yet (run perf_scenes there; if < 60 img/s, first knobs are
  `glow_enabled`, the lamp spot's `shadow_enabled` and the screen grain in
  decor_kit.gd). The wall sign / HUD strings still have no accents
  (Caveat and VT323 support them). The door is real since 2026-10-13 and
  opens onto the shared house's hall (§4c).
- (Fixed 2026-10-13) interaction_test's slot machine check "pas de phase de
  fin" was flaky: the closing phase can last a single frame when no draw is
  running at 0:00; it now watches the broadcast instead of polling.
- (Done 2026-10-13) Mini-game #3 in the house: "Pair ou impair" (§4d). Not
  played by humans yet: is 60 s long enough to call around at 8? Are the
  ±2 worth the risk next to the slot machine's ±67? Its sounds were never
  heard. The HUD count block can overlap the room's bubble when looking up
  at it from close by (3D vs 2D, depends on the view).
- (Fixed 2026-10-13) house_test.gd checked the round's scores on EVERY
  SCOREBOARD broadcast, and GameManager re-broadcasts it when the client
  leaves: harmless with "all 0", wrong with real scores. It checks once now.
- "La radio" (§4e) open points for the owner: the disguise's sound (pitch
  values, intelligibility, maybe hearing my own disguised voice); answers
  changeable until 0:00 (or a separate answer
  phase?); a player leaving mid-game reveals their room by silence. Not
  played by humans: is 90 s / 120 s enough to call everyone?
- Balance (2026-10-17): `docs/AUDIT_EQUILIBRAGE.md` + the report page;
  `scripts/dev/balance_sim.tscn` (headless ~60 s, not in check_project:
  run it after any scoring change). Applied: slot machine -5..+5, Two
  Buttons 2/2 · 4/0 · absent 0 / partner +1. With these the Two Buttons
  weigh ~37 % of the final ranking's variance, the machine ~26-31 % —
  kept (owner). Also decided, nothing to change: the bench isn't
  compensated (owner's rule: a player who doesn't play stays at 0 — no
  points taken, none given); the games that are automatic at 2 players
  stay in the bag; Pair ou impair and the votes keep their points.
- "Le clown" (§4g) open points: the costume parts were placed from
  screenshots, not reviewed by the owner (the mask band reads as a band
  around the eyes); is 3 differences the right difficulty at 8 players?
  Nobody has played it.
- "La roulette russe" (§4f) / hall voice (§4c) open points: the hall voice's gate level (`HALL_GATE_RMS`) and
  echo with speakers instead of headphones; the dead see nothing of the
  hall (only the HUD) — a spectator view would be another request; the
  rat's arm points the gun but the barrel isn't aimed up / down.
- The intro cinematic (§4k) open points for the owner: a first pass from
  screenshots — the bouncers' look (bulk, tank top, chain), the poses (IK,
  not real clips: the double biceps reads as "arms up" from some angles),
  the carry (their hands near his wrists, not gripping), the flight; the
  timing at real speed; the sounds (reused files, never heard); the radio's
  text (tightened); is 30 s too long for the 2nd match of an evening (it's
  on by default; the host can untick it)? Bouncers' heads pitched down
  -0.6 to hide the rig's "looking up" rest pose — the players' rat keeps
  its lean (owner's choice, §4c).
- Next mini-games in the house: §4f / §4d are the newest examples (server count at
  0:00 after locking, duration-synced suspense, one bubble per room); §4b
  for one-shot RPC draws and an end that waits.
- The rat's look is a first pass, not reviewed by the owner in motion:
  jacket hem (`painted_mesh()`'s hem_y), sunglasses size (`lens_r`), name
  label size. Only one real dance exists (cut in 4); more variety would
  need other clips (UAL has `Dance_Loop`).
- Sound follow-ups (§9): a listening pass by the owner (levels in
  AudioManager.SOUNDS `db`, the bus defaults in DEFAULTS, the synthesized
  bell / dial / hums — regenerate with synth_sounds.py after a tweak). Only
  two music tracks (CC0, OpenGameArt) for menu / lobby / mini-games: one
  track per mini-game would need more (owner's call: download or compose).
  The rats dance in silence (no dance music). No per-player voice volume.
  The sound of a door / phone through a wall is deliberately absent (§4c).
- House follow-ups: rooms seen from outside only keep lamp + fill (§4c);
  light from an open door doesn't spill onto the hall carpet (cull masks);
  the door leaf doesn't push the player (it only blocks).
- Dedicated-server support under EOS, if ever needed — current
  `host_game_async()` always makes the host a player; this is a materially
  different design (likely `EOSPlatform_Options.is_server` + the Sessions
  API instead of P2P Lobbies) and would need its own design pass, not a
  small patch.
- Real voice verification over EOS between two Windows accounts.

---

## 8. Graphics: decor kit, assets, UI style (overhaul 2026-10-12)

Sandbox-verified (check_project.sh green, screenshots reviewed, export
tested with `test_call.sh --exe`); not yet played by a human.

### Where things are
- `scripts/decor/decor_kit.gd` — static helpers, used as
  `const DecorKit := preload(...)`: cached materials (`textured()` =
  world-triplanar ambientCG set, `plain()`, `emissive()`,
  `plain_two_sided()`, `shader_material()`), fonts (`font("ui")` = VT323,
  `font("hand")` = Caveat), `make_environment()` (filmic tonemap, glow,
  depth fog, saturation/contrast), `add_screen_fx()` (grain + vignette
  CanvasLayer, layer 0, under every UI), `merged()` (several primitives →
  ONE MeshInstance3D, one material), `build_room_shell()` (6 × 5 × 2.8 m
  room + its `RoomCollision`; the east wall has the doorway,
  `DOOR_CENTER_Z` / `DOOR_SIZE`, `wall_with_doorway()`), `ROOM_SIZE` and
  the palette.
- `scripts/decor/decor_props.gd` — the props, each `func(parent, pos, ...)`
  building one Node3D with its own StaticBody3D when solid: `buffet`,
  `rotary_phone` (the `"interactable_phone"` body), `hanging_lamp` (the
  room's ONE shadowed SpotLight3D + pink fill), `crt_tv`, `pinned_paper`
  (returns its handwritten Label3D; `design` 2 = pinned sepia photo),
  `lost_cat_poster`, `fluorescent_tube`, `door` (hinged leaf + its
  `AnimatableBody3D`, casings on both faces, jamb, brass number on the hall
  side, sconce; script `scripts/house/room_door.gd`; `HALL_SKIN`),
  `picture_light`, `arcade_button`, `handset`, `slot_machine` (§4b; with
  `coin_burst` / `spark_burst` CPUParticles3D), `radio` (§4e: returns its
  own dial / cloth materials to animate), `revolver` (§4f: meters, barrel
  -z, origin at the grip, returns its hidden muzzle flash); the wall mirror
  is `scripts/house/mirror.gd` (§4g); helpers `prop_node()`,
  `prop_collision()`, `print_label()`, `_own_emissive()` (a material you
  may animate).
- Blender props (2026-11-23, owner: "amélioration graphique globale, ne
  change pas trop de truc"): `assets/models/props/rotary_phone.glb`
  (beveled body, arched handset on its forks, red finger wheel with 10
  holes over a cream number plate, chrome finger stop, coiled cord),
  `handset.glb` (the same handset stood up for handset_view.gd and the
  rats' ear: +y earpiece, cups +z, cord hanging) and `lamp_shade.glb`
  (enamel cone, pale inside, rolled rim, brass socket; same size as the
  old cone, lights unchanged). Source: `assets/models/props_src/
  props_source.blend` (its scene "Ratscal_props"; folder has a .gdignore).
  `DecorProps.model(parent, scene, {gltf material name: kit material})`
  instantiates one and swaps its materials for the kit's (no new material
  kind → no new warm-up stage; the existing rotary_phone / hanging_lamp /
  handset stages build them). Same groups, collisions, positions;
  `PHONE_SCALE` 1.35 → 1.45 (the new body is slimmer). Re-export from
  Blender with +Y up, origin = bottom center (phone) / cable point (shade)
  / handle center (handset), front = Blender -Y. Before / after shots:
  `docs/comparaison_graphique/avant|apres/` (ignored by Godot), close-ups
  `view_room_phone_close`, `view_room_lamp` in screenshot_ui's VIEWS.
  Blender is reachable from Claude through the `blender` MCP server
  (`uvx blender-mcp`, user config; the add-on listens on localhost:9876).
- `scripts/decor/decor_furniture.gd` — everything else (owner: "la salle
  fait un peu vide", 2026-10-12): `bookshelf`, `writing_desk` (typewriter
  with the scam letter, banker's lamp), `chair`, `corkboard` (victims'
  cards + red strings), `framed_photo`, `wall_clock` (stopped at 3:33,
  twitching second hand), `radiator`, `cardboard_boxes`, `armchair` /
  `sofa` (upholstery = tinted Plaster007), `floor_lamp` / `table_lamp`
  (real dim lights), `potted_plant`, `waste_bin`, `coat_rack`,
  `side_table`, `coffee_table`, `answering_machine` (blinking LED),
  `ceiling_pipes`, `ceiling_fan` (turns), `smoke_detector`, `cobweb`,
  `wall_outlet`, `light_switch`, `calendar`, `loose_paper`, `mug`,
  `ashtray`. Animated bits use looping tweens (need the node in the tree).
- `scripts/decor/decor_layout.gd` — WHERE things go:
  `furnish_standard_room()` (every scene: phone corner + walls + corners +
  ceiling; keeps the middle, the south wall's center, the walk to the phone
  and the door free) and `furnish_lounge()` (room.tscn only: sofa, coffee
  table, answering machine, portrait, along the south wall). Its header
  lists the free zones and the light count. `furnish_standard_room(parent,
  room_number)` returns the door (the "PAS DE DÉMARCHAGE" sign is pinned on
  its leaf, it swings with it).
- `scripts/decor/decor_hall.gd` — the house's hall (§4c): `hall_shell()`
  (patterned carpet = Carpet008, stained wallpaper = Wallpaper002C over the
  rooms' walls, dark-wood wainscot + chair rail, ceiling, end walls,
  collision), `neon_fixture` (one flickers), `exit_sign` ("SORTIE",
  buzzing), `sconce` (glow only), `peeling_wallpaper`, `fire_extinguisher`,
  `water_cooler`, `dead_plant`, `boarded_window`, `stains`, and
  `furnish_hall()` (where it all goes; the middle stays free). Hall lights:
  6 (5 neons + the exit sign), unshadowed.
- `scripts/decor/decor_casino.gd` — the intro's SCAM CASINO (§4k):
  `build(parent)` (shell, neon strips, the big sign, 4 decor slot machines
  without their glow light, stools, the roulette table under its lamp,
  velvet ropes, the floor drain, the hanging lamp; 5 lights with the hero
  machine's glow). Its props are in decor_props.gd: `roulette_table`
  (returns its turning `wheel`), `floor_grate`, `casino_stool`.
- `assets/icons/app/rat_icon.png` / `.ico` — the game's icon (2026-10-19):
  a pixel-art rat head in sunglasses, drawn on a 32×32 grid by
  `scripts/dev/make_app_icon.py` (pure Python). project.godot
  `config/icon` (png) + `config/windows_native_icon` (ico); the Windows
  preset's `application/icon` (ico, `modify_resources=true`) and its
  include_filter carries the .ico into the .pck.
- `assets/models/` — the avatars only (§4c): `ual/` (Quaternius Universal
  Animation Library Standard, CC0: clips + mannequin, `ual_bone_map.tres`)
  and `rat/` (the Sketchfab rat, CC-BY 4.0: `rat.gltf` + `scene.bin` +
  `textures/`, `rat_bone_map.tres`; the downloaded zip is left there by
  the owner, Godot ignores it).
  Retargeting is set in each model's `.import` (`_subresources` →
  `"PATH:<skeleton>"` → `retarget/bone_map`), the maps come from
  `scripts/dev/make_bone_maps.gd`.
- `autoloads/video_settings.gd` — the "Affichage" options (§2): what a
  new scene must respect is already in the kit (`make_environment` reads
  `glow()`, `hanging_lamp` reads `shadows()`, the screen effect is one
  shared material). A scene building its own camera for the PLAYER gets
  the fov from player_look.gd; other cameras (mirror, intro, third person)
  keep theirs.
- `scripts/ui_style.gd` — the 2D look: palette (same as the decor),
  `theme()` (set on a UI's root Control), `style_button()`, `panel_box()`,
  `band_box()` (skewed black HUD band), `title()`, `body()`, `hud_label()`.
- `assets/textures/<ambientCG id>/` — Color, NormalGL, Roughness, 1K JPG,
  imported VRAM-compressed with mipmaps (normal maps flagged, roughness
  limited to 512 px). ~11 MB in the export (.exe 104.6 → 116.4 MB).
- `assets/sounds/` — Kenney CC0 .ogg (licence `Kenney-License.txt`), the
  slot machine's sounds; listed one by one in `CREDITS.md`.
- `assets/fonts/` (OFL, licence texts next to them), `assets/shaders/`
  (`crt_screen`, `paper` (torn edges by `discard`, design 1 = lost-cat
  poster, 2 = sepia photo with the face scratched out), `cobweb`,
  `screen_fx`, `rat_denim` (the rats' painted jacket, §4c)). Every third-party asset is listed in
  `CREDITS.md` — add a line for any new one (CC0 preferred, nothing ripped
  from an existing game; ask the owner before downloading).

### Rules
- Renderer stays **Compatibility**: no decals, volumetric fog, SSR, SDFGI;
  lightmap baking needs an RD-capable editor and the rooms are procedural,
  so no lightmaps. Light budget per room: ONE shadowed light (the lamp) +
  unshadowed omnis, max 8 VISIBLE lights touching a mesh (the floor/walls
  touch all of them). Standard room = 6, salon = 7, Two Buttons = 7 + one
  button flash light (hidden except while flashing), slot machine = 7 (its
  glow, which its flashes animate), hall = 6. New lights in the
  standard room eat the mini-games' budget: prefer emissive glow. The
  house has its own rules on top (layers, 32 lights drawn at once): §4c.
- **Meshes are cached** (DecorKit): `box()/cylinder()/sphere()/torus()`
  return SHARED primitives — never modify one (pass parameters, e.g.
  cylinder caps); `merged()` caches its ArrayMesh by content, and the
  warm-up builds the whole room hidden to fill the cache. Without it every
  scene load re-uploaded ~250 meshes (~2 ms each with a real GPU, 0 ms
  headless — measure windowed).
- **Adding a solid / interactive prop**: write it in decor_props.gd or
  decor_furniture.gd (build in local space facing +z, `merged()` per
  material, own StaticBody3D via `prop_collision(prop, size, pos, group)`;
  a gameplay group goes on that body with its collision box), place it
  from the scene or from decor_layout.gd. For an interactable: the scene's
  `get_interaction_prompt()/interact()` handle it (§4), add it to
  interaction_test.gd (find it by group with `_target_point()`).
- **Shader warm-up**: shader_warmup.gd builds the real props with the same
  kit functions, one per stage. A new prop that only reuses existing kinds
  of materials/lights needs nothing; a new KIND (new shader file, new
  material flag such as transparency/cull/billboard/emission combo, new
  light type or shadowed light, new environment effect, CPUParticles3D,
  no-depth-test label) needs a stage there (just call the new prop's
  builder — the slot machine's stage also fires its particles and shows
  its pop label, hidden nodes aren't drawn so they compile nothing). Check with
  `perf_scenes.tscn -- --warmup`: 0 frames > 100 ms (`--only=<text>` to
  measure some scenes only; a scene's `dev_play_show()` is measured too).
  The house's stages: a rat avatar walking with the handset (skinned mesh,
  outfit, name label), the exit sign, and the hall's meshes into the cache.
  The intro's (§4k): a bouncer (its painted tank-top mesh is built on the
  CPU once), the casino's meshes into the cache, its clip library, its
  big card fonts (VT323 76 / 210 px, outlined).
- Textures: go through `DecorKit.textured()`; after adding a texture set,
  run `--import` once, then set `compress/mode=2`, `mipmaps/generate=true`,
  `detect_3d/compress_to=0` (and `compress/normal_map=1` for NormalGL) in
  its `.import` files and import again.
- UI: new overlays use `UiStyle.theme()` + its helpers; a modal one still
  needs `MOUSE_FILTER_STOP` and a line in player_look.gd's `_is_ui_open()`
  (§5).
- Screenshots: `godot --path . res://scripts/dev/screenshot_ui.tscn`
  (windowed; `-- --views-only` for the decor views only) writes
  user://screenshots/: menu, lobby, handset-in-hand call, decor views
  (`VIEWS` = scene + standing point + look-at point), the slot machine's
  states (`slot_idle/spin/result/jackpot/dejackpot/announce`), the house
  (`house_hall_from_door`, `house_hall_end_to_end`, `house_hall_reverse`,
  `house_door_open_hall_side` / `_room_side`, `house_door_closed_hall_side`,
  `house_room_from_hall`, `rat_front`, `rat_profile`, `rat_look_up`,
  `rat_phone`, `rat_walk`, `rat_run`, `rat_closeup`, `rat_emote_<n>_<id>`,
  `ui_emote_wheel`, `ui_emote_grid`; `-- --house-only` for just these), "Pair ou impair"
  (`pair_rule_bubble`, `pair_hall_round`, `pair_count`, `pair_verdict_odd`,
  `pair_verdict_even`; `-- --pair-only` for just these), "La radio"
  (`radio_*`, §4e; `-- --radio-only`), "La roulette russe" (`roulette_*`,
  §4f; `-- --roulette-only`), "Le clown" (`clown_*`, §4g;
  `-- --clown-only`), "On fait la paire" (`paire_*`, §4h;
  `-- --paire-only`), "Le nombre du milieu" (`middle_*`, §4i;
  `-- --middle-only`), "Le vote" (`vote_good_aim`, `vote_bad_end`, §4j;
  `-- --vote-only`), the end-of-match recap (`recap_*`; `-- --recap-only`),
  the lobby tiles
  and the scoreboard with the game's icon (`ui_lobby_tiles`,
  `ui_scoreboard_icon`; `-- --lobby-only`), the sound options
  (`ui_options_menu`, `ui_options_game`, `ui_options_display` = the
  "Affichage" tab, and `ui_scoreboard_peek` with its rules column;
  `-- --options-only`), the intro
  cinematic (`intro_*`, one per shot, the scene played at real speed and
  frozen for each; `-- --intro-only`, `--intro-at=T1,T2`), phone UI, bubble.
  Look at them before calling a visual change done.

---

## 9. Sound (2026-10-13)

Owner's request: "toutes les SFX, bruitages, OST et paramètres sonores".
Owner's choices: Kenney CC0 packs for the foley (7 packs downloaded, only
the files used kept in `assets/sounds/`), two CC0 tracks from OpenGameArt
for the music, the phone tones synthesized. Everything is listed in
CREDITS.md. Sandbox-verified only, never heard (§6).

### Files
- `default_bus_layout.tres` — buses `Music`, `Sfx`, `Ui`, `Ambience`,
  `VoiceHall` (the hall voice, §4c, unfiltered), `Voice` (HighPass 300 Hz, LowPass 3400 Hz, light overdrive = the "ligne
  téléphonique" filter on other players' voices). voice_channel.gd plays
  received voice on `Voice` (the tone test measures BEFORE playback, so the
  filter doesn't affect it) and creates the muted `VoiceCapture` itself.
- `autoloads/audio_manager.gd` — the AudioManager autoload (6th):
  - `SOUNDS`: id → files (random variant), bus, dB, pitch jitter, loop.
	`play(id)` (2D pool of 16), `play_at(id, pos, parent)` (3D, freed when
	done), `start_loop/stop_loop(key, id)`, `play_jingle(id)` (ducks the
	music), `configure(player, id)` for a player you keep, `counts` /
	`last_played` for tests.
  - Music: `music_context(scene_path)` — main.tscn "menu" (Moil),
	room.tscn "lobby" (Drunken Saloon), `res://scenes/minigame_*` "game"
	(Moil, -8 dB), intro_cinematic.tscn "intro" (the saloon at -3 dB; the
	cinematic fades it out itself with `set_music_context("")`), anything
	else (test harnesses) keeps the current one.
	Watched every frame on `current_scene`; crossfade 1.5 s, a track
	resumes where it was left. The rain bed (`amb_rain`, 2D) plays under
	every 3D scene. New mini-game scenes named `minigame_*` get music with
	no change.
  - The local phone, from `CallManager.local_state_changed`: CALLING =
	handset pickup + rotary dial "6-7" then the ringback loop; RINGING =
	the bell, 2D at -14 dB (heard from the hall) + 3D on MY phone
	(`local_phone()`: in the house, the one in my room); IN_CALL = pickup
	(callee) + `line_hiss` loop on `Voice`, music -10 dB / ambience -6 dB
	(`CALL_DUCK_DB`, 0.6 s); `call_ended_local` = handset down, + busy tone
	if the OTHER side ended it (`CallManager.ended_by_me`, set by
	hang_up() / decline_call()); `call_failed` = busy tone.
  - Match jingles from `GameManager.state_changed` (once per state):
	GAME_ROUND sax "start", SCOREBOARD, FINAL_RESULTS (longest);
	`match_start_failed` = error.
  - Interface, automatic: `SceneTree.node_added` hooks every BaseButton
	(click / toggle, hover), Slider (tick), LineEdit (typing), once
	(`_ui_sfx` meta). Nothing to do for a new button.
  - Settings `user://settings.cfg` [audio]: master / music / sfx (also the
	Ui bus) / ambience / voice (0..1), phone_filter, music_in_minigames,
	mute_unfocused. Defaults lowered 2026-10-19 (owner: the players
	couldn't hear each other): ambience 0.7 -> 0.35, music 0.55 -> 0.4;
	`SETTINGS_VERSION` 2 moves a saved value still equal to the old default
	to the new one, once. `set_setting()` applies at once and saves 0.4 s later
	(a dragged slider saves once); `settings_path` is redirected by tests.
- `scripts/audio/ambient_player.gd` — a positional source in the decor,
  bus Ambience: `AmbientPlayer.attach(prop, id, pos[, shots_every])`, a
  loop from a random offset, or a shot every N s. Silent in the shader
  warm-up's SubViewport (only plays in the root viewport). `set_audible()`
  stops / restarts it (stream_paused set right after play() doesn't hold —
  tried). Attached by: fluorescent_tube (`amb_fluo`), crt_tv (`amb_tv`),
  ceiling_fan (`amb_fan`), wall_clock (`amb_clock`, every 0.98 s like its
  twitching hand), radiator (`amb_radiator`, 18-45 s), the hall's neons
  (`amb_neon`) and ceiling (`amb_creak`, 25-60 s).
- `scripts/options_ui.gd` (the sliders / toggles block) used by
  `main.gd`'s OPTIONS screen and `scripts/options_overlay.gd` (in game,
  key O, Escape closes; modal, in player_look.gd's `_is_ui_open()`, layer
  7). UiStyle now draws the CheckBox icons (the engine's were invisible on
  our panels — the lobby's game list too).
- `scripts/dev/audio/synth_sounds.py` — regenerates `assets/sounds/synth/`
  (pure Python + ffmpeg, fixed seeds): phone_bell (two gongs, hammer at
  20 Hz, 1.5 s on / 3.5 s off), ringback (440 Hz 1.5/3.5 through a
  300-3400 Hz line), busy (440 Hz 0.5/0.5 x3), rotary_dial, line_hiss,
  fluo_hum (100 Hz), neon_buzz, fan_whir (4 blades / 3.5 s), tv_static,
  rain_bed (12 s), clock_tock. Loops are seamless (periodic or crossfaded).
- `assets/music/` — moil_loop.ogg (173 s), drunken_saloon_loop.ogg (168 s):
  trimmed, -20 LUFS, 3 s crossfade loop, Vorbis q4, rebuilt from the
  original downloads by `scripts/dev/audio/make_music_loops.sh` (the .mp3
  aren't kept in the project).

### Where gameplay plays sounds
- player_look.gd: footsteps from the distance actually covered (a test's
  move_and_slide counts, a teleport > 1 m doesn't), every `STRIDE_M` 1.3 m,
  surface from `footstep_surface` (house.gd) else wood; `footsteps` count.
- rat_avatar.gd: the same for other players (3D, `STRIDE_M` 1.25), only
  while drawn.
- room_door.gd: opening (door + creak, 3D, gated by `is_audible()`),
  rattle when locked.
- call_ui.gd: panel open / close. emote_wheel.gd: open, sector hover, pick,
  cancel.
- Les deux boutons: the pedestal press (3D), "nothing happened" (bench /
  locked), the desk bell on each new manche + MY previous manche's result
  (`result_sound(mine, theirs)`: coop / betrayer / betrayed / both
  betray), beeps on the manche's last 3 seconds.
- Machine à sous: its own players moved to the Sfx bus, + a token at each
  pull and chips on a small win. Pair ou impair: its players on Sfx.

### Rules
- New sound: copy the file (CC0, ask the owner before downloading), add an
  id to `SOUNDS` and a CREDITS.md line; a decor source: `AmbientPlayer`.
  audio_test checks every file of `SOUNDS` loads.
- In the house, sound follows sight (§4c). Audio sources aren't drawn:
  they cost nothing to the light budget, and need no shader warm-up stage.

---

## 10. Audit + game feel pass (2026-12-29)

Owner's request: test + audit the whole game, use player reviews of similar
games, then implement the best ideas, "un maximum de game juice pour un max
de dopamine", until it can be shared. Findings, sources and what was left
out: `docs/AUDIT_2026-12.md`. The project as it was before:
`C:\Users\Public\Documents\Ratscal_sauvegarde_2026-12-29`.
Sandbox-verified only: nobody has heard the new sounds or played it, and
nothing ran over EOS.

### Juice (autoload) and RoundJuice (every mini-game)
- `Juice`: `banner()` (big stamped words, between the TV band and the
  bubble: `BANNER_Y`), `points(n, reason, big)` (MY result, on the RIGHT:
  `POINTS_X` — the middle belongs to the reveal), `toast()`, `shake()`,
  `flash()`, `confetti()`, `beat()` / `set_tension()` (red edges),
  `punch(control)`, `splat()`, `open_window(modal)` (a window pops in; call
  it wherever a modal opens). Buttons react by themselves. It decides nothing
  and never touches `Engine.time_scale` (the game is networked).
- `scripts/round_juice.gd`: `RoundJuice.attach(self, {...})` after a
  mini-game's HUD: "C'EST PARTI !" + `GameManager.MINIGAME_GOALS[id]` (or the
  round's event), heartbeat + jumping clock in the last 10 s, "TEMPS
  ÉCOULÉ !", drum roll while `reveal` is true, then the "+3" once when
  `my_points` stops being null.
  ⚠️ With a reveal phase ALWAYS pass `reveal`: some games'
  `verdict_reached()` only measures the time since the last state, so without
  that gate a "0" popped 4 s after the start and the real result never came
  (found on screenshots). interaction_test's `_watch_finish()` checks for
  every game that what the player saw = what finish_round sent.
- A new mini-game needs: `MINIGAME_GOALS`, `RoundJuice.attach`, its id in
  round_events.gd's `HALL` / `PHONE` lists if it belongs there, and
  `GameManager.add_stat(peer, "...")` for the end titles (match_awards.gd).

### Surprise events (`round_events.gd` rules, `event_fx.gd` effects)
- Server draws one with the round (`CHANCE` 0.4, never the first round, never
  twice in a row, host's lobby toggle), `state["event"]`; the LAST round is
  always "double" (points × 2 in ONE place: `_srv_finish_round`; the display
  uses `GameManager.round_multiplier()`). event_fx.gd is added by
  player_look.gd in every mini-game and must undo everything in
  `_exit_tree`.

### Between rounds and at the end
- Scoreboard (`scoreboard_ui.gd`): rows in the old order, gains pop, totals
  grow, rows overtake. PRÊT for everyone (`request_set_ready`): all ready, or
  `SCOREBOARD_SECONDS` 25, starts the next round (no limit headless).
- FINAL_RESULTS: the recap's last page is a 3D podium (`rat_stage.gd`), a
  title for everyone (`match_awards.gd`, `state["awards"]`), XP and hats.
- `profile.gd` ([profile] in settings.cfg): XP, level, unlocked hats, the one
  worn — cosmetic only. The hat id travels with the name.
  ⚠️ Never name a static func `reload` on a preloaded script: it calls the
  engine's `Script.reload()` and resets the static vars (it's
  `read_again()`).

### Players and rats
- `player_colors.gd`: one color per ROOM number (jacket, name, badge,
  scoreboard, podium): already synced and unique. Not in La radio (its
  secret rooms are other numbers), and Le clown replaces the outfit.
- The rats stood ~30 cm above the floor (grounded on the tail's tip): now on
  their soles (`RatOutfit.sole_y`), the tail squeezed up in `painted_mesh()`.
  They still lean (owner's choice).
- Base gameplay added: Space = jump, T / right click = throw cheese
  (`cheese.gd`, networked in the house, host decides the hits, no score),
  crosshair dot, head bob / shake / flashes can be turned off (Affichage).
- Phone: M mutes the mic, missed-call toast, line state on the strip, beep
  before the 15 s cut. VoiceChannel watches the mic: no data or only zeros →
  restarted up to 3 times, then said on both sides (a real match had 494
  packets out, 0 in, and nobody was told; cause unknown).

### Loading (the freezes, measured 2026-12-29)
House games froze 1.2-1.7 s on entering, room.tscn 1.7 s the first time.
Causes, all fixed (now 0.03-0.11 s and no frame over 100 ms in any scene,
`perf_scenes -- --warmup`; the loading screen itself takes ~4.3 s):
- **The rat's PackedScene wasn't kept**: each rat re-read the glTF and got a
  NEW mesh, so rat_outfit.gd's per-mesh caches never hit (65 ms × 7).
  `rat_avatar._model_scene` holds it. Same trap for any `load(x)
  .instantiate()` whose result is a cache key: keep the resource.
- **8 furnished rooms at once**: house.gd furnishes MINE in `_ready`, the
  others one `DecorLayout.furnish_part` per frame, or at once when shown
  (`_furnish_now`). Shells and doors exist from the start. Code needing
  another room's furniture early must call `_furnish_now(n)`;
  `is_furnished()` tells.
- **Scripts compiled on first use**: shader_warmup.gd loads and KEEPS the UI
  scripts and every scene, behind main.gd's loading screen (bar + tips), once
  per run (`ShaderWarmup.done`). ⚠️ Not with `load_threaded_request`: leaving
  the menu while a script compiled in the thread made the next scene fail to
  load. Skipped headless.
- **The microphone** re-opened at each call / house game: §4c, hall voice.
- options_overlay.gd builds its tabs on first opening.

### UI
- 1600×900 canvas (`canvas_items`, `expand`), `ui_scale` option (0.7..1.1:
  above, 8 players' results lose their buttons off screen): positions
  from `get_viewport().get_visible_rect()`, never from window pixels; a test
  sending mouse events multiplies by `get_viewport().get_final_transform()`.
- score_bubble.gd cuts a line wider than the bubble by itself (`fit_line`).
- `player_badge.gd`, `pixel_icons.gd` (VT323 has no arrow / crown / star).

### ⚠️ Found by the code review of 2026-12-29 (covered by `review_test`)
- **A lambda connected to an autoload's signal that uses nothing of its node
  outlives it**: call_ui.gd left one more "Appel manqué" toast behind per
  scene visited. Connect a METHOD unless the lambda touches the node.
- `set_anchors_preset()` on a control ALREADY in the tree keeps its current
  position (the crosshair sat in the top left corner): use
  `set_anchors_and_offsets_preset()`.
- On the host `state` IS `_state` (call_local): answer a late loader with a
  COPY carrying the fresh durations, or the host's own clocks run ahead.
- A mini-game's first broadcast is lost by a client that loads slower than the
  host: every mini-game needs its `_rpc_request_state` (Two Buttons had none:
  that player's first manche was dead).
- Printed points go through `GameManager.shown(points)` (the "double" round);
  what goes to `finish_round` never does.
- A text that names a key: `Controls.fill("{interact} sur la radio")`.
- Ties share a place (scoreboard, podium, crown); order by score then by the
  row they had, never by peer id (the host always won).
- `state["match_id"]`: a match's XP counts once (profile.gd `last_match`);
  `state["looks"]`: room + hat, so a leaver keeps their color.
- Cheese: wall ray first, body second, and nothing starts behind the door one's
  nose is against (it told who stood behind a shut door in Pair ou impair).

### Tests
- `scripts/dev/check_parallel.sh [--jobs N] [--offline|--net] [name...]`:
  everything check_project.sh runs, in parallel; a failure is run again alone
  and shown as ⚠️ if it then passes. Don't edit the project while it runs.
  132 s with `--jobs 9` on 2026-12-29. **Everything 5-8 times slower and timed
  tests failing = the PC, not the code**: this laptop's CPU got stuck at 22 %
  of its speed while on its charger (`Win32_PerfFormattedData_Counters_
  ProcessorInformation.PercentProcessorPerformance` under load); unplugging
  the charger fixed it.
- `juice_test` (step 3r): titles, events, profile, scoreboard, rats' feet and
  hats, event_fx cleanup, RoundJuice (incl. "no result before the reveal"),
  the bubble's line cutting. `review_test` (step 3s): the list above.
- screenshot_ui: `--menu-only` (loading screen, menu, hats), `--size=WxH`.

---

## 11. Balatro counting, pushing, five mini-games (2026-12-29, second pass)

Owner's request, then three answers: the counting is EFFECTS ONLY (no score
changes, no jokers); L'imitateur is "the best imitator"; "Le coup de fil qui
tue" is dropped (never answering = never dying). Sandbox-verified only: nobody
has heard the sounds or played it, nothing ran over EOS.

### Counting (cosmetic)
- `score_tally.gd` + `score_fx.gd` (+ shaders `flames`, `swirl`,
  `swirl_back.gd`): chips × multiplier slam together, the total grows, flames
  and shakes follow the size of the gain. Used by the scoreboard, the recap and
  `Juice.points(n, reason, big, factor)`. The number shown is always
  `GameManager.shown()` of what `finish_round` sent. Offline: `score_fx_test`.

### Pushing (base gameplay in the house): C, action `shove`
- `scripts/shove.gd` = `house.shove`. Client asks, the HOST decides from the
  positions it knows (`why_not()`: reach, wall, cooldown, 3 s of safety after a
  fall), every peer moves its own player (`player_look.knock_down`). The victim
  watches itself in third person (`house.fall_over`), rats `tumble()`.
- A mini-game: `house.shove.filter = func(pusher, victim) -> bool` (host),
  `allowed` (all), `mine_allowed` (me, prompt included), `srv_knock(victim,
  dir)` (the game throws somebody), `mark_down(peer, seconds)`, signal `shoved`.
  The seated, the gun's holder and those already out can't be pushed.
- `player_look.launch(path, flight, down)`: carried along a Curve3D.

### `minigame_base.gd` — a new mini-game starts here
House, player, HUD (`say()`, `set_clock()`, corner / hint), radio + bubble,
modal sheets, state broadcast, late loaders. Overrides: `_snapshot()`,
`_snapshot_for(peer)`, `_late_loader(peer)`, `_on_state(before)`, `refresh()`.
Then the usual entries (§3, §10), `MINIGAME_MIN_PLAYERS` if it needs more than
2 (tile greyed "DÈS n JOUEURS", skipped by the draw), offline rules in
`party_rules_test`, a step in `party_test`, a `net_x.gd` + `test_x.sh`
(`net_test_base.gd`, own port), shots in `party_shots.gd` (`screenshot_ui --
--party=x`).

### The five games
- **L'imitateur** (Game_N, 2+): everyone on the RADIO LINE; the same noise for
  all, one at a time on air, a different judge each manche (blind: "somebody")
  picks the best: +3, judge +1. At 2: the other guesses it, +2 each.
  `VoiceChannel.open_radio / close_radio / radio_gate / set_radio_on_air`: the
  host relays only who its gate lets through.
- **Casse du fromage** (Game_O, 3+): every door open, 3 cheeses each, one
  carried at a time, dropped when pushed; +1 per cheese at home at 0:00 (gold 3).
  At home E shuts your door again (`house_doors.closable`): only from inside,
  not on somebody in the doorway; whoever is inside can always get out.
- **Le mot de travers** (Game_P, 4+): Undercover with Mister White. 30 s of
  phone per manche, vote on the radio at any time; the manche ends when all have
  voted or at 0:00; a tie = nobody. Mister White, voted out, types a word
  (`same_word()`: accents, article, plural, one typo). Civilians +1 per odd one
  found, +1 if all; an odd one still in, or Mister White right: +4. Those out
  know every role and only phone each other.
- **Vérité ou arnaque** (Game_Q, 3+): the speaker on a crate, the secret order
  to them alone; the others stand on the VÉRITÉ or ARNAQUE side of the hall at
  0:00 (middle = no answer). Right side +1, speaker +1 per rat fooled (thrown on
  its back). The speaker can't push or be pushed.
- **Sonnerie fantôme** (Game_R, 3+): blackout + torch, 8 doors open, a phone
  rings in a room, positional (the ONE exception to "sound follows sight");
  first to pick up +2; one call in four is trapped (never the first, 1 or 2 per
  game): it ticks from < 1.8 m — sent by the host tick by tick, the trap isn't
  in the state — then -2 and `goofy_boom.gd`: fire down the whole hall, a
  grinning mushroom cloud, the victim flies ~7 m and is black with soot
  (`rat_avatar.set_sooty`). A mini-game may take the phones over:
  `phone_prompt(target)` + `phone_picked(target)` on the handler.

### Lessons
- A mini-game's test that replays the same turn number: compare the speaker too,
  not only the turn, before calling a state "fresh".
- `interact` rays see layers 1 | 8 (`player_look.PICK_LAYER`): a small thing to
  pick up goes on 8, so it never blocks a body.
- `RatAvatar.tumble()`'s turns are whole ones + a quarter, or it doesn't land on
  its back.
