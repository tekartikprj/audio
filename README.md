# audio

Audio utilities

## Features

### tekartik_wav

- Wav file reader/writer; a streaming reader of every PCM and float format.

### tekartik_audio_waveform

- Waveform summaries (peaks and RMS per block and channel), built from
  samples as they come, saved as JSON with the duration, drawn at any zoom.

### tekartik_pitch

- Pitch analysis: one note, several notes, tuning against targets, reeds of
  a note, which notes are played; several algorithms at once.

### tekartik_audio_eq

- Parametric equalizer: bands (gain, frequency, Q), response curve, a
  processor without clicks, PipeWire and Web Audio forms; `eq_wav` applies
  a preset to a WAV file.

### tekartik_audio_play

- Plays samples or WAV bytes: on the VM through the OS player (pw-play,
  paplay, aplay, afplay, PowerShell; a chosen PipeWire sink), in a browser
  through Web Audio.

### tekartik_audio_tag

- Audio tags: MP3 (ID3v2: 2.2 read, 2.3 and 2.4 read and written, unknown
  frames kept; ID3v1), FLAC and Ogg Vorbis or Opus (Vorbis comment); title,
  artist, album, track, year, genre, comment, composer, BPM, copyright, web
  page, lyrics, custom values, cover; tags from file names and file names
  from tags; `audio_tag` command line.

### tekartik_audio_convert

- WAV, FLAC... to MP3 (LAME, through ffmpeg), the tags copied from the files
  of another folder (matched by name, title or track number), the cover
  resized or converted; `audio_convert` command line.

### tekartik_audio_input

- Audio input abstraction: mono chunks from a microphone, samples or a WAV
  file; the level of the sound.

### Flutter

- tekartik_audio_input_flutter: level widgets (bar, pulsing microphone),
  no plugin.
- tekartik_audio_input_record: the microphone (record plugin).
- tekartik_pitch_flutter: listening controller, gauge, reeds, strings.
- tekartik_audio_waveform_flutter: a waveform as an audio editor draws it
  (a playhead, seeking, a zoom), a lightweight player row.
- tekartik_audio_eq_flutter: an equalizer preset edited on its curve (drag
  the handles, Q by the wheel), a row per band, the preamp; English and
  French.

### tekartik_pitch_web_worker

- The analyses in a web worker (an isolate on io).

### apps/pitch_lab

- Every algorithm at once on the microphone, test sounds or a WAV file.

Plan: [doc/pitch_plan.md](doc/pitch_plan.md).

