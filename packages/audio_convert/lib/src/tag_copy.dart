import 'package:collection/collection.dart';
import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

import 'audio_cover.dart';
import 'off_thread.dart';

/// The ID3 frames telling how the file they are in was made (its encoder,
/// length, gain, seek tables): wrong in another file, never copied.
const _encodingFrames = {
  ...{'TENC', 'TSSE', 'TLEN', 'TSIZ', 'TDEN', 'TDLY', 'TFLT', 'TDTG'},
  ...{'RVAD', 'RVA2', 'EQUA', 'EQU2', 'MLLT', 'ETCO', 'SYTC', 'POSS'},
  ...{'RBUF', 'SEEK', 'ASPI', 'AENC', 'ENCR', 'GRID', 'MCDI'},
};

/// The ID3 frames of the fields ([AudioTagField]), copied by field.
const _fieldFrames = {
  ...{'TIT2', 'TPE1', 'TPE2', 'TALB', 'TRCK', 'TPOS', 'TCON', 'TCOM'},
  ...{'TBPM', 'TCOP', 'TYER', 'TDRC', 'WOAR', 'USLT'},
};

/// The ID3 frames of one version of ID3v2 only (2.3 or 2.4).
const _versionFrames = {
  ...{'TDAT', 'TIME', 'TRDA', 'TORY', 'IPLS', 'TDOR', 'TDRL', 'TIPL'},
  ...{'TMCL', 'TMOO', 'TPRO', 'TSST'},
};

/// The Vorbis comments with an ID3 frame of their own, no [AudioTagField].
const _vorbisFrames = {
  'ISRC': 'TSRC',
  'ORGANIZATION': 'TPUB',
  'LYRICIST': 'TEXT',
  'LANGUAGE': 'TLAN',
  'COMPILATION': 'TCMP',
};

final _encodingValue = RegExp(
  r'^(encoder|encoded[ _-]?by|encod(er|ing)[ _-]?(settings|options|time)|'
  r'replaygain_.*|r128_.*|itunsmpb|itunnorm|accuraterip.*)$',
  caseSensitive: false,
);

/// True for the custom value [name] telling how the file it is in was made
/// (`ENCODER`, `REPLAYGAIN_TRACK_GAIN`, `iTunSMPB`...): wrong in another file,
/// not copied.
bool audioTagIsEncodingValue(String name) => _encodingValue.hasMatch(name);

bool _isCopied(Id3Frame frame, Id3Tag to) =>
    frame is! Id3PictureFrame &&
    !_encodingFrames.contains(frame.id) &&
    switch (frame) {
      // Its bytes are those of its version.
      Id3UnknownFrame() =>
        frame.version == to.version && !frame.discardOnTagChange,
      Id3UserTextFrame(:var description) || Id3CommentFrame(:var description) =>
        !audioTagIsEncodingValue(description),
      _ => true,
    };

/// True when [a] and [b] cannot be both in a tag.
bool _sameFrame(Id3Frame a, Id3Frame b) =>
    a.id == b.id &&
    switch ((a, b)) {
      (Id3UserUrlFrame a, Id3UserUrlFrame b) => a.description == b.description,
      (Id3CommentFrame a, Id3CommentFrame b) => a.description == b.description,
      (Id3UnknownFrame a, Id3UnknownFrame b) =>
        const ListEquality<int>().equals(a.data, b.data),
      _ => true,
    };

List<AudioTagPicture> _picturesOf(AudioTag tag) => switch (tag) {
  Id3Tag() => tag.pictures.toList(),
  VorbisCommentTag() => tag.pictures,
  _ => [?tag.frontCover],
};

/// Copies what [from] says of the music in [to], a tag of the same format or
/// of another one: every field it has, the custom values, the other ID3 frames
/// (`TSRC`, `TPUB`, links...) and, when [pictures] is null, its pictures; else
/// [pictures] in their place (an empty list keeps those of [to]).
///
/// What [from] does not have stays in [to]. How the file of [from] was made
/// (its encoder, its gain: [audioTagIsEncodingValue]) is left out.
void audioTagCopy(
  AudioTag from,
  AudioTag to, {
  List<AudioTagPicture>? pictures,
}) {
  if (from is Id3Tag && to is Id3Tag && to.frames.isEmpty) {
    // A new tag: the same frames, in the same version.
    to.version = from.version;
    to.frames.addAll(from.frames.where((frame) => _isCopied(frame, to)));
  } else if (from is VorbisCommentTag &&
      to is VorbisCommentTag &&
      to.comments.isEmpty) {
    to.comments.addAll(
      from.comments.where((comment) => !audioTagIsEncodingValue(comment.name)),
    );
  } else {
    _merge(from, to);
  }
  var copied = pictures ?? _picturesOf(from);
  if (copied.isEmpty) {
    return;
  }
  if (to is Id3Tag) {
    to.frames
      ..removeWhere((frame) => frame is Id3PictureFrame)
      ..addAll([
        for (var picture in copied)
          Id3PictureFrame(
            mimeType: picture.mimeType,
            pictureType: picture.pictureType,
            description: picture.description,
            data: picture.data,
          ),
      ]);
  } else if (to is VorbisCommentTag) {
    to.pictures
      ..clear()
      ..addAll(copied);
  }
}

