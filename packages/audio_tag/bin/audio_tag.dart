// Shows and sets the tags of MP3, FLAC and Ogg files, reads them from the file names,
// renames the files after them.
//
//   dart run tekartik_audio_tag:audio_tag show <file>...
//   dart run tekartik_audio_tag:audio_tag set --title "Title" --cover cover.jpg <file>...
//   dart run tekartik_audio_tag:audio_tag from-name -p "{track} - {title}" <file>...
//   dart run tekartik_audio_tag:audio_tag rename -p "{track} - {title}" <file>...
import 'dart:io' as io;

import 'package:args/args.dart';
import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

/// The option of each field: `album-artist` for albumArtist.
String _optionName(AudioTagField field) => field.name.replaceAllMapped(
  RegExp('[A-Z]'),
  (match) => '-${match.group(0)!.toLowerCase()}',
);

ArgParser _patternParser(String defaultPattern) => ArgParser()
  ..addOption(
    'pattern',
    abbr: 'p',
    defaultsTo: defaultPattern,
    help: 'The file name pattern: {track}, {title}, {artist}, {album}...',
  )
  ..addFlag(
    'dry-run',
    abbr: 'n',
    negatable: false,
    help: 'Show what would change, change nothing',
  );

Future<void> main(List<String> arguments) async {
  var setParser = ArgParser()
    ..addOption('cover', help: 'Front cover image file (JPEG or PNG)')
    ..addFlag('remove-cover', help: 'Remove the front cover', negatable: false);
  for (var field in AudioTagField.values) {
    setParser.addOption(
      _optionName(field),
      help:
          'Set the ${_optionName(field).replaceAll('-', ' ')} (empty to remove it)',
    );
  }
  var fromNameParser = _patternParser('{track} - {title}');
  var renameParser = _patternParser('{track} - {title}');
  var parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false)
    ..addCommand('show')
    ..addCommand('set', setParser)
    ..addCommand('from-name', fromNameParser)
    ..addCommand('rename', renameParser);
  void usage() => _usage(setParser, fromNameParser);
  ArgResults results;
  AudioTagNamePattern? pattern;
  try {
    results = parser.parse(arguments);
    var command = results.command;
    if (command != null &&
        (command.name == 'from-name' || command.name == 'rename')) {
      pattern = AudioTagNamePattern(command.option('pattern')!);
    }
  } on FormatException catch (e) {
    io.stderr.writeln(e.message);
    usage();
    io.exitCode = 64;
    return;
  }
  var command = results.command;
  if (results.flag('help') || command == null || command.rest.isEmpty) {
    usage();
    return;
  }
  var fs = fileSystemIo;
  for (var path in command.rest) {
    var file = fs.file(path);
    try {
      switch (command.name) {
        case 'show':
          _show(path, await audioFileReadTags(file));
        case 'set':
          await _set(fs, file, command);
          _show(path, await audioFileReadTags(file));
        case 'from-name':
          await _fromName(fs, file, pattern!, dryRun: command.flag('dry-run'));
        case 'rename':
          await _rename(fs, file, pattern!, dryRun: command.flag('dry-run'));
      }
    } catch (e) {
      io.stderr.writeln('$path: $e');
      io.exitCode = 1;
    }
  }
}

void _usage(ArgParser setParser, ArgParser patternParser) {
  io.stdout.writeln('''
Shows and sets the tags of MP3 (ID3v2, ID3v1), FLAC and Ogg Vorbis or Opus
files (Vorbis comment).

audio_tag show <file>...
audio_tag set [options] <file>...
audio_tag from-name [-p pattern] [-n] <file>...
audio_tag rename [-p pattern] [-n] <file>...

set options:
${setParser.usage}

from-name (tags from the file names) and rename (file names from the tags)
options:
${patternParser.usage}''');
}

