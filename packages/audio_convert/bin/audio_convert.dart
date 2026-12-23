// Converts audio files to MP3, copies the tags of a folder to another.
//
//   dart run tekartik_audio_convert:audio_convert mp3 -b 192 --tags "Album MP3" "Album WAV"
//   dart run tekartik_audio_convert:audio_convert tags --from "Album MP3" "Album FLAC"
import 'dart:io' as io;

import 'package:args/args.dart';
import 'package:fs_shim/fs_shim.dart';
import 'package:path/path.dart' as p;
import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:tekartik_audio_convert/audio_convert_io.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

ArgParser _withCover(ArgParser parser) => parser
  ..addOption(
    'cover-size',
    defaultsTo: '$audioCoverDefaultMaxSize',
    help:
        'The largest side of the cover in pixels, a larger one is resized; '
        '0 for any size',
  )
  ..addOption(
    'cover-format',
    allowed: ['keep', for (var format in AudioCoverFormat.values) format.name],
    defaultsTo: 'keep',
    help: 'The format of the cover',
  )
  ..addOption(
    'cover-quality',
    defaultsTo: '$audioCoverDefaultQuality',
    help: 'The JPEG quality of a cover converted, 1 to 100',
  )
  ..addFlag(
    'dry-run',
    abbr: 'n',
    negatable: false,
    help: 'Show what would be written, write nothing',
  );

final _mp3Parser = _withCover(
  ArgParser()
    ..addOption(
      'bitrate',
      abbr: 'b',
      defaultsTo: '192',
      allowed: [for (var bitrate in audioConvertBitrates) '$bitrate'],
      help: 'The constant bitrate, in kbit/s',
    )
    ..addOption(
      'tags',
      abbr: 't',
      help:
          'The folder of the tagged files to copy the tags of, matched by '
          'name, title or track number (default: the tags of each file)',
    )
    ..addOption(
      'out',
      abbr: 'o',
      help:
          'The folder of the MP3 files (default: "Album MP3 192" for '
          '"Album WAV", else "MP3 192" in the folder)',
    )
    ..addFlag(
      'overwrite',
      negatable: false,
      help: 'Replace the files already there',
    ),
);

final _tagsParser = _withCover(
  ArgParser()
    ..addOption(
      'from',
      abbr: 'f',
      help: 'The folder of the tagged files to copy the tags of',
    )
    ..addFlag('cover', defaultsTo: true, help: 'Copy the cover too'),
);

final _parser = ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false)
  ..addCommand('mp3', _mp3Parser)
  ..addCommand('tags', _tagsParser);

void _usage() => io.stdout.writeln('''
Converts audio files to MP3 (LAME, through ffmpeg), copies tags.

audio_convert mp3 [options] <file or folder>...
audio_convert tags --from <folder> [options] <file or folder>...

mp3 (a folder: its WAV, FLAC and AIFF files) options:
${_mp3Parser.usage}

tags (a folder: its MP3, FLAC and Ogg files) options:
${_tagsParser.usage}''');

int _int(ArgResults options, String name, {required int min, int? max}) {
  var value = int.tryParse(options.option(name)!);
  if (value == null || value < min || (max != null && value > max)) {
    throw FormatException('--$name: ${options.option(name)}');
  }
  return value;
}

AudioCoverOptions _coverOptions(ArgResults options) {
  var size = _int(options, 'cover-size', min: 0);
  return AudioCoverOptions(
    maxSize: size == 0 ? null : size,
    format: AudioCoverFormat.values.asNameMap()[options.option('cover-format')],
    quality: _int(options, 'cover-quality', min: 1, max: 100),
  );
}

/// The files of [paths]: a file as it is, the files of a folder [isListed].
Future<List<String>> _files(
  FileSystem fs,
  List<String> paths,
  bool Function(String path) isListed,
) async {
  var files = <String>[];
  for (var path in paths) {
    if (await fs.isDirectory(path)) {
      files.addAll(
        [
          await for (var entity in fs.directory(path).list())
            if (entity is File &&
                isListed(entity.path) &&
                !p.basename(entity.path).startsWith('.'))
              entity.path,
        ]..sort(),
      );
    } else if (await fs.isFile(path)) {
      files.add(path);
    } else {
      throw FormatException('$path: not found');
    }
  }
  return files;
}