void _merge(AudioTag from, AudioTag to) {
  for (var field in AudioTagField.values) {
    var value = from.getField(field);
    if (value != null) {
      to.setField(field, value);
    }
  }
  var custom = <String, List<String>>{};
  for (var (:name, :value) in from.customValues) {
    // The comment is a field (ffmpeg writes it as a custom value).
    if (name.isNotEmpty &&
        name.toLowerCase() != 'comment' &&
        !audioTagIsEncodingValue(name)) {
      (custom[name] ??= []).add(value);
    }
  }
  custom.forEach((name, values) {
    var frame = from is Id3Tag ? null : _vorbisFrames[name.toUpperCase()];
    if (to is Id3Tag && frame != null) {
      _setFrame(to, Id3TextFrame.text(frame, values.join('; ')));
    } else {
      to.setCustomValue(name, values.join('; '));
    }
  });
  if (from is! Id3Tag) {
    return;
  }
  for (var frame in from.frames) {
    if (frame is Id3UserTextFrame ||
        _fieldFrames.contains(frame.id) ||
        !_isCopied(frame, from)) {
      continue;
    }
    if (to is Id3Tag) {
      var isField = switch (frame) {
        // The comment and the web page.
        Id3CommentFrame(:var description) ||
        Id3UserUrlFrame(:var description) => description.isEmpty,
        _ => false,
      };
      var otherVersion =
          from.version != to.version &&
          (frame is Id3UnknownFrame || _versionFrames.contains(frame.id));
      if (!isField && !otherVersion) {
        _setFrame(to, frame);
      }
    } else if (frame is Id3TextFrame) {
      for (var MapEntry(key: name, value: id) in _vorbisFrames.entries) {
        if (id == frame.id) {
          to.setCustomValue(name, frame.text);
        }
      }
    }
  }
}

void _setFrame(Id3Tag tag, Id3Frame frame) {
  tag.frames
    ..removeWhere((other) => _sameFrame(other, frame))
    ..add(frame);
}

/// Copies tags from file to file, their pictures converted once each (the
/// cover of an album is the same in all its files).
class AudioTagCopier {
  /// The file system of the files written.
  final FileSystem fs;

  final _pictures = <(int, AudioCoverOptions), List<_ConvertedPicture>>{};

  /// A copier writing in [fs].
  AudioTagCopier({required this.fs});

  /// The tag of [tags] to copy from; throws when it cannot be read.
  static AudioTag _readableTag(AudioFileTags tags) {
    var error = tags.id3v2Error;
    if (error != null) {
      throw error;
    }
    return tags.toEditableAudioTag();
  }

  /// A new MP3 tag of what [from] says ([audioTagCopy]), its pictures as
  /// [cover] wants them; throws when the tags of [from] cannot be read.
  Future<Id3Tag> newId3Tag(
    AudioFileTags from, {
    AudioCoverOptions cover = const AudioCoverOptions(),
  }) async {
    var source = _readableTag(from);
    var tag = Id3Tag();
    audioTagCopy(source, tag, pictures: await _convertAll(source, cover));
    return tag;
  }

  /// Copies the tags of [from] in the audio file at [path] (see
  /// [audioTagCopy]: what [from] does not have is kept), its pictures as
  /// [cover] wants them, not copied when [cover] is null. Answers the new tags
  /// of the file.
  ///
  /// Throws, the file unchanged, when the tags of [from] or of the file cannot
  /// be read, or when the file is of a format without tags (WAV).
  Future<AudioFileTags> copyTo(
    String path,
    AudioFileTags from, {
    AudioCoverOptions? cover,
  }) async {
    if (!audioFileHasExtension(path)) {
      throw UnsupportedError('No tags in a ${fs.path.extension(path)} file');
    }
    var source = _readableTag(from);
    var file = fs.file(path);
    var tag = _readableTag(await audioFileReadTags(file));
    audioTagCopy(
      source,
      tag,
      pictures: cover == null ? const [] : await _convertAll(source, cover),
    );
    return audioFileWriteTag(file, tag);
  }

  Future<List<AudioTagPicture>> _convertAll(
    AudioTag tag,
    AudioCoverOptions options,
  ) async => [
    for (var picture in _picturesOf(tag)) await _convert(picture, options),
  ];

  Future<AudioTagPicture> _convert(
    AudioTagPicture picture,
    AudioCoverOptions options,
  ) async {
    const equality = ListEquality<int>();
    var data = picture.data;
    if (audioCoverAsIs(data, options) != null) {
      return picture;
    }
    var known = _pictures[(equality.hash(data), options)] ??= [];
    var converted = known.firstWhereOrNull(
      (converted) => equality.equals(converted.from, data),
    );
    if (converted == null) {
      AudioCoverImage? image;
      try {
        image = await runOffThread(() => audioCoverConvert(data, options));
      } on FormatException {
        // Not an image we read (a link, a broken one): copied as it is.
      }
      converted = (from: data, image: image);
      known.add(converted);
    }
    var image = converted.image;
    return image == null
        ? picture
        : AudioTagPicture(
            mimeType: image.mimeType,
            pictureType: picture.pictureType,
            description: picture.description,
            data: image.data,
          );
  }
}

typedef _ConvertedPicture = ({List<int> from, AudioCoverImage? image});