void _show(String path, AudioFileTags tags) {
  io.stdout.writeln(path);
  io.stdout.writeln(
    '  tags: ${tags.formatLabel.isEmpty ? 'none' : tags.formatLabel}',
  );
  for (var field in AudioTagField.values) {
    var value = tags.getField(field);
    if (value != null) {
      io.stdout.writeln('  ${field.name}: ${value.replaceAll('\n', '\n    ')}');
    }
  }
  var id3v2 = tags.id3v2;
  if (id3v2 != null) {
    for (var frame in id3v2.frames) {
      // The frames the fields do not show.
      if (frame is Id3PictureFrame ||
          frame is Id3UnknownFrame ||
          frame is Id3UserTextFrame ||
          frame is Id3UrlFrame ||
          (frame is Id3UserUrlFrame && frame.description.isNotEmpty) ||
          (frame is Id3CommentFrame && frame.description.isNotEmpty)) {
        io.stdout.writeln('  $frame');
      }
    }
  }
  var vorbisComment = tags.vorbisComment;
  if (vorbisComment != null) {
    io.stdout.writeln('  vendor: ${vorbisComment.vendor}');
    for (var value in vorbisComment.customValues) {
      io.stdout.writeln('  ${value.name}=${value.value}');
    }
    for (var picture in vorbisComment.pictures) {
      io.stdout.writeln('  $picture');
    }
  }
  var error = tags.vorbisCommentError ?? tags.id3v2Error;
  if (error != null) {
    io.stdout.writeln('  error: ${error.message}');
  }
}

Future<void> _set(FileSystem fs, File file, ArgResults options) async {
  var tags = await audioFileReadTags(file);
  var tag = tags.toEditableAudioTag();
  for (var field in AudioTagField.values) {
    var value = options.option(_optionName(field));
    if (value != null) {
      tag.setField(field, value);
    }
  }
  if (options.flag('remove-cover')) {
    tag.setFrontCover(null);
  }
  var coverPath = options.option('cover');
  if (coverPath != null) {
    var bytes = await fs.file(coverPath).readAsBytes();
    var mimeType = audioTagImageMimeType(bytes);
    if (mimeType != 'image/jpeg' && mimeType != 'image/png') {
      throw ArgumentError('$coverPath: not a JPEG or PNG image');
    }
    tag.setFrontCover(AudioTagPicture(mimeType: mimeType!, data: bytes));
  }
  await audioFileWriteTag(file, tag);
}

Future<void> _fromName(
  FileSystem fs,
  File file,
  AudioTagNamePattern pattern, {
  required bool dryRun,
}) async {
  var name = fs.path.basenameWithoutExtension(file.path);
  var fields = pattern.parse(name);
  if (fields == null) {
    throw FormatException('"$name" does not match "$pattern"');
  }
  io.stdout.writeln(
    '${file.path}: ${fields.entries.map((e) => '${e.key.name}: ${e.value}').join(', ')}',
  );
  if (dryRun) {
    return;
  }
  var tag = (await audioFileReadTags(file)).toEditableAudioTag();
  fields.forEach(tag.setField);
  await audioFileWriteTag(file, tag);
}

Future<void> _rename(
  FileSystem fs,
  File file,
  AudioTagNamePattern pattern, {
  required bool dryRun,
}) async {
  var tags = await audioFileReadTags(file);
  var name = pattern.format(tags.getField);
  if (name.isEmpty) {
    throw StateError('no field of "$pattern" is set');
  }
  var path = fs.path.join(
    fs.path.dirname(file.path),
    '$name${fs.path.extension(file.path)}',
  );
  if (path == file.path) {
    io.stdout.writeln('${file.path}: unchanged');
    return;
  }
  // A change of case only is the same file on macOS and Windows.
  if (path.toLowerCase() != file.path.toLowerCase() &&
      await fs.file(path).exists()) {
    throw StateError('$path exists');
  }
  io.stdout.writeln('${file.path} -> ${fs.path.basename(path)}');
  if (!dryRun) {
    await file.rename(path);
  }
}
