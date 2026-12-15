// Writes the audio files of test/data with other taggers than this package:
// MP3: ffmpeg (ID3v2.3, ID3v2.4, ID3v1) and mutagen's mid3v2 (ID3v2.4 with a
// user text frame, two comments and a picture); FLAC: ffmpeg (a cover
// attached) and the reference flac encoder (two artists, a track total, a
// picture); Ogg: ffmpeg with libvorbis (1 s: several audio pages) and
// libopus. Run from the package folder:
//
//   dart run tool/make_test_data.dart
//
// Needs ffmpeg (with libmp3lame, libvorbis, libopus), mid3v2 (python3-mutagen)
// and flac on the PATH.
// ffmpeg_v1.mp3 is written with both tags, then its ID3v2 tag is deleted:
// ffmpeg alone writes only the comment in an ID3v1 tag without ID3v2 tag.
import 'dart:io';

import 'package:dev_build/shell.dart';
import 'package:path/path.dart';

Future<void> main() async {
  var dir = join('test', 'data');
  var shell = Shell(workingDirectory: dir);
  // A 0.2 s tone, mono, 32 kbit/s: a few KB.
  const tone = '-f lavfi -i sine=frequency=440:duration=0.2';
  const mp3 = '-c:a libmp3lame -ac 1 -ar 22050 -b:a 32k';
  const ffmpeg = 'ffmpeg -hide_banner -loglevel error -y';
  await shell.run('''
$ffmpeg -f lavfi -i color=c=red:s=16x16 -frames:v 1 cover.png
$ffmpeg $tone -i cover.png -map 0:a -map 1:v $mp3 -c:v copy -id3v2_version 3 -write_id3v1 1 -metadata title="Été à Paris" -metadata artist="Fanfare Ω" -metadata album_artist="La Fanfare" -metadata album="Concerts 2026" -metadata track=3/12 -metadata disc=1/2 -metadata date=2026 -metadata genre=Chanson -metadata comment="Une description" -metadata:s:v title="Album cover" -metadata:s:v comment="Cover (front)" ffmpeg_v23.mp3
$ffmpeg $tone $mp3 -id3v2_version 4 -metadata title="日本の歌" -metadata artist="Fanfare" -metadata album="Concerts 2026" -metadata track=4 -metadata date=2026-12-15 -metadata genre=Rock -metadata comment="Ünïcode" ffmpeg_v24.mp3
$ffmpeg $tone $mp3 -id3v2_version 3 -write_id3v1 1 -metadata title="Old title" -metadata artist="Old artist" -metadata album="Old album" -metadata track=7 -metadata date=1999 -metadata genre=Jazz -metadata comment="Old comment" ffmpeg_v1.mp3
mid3v2 --delete-v2 ffmpeg_v1.mp3
$ffmpeg $tone $mp3 -id3v2_version 0 mutagen_v24.mp3
mid3v2 -t "Ça va ★" -a Artiste -A Album -T 2/9 -g Folk -y 2025 -c "Commentaire" -c "Info:Description à part:fra" --TXXX "Mood:Joyeux" -p "cover.png:Face:3:image/png" mutagen_v24.mp3
$ffmpeg $tone -i cover.png -map 0:a -map 1:v -c:a flac -ac 1 -ar 8000 -c:v copy -disposition:v attached_pic -metadata title="Été à Paris" -metadata artist="Fanfare Ω" -metadata album_artist="La Fanfare" -metadata album="Concerts 2026" -metadata track=3/12 -metadata disc=1/2 -metadata date=2026 -metadata genre=Chanson -metadata comment="Une description" ffmpeg.flac
$ffmpeg $tone -ac 1 -ar 8000 -c:a pcm_s16le tone.wav
flac --silent --force -o flac.flac -T TITLE=Duo -T ARTIST=Alice -T ARTIST=Bob -T TRACKNUMBER=2 -T TRACKTOTAL=5 -T MOOD=Calme --picture=3||Recto||cover.png tone.wav
$ffmpeg -f lavfi -i sine=frequency=440:duration=1 -c:a libvorbis -ac 1 -ar 8000 -q:a 0 -metadata title="Été" -metadata artist="Fanfare Ω" -metadata album="Concerts 2026" -metadata track=3/12 -metadata date=2026 -metadata genre=Chanson -metadata comment="Une description" ffmpeg_vorbis.ogg
$ffmpeg $tone -c:a libopus -ac 1 -b:a 16k -metadata title="Opus ★" -metadata artist="Fanfare" -metadata track=1 ffmpeg.opus
''');
  File(join(dir, 'tone.wav')).deleteSync();
}
