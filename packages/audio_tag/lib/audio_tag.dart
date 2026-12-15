/// Reads and writes the tags of MP3 files: ID3v2 (2.2 read, 2.3 and 2.4 read
/// and written, unknown frames kept) and ID3v1, from bytes or a fs_shim
/// file.
///
/// ```dart
/// var tags = await audioFileReadTags(file);
/// print(tags.getField(AudioTagField.title));
/// var tag = tags.toEditableTag()
///   ..setField(AudioTagField.album, 'Live 2026')
///   ..setFrontCover(Id3PictureFrame(mimeType: 'image/jpeg', data: jpeg));
/// await audioFileWriteTag(file, tag);
/// ```
library;

export 'src/audio_file_tags.dart'
    show
        AudioFileTags,
        audioFileBytesWithTag,
        audioFileReadTags,
        audioFileWriteTag;
export 'src/audio_tag_field.dart' show AudioTagField, audioTagId3v1Fields;
export 'src/audio_tag_image.dart' show audioTagImageMimeType;
export 'src/audio_tag_name_pattern.dart'
    show AudioTagNamePattern, audioTagFileNameMaxLength, audioTagFileNameText;
export 'src/id3_frame.dart'
    show
        Id3CommentFrame,
        Id3Frame,
        Id3PictureFrame,
        Id3PictureType,
        Id3TextFrame,
        Id3UnknownFrame,
        Id3UrlFrame,
        Id3UserTextFrame,
        Id3UserUrlFrame;
export 'src/id3_genres.dart'
    show id3GenreText, id3v1GenreIndex, id3v1GenreName, id3v1Genres;
export 'src/id3_tag.dart' show Id3Exception, Id3Tag, id3DefaultPadding;
export 'src/id3v1.dart' show Id3v1Tag;
