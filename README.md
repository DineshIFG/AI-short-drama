# AI Short Drama

Make AI drama episodes for TikTok, YouTube Shorts and Facebook Reels from your phone.

- **Studio (PC, Node.js):** the AI writes the series bible, episode outline, screenplay and shot list, builds a
  copy-paste prompt for every shot, records free voices (Kokoro) and renders the final vertical video with FFmpeg.
- **App (iOS / Android, Flutter):** create series and episodes, get each shot's Google Flow kit (prompt, model,
  credits, voices, reference images), add the clips from your Photos, render, then share straight to TikTok / YouTube.

```
 Phone app  ── Wi-Fi (token) ──►  Studio on your PC  ──►  Gemini (script)
   │  copy prompt / save refs                    │
   └──►  Google Flow (Veo 3.1 Lite / Omni Flash) │  Kokoro voices, FFmpeg render
         clip with dialogue + lip sync ──► add clip ──► final.mp4 ──► Share
```

## Two ways to make an episode

| | Real video (`ai_video`) | Images (`stills`) |
| --- | --- | --- |
| Every shot | AI video clip with its own dialogue and lip sync | AI image + camera motion |
| Made in | Google Flow (Veo 3.1 Lite 10 credits, Omni Flash 1.2 50 credits per clip) | Gemini (free) |
| Voices | Inside the clips | Kokoro on your PC (free) |
| Cost | Google AI Pro / Plus credits, ~300-400 credits per 60 s episode | Free |

The mode is set per series (`format.production`) and can be changed in the app (series settings).

## 1. Studio on your PC (Windows)

Needs Node.js 20.11 or newer.

```bat
cd ai-short-drama
npm install
copy .env.example .env     & rem then put your GEMINI_API_KEY in .env
start-studio.bat
```

`start-studio.bat` starts the server in phone mode and shows a **QR code** and a token.
The first time, Windows asks to allow Node.js on private networks: click **Allow**.

Other commands:

```bash
npm run server        # PC only (127.0.0.1), no token
npm run server:lan    # phone mode, same as start-studio.bat
npm test              # tests (mock LLM, no API cost)
npm run demo          # writes a sample episode with the mock writer
node src/cli.js       # CLI help (new, prompts, voices, assemble, ...)
```

Security: phone mode listens on your local network and every request from another device must carry the token in
`.studio-token` (`npm run server:lan -- --new-token` makes a new one). Requests from the PC itself need no token.
Away from home, use Tailscale on both devices instead of opening a port on your router.

## 2. The app

See [mobile_app/README.md](mobile_app/README.md). Short version (Flutter installed):

```powershell
cd mobile_app
powershell -ExecutionPolicy Bypass -File setup.ps1
flutter run                     # Android phone on USB
flutter build apk --release     # APK to install on any Android phone
```

iOS builds need a Mac with Xcode (`bash setup.sh`, then `flutter run`).

## 3. Making an episode (real video)

1. **New series** - describe the idea; the AI creates characters (look, outfit, voice), places and style.
2. **Cast** - for each character make 1-3 reference photos in Gemini (prompts are in the app), save them to
   Photos and upload them. Pick one Flow preset voice per character and save its name.
3. **New episode** - type the premise. The AI writes the script and a shot list where every shot is a clip.
4. **Shots** - for each shot: save the reference images, *Copy Flow prompt*, open Google Flow
   (Omni Flash with Ingredients for talking shots, Veo 3.1 Lite for the rest), download the clip, *Add the clip*.
5. **Produce** - add music if you want, *Render*, then *Share / Post*.

## Project layout

```
src/
  domain/          schemas (zod) and validators (shot rules, ai_video rules, durations)
  application/     use cases: generateSeries, generateEpisode, buildPrompts (Flow kits), generateVoices, assembleEpisode
  infrastructure/  LLM providers (gemini / anthropic / openai / mock), Kokoro TTS, ffmpeg, storage
  server/          Express API used by the app (token auth, QR pairing)
  cli.js           command line
series/            series bibles (JSON); new ones from the app are saved here
mobile_app/        Flutter app (clean architecture + BLoC)
tests/             node --test
```

Output goes to `output/<series>/ep-NN-<title>/` (screenplay, shotlist, prompts, shots/, audio/, final.mp4).

## Phone-only mode (no PC)

On the Connect screen turn on **"No PC? Use it on this phone only"**, paste a Gemini API key
(free from https://aistudio.google.com/apikey) and tap **Start on this phone**.

- Scripts: written on the phone with your Gemini key (kept in the phone's secure storage).
- Clips: made in Google Flow, saved to Photos, then added to each shot in the app.
- Render: FFmpeg runs on the phone (720x1280). Keep the app open while it renders.
- Post: Share to TikTok / YouTube / Facebook, then **Posted? Free up space** deletes the clips and video but keeps the script.
- PC mode still works: Settings → Use PC (or scan the QR code again).
- Local voices (Kokoro) are PC-only; in phone mode the Flow clips carry the dialogue.