Future<List<AudioTagSource>> _tagSources(FileSystem fs, String folder) async {
  if (!await fs.isDirectory(folder)) {
    throw FormatException('$folder: not a folder');
  }
  var sources = await audioTagSourcesOf(fs, folder);
  if (sources.isEmpty) {
    throw FormatException('$folder: no tagged file');
  }
  return sources;
}

/// `  tags: 01 - Intro.mp3 (track)`: the title or the number only are to
/// check.
String _match(AudioTagSource source, AudioTagMatchKind? kind) =>
    '  tags: ${p.basename(source.path)}'
    '${kind == AudioTagMatchKind.name ? '' : ' (same ${kind?.name})'}';

Future<void> main(List<String> arguments) async {
  try {
    var results = _parser.parse(arguments);
    var command = results.command;
    if (results.flag('help') || command == null || command.rest.isEmpty) {
      _usage();
      return;
    }
    var fs = fileSystemIo;
    var failed = command.name == 'mp3'
        ? await _mp3(fs, command)
        : await _tags(fs, command);
    if (failed > 0) {
      io.stderr.writeln('$failed file(s) left');
      io.exitCode = 1;
    }
  } on FormatException catch (e) {
    io.stderr.writeln(e.message);
    io.exitCode = 64;
  }
}

Future<int> _mp3(FileSystem fs, ArgResults command) async {
  var options = AudioConvertOptions(
    bitrate: _int(command, 'bitrate', min: 1),
    cover: _coverOptions(command),
  );
  var sources = await _files(fs, command.rest, audioConvertIsSource);
  if (sources.isEmpty) {
    throw const FormatException('No WAV, FLAC or AIFF file');
  }
  var tagFolder = command.option('tags');
  var plan = await audioConvertPlan(
    fs,
    sources,
    outputFolder:
        command.option('out') ??
        audioConvertDefaultFolder(
          p.dirname(p.normalize(p.absolute(sources.first))),
          options,
        ),
    tagSources: tagFolder == null ? const [] : await _tagSources(fs, tagFolder),
    overwrite: command.flag('overwrite'),
  );
  var failed = 0;
  void describe(AudioConvertItem item) {
    io.stdout.writeln('${p.basename(item.source)} -> ${item.output}');
    var tagSource = item.tagSource;
    if (tagSource != null) {
      io.stdout.writeln(_match(tagSource, item.matchKind));
    } else if (tagFolder != null || !audioFileHasExtension(item.source)) {
      io.stdout.writeln(
        audioFileHasExtension(item.source)
            ? '  tags: its own, no file matches'
            : '  no tags',
      );
    }
  }

  for (var item in plan) {
    var problem = item.problem;
    if (problem != null) {
      failed++;
      io.stderr.writeln('${item.output}: $problem');
    } else if (command.flag('dry-run')) {
      describe(item);
    }
  }
  if (command.flag('dry-run')) {
    return failed;
  }
  var results = await AudioConverter(
    fs: fs,
    encoder: const AudioEncoderFfmpeg(),
  ).convertAll(plan, options: options, onStart: (item, _) => describe(item));
  for (var result in results) {
    var error = result.error;
    if (error != null) {
      failed++;
      io.stderr.writeln('${result.item.source}: $error');
    }
  }
  return failed;
}

Future<int> _tags(FileSystem fs, ArgResults command) async {
  var from = command.option('from');
  if (from == null) {
    throw const FormatException('--from: the folder of the tagged files');
  }
  var cover = command.flag('cover') ? _coverOptions(command) : null;
  var files = await _files(fs, command.rest, audioFileHasExtension);
  if (files.isEmpty) {
    throw const FormatException('No MP3, FLAC or Ogg file');
  }
  var copier = AudioTagCopier(fs: fs);
  var failed = 0;
  for (var item in audioTagCopyPlan(files, await _tagSources(fs, from))) {
    var tagSource = item.tagSource;
    if (tagSource == null) {
      failed++;
      io.stderr.writeln('${item.path}: no file matches');
      continue;
    }
    io.stdout.writeln(item.path);
    io.stdout.writeln(_match(tagSource, item.matchKind));
    if (command.flag('dry-run')) {
      continue;
    }
    try {
      await copier.copyTo(item.path, tagSource.tags, cover: cover);
    } catch (e) {
      failed++;
      io.stderr.writeln('${item.path}: $e');
    }
  }
  return failed;
}
