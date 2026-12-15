import 'audio_tag_field.dart';

/// The longest file name [AudioTagNamePattern.format] answers, in
/// characters (the systems allow 255 bytes, an extension follows).
const audioTagFileNameMaxLength = 180;

/// A pattern linking the name of a file to its tags, such as
/// `{track} - {title}` or `{artist} - {album} - {title}`.
///
/// A field is written between braces by its name (`{title}`, `{artist}`,
/// `{albumArtist}`, `{album}`, `{track}`, `{disc}`, `{year}`, `{genre}`,
/// `{composer}`...; case, spaces and underscores ignored, `{album artist}`
/// works too); `{*}` is text to skip when reading a name. [parse] reads the
/// fields of a file name, [format] makes the name of a file from its fields.
class AudioTagNamePattern {
  /// The pattern, as given.
  final String pattern;

  final List<_Part> _parts;
  RegExp? _regExp;

  /// A pattern read from [pattern]: a [FormatException] for an unknown field
  /// name or an unclosed brace.
  AudioTagNamePattern(this.pattern) : _parts = _parseParts(pattern);

  /// The fields of the pattern, in order, each once.
  List<AudioTagField> get fields => {
    for (var part in _parts)
      if (part.field != null) part.field!,
  }.toList();

  /// The fields read from [name], a file name without its extension (`03 -
  /// Intro`), null when it does not match the pattern.
  ///
  /// The track, the disc and the year are numbers (`03` read as `3`); the
  /// other fields are trimmed, empty ones left out.
  Map<AudioTagField, String>? parse(String name) {
    var match = (_regExp ??= _buildRegExp()).firstMatch(name.trim());
    if (match == null) {
      return null;
    }
    var fields = <AudioTagField, String>{};
    var group = 0;
    for (var part in _parts) {
      var field = part.field;
      if (field == null) {
        continue;
      }
      var text = match.group(++group)!.trim();
      if (fields.containsKey(field) || text.isEmpty) {
        continue;
      }
      if (_isNumberField(field) && field != AudioTagField.year) {
        text = int.parse(text).toString();
      }
      fields[field] = text;
    }
    return fields;
  }

  /// The name (without extension) of a file whose fields [getField]
  /// answers: the track padded to 2 digits (3 when there are 100 tracks or
  /// more), the disc number only, the 4 digits of the year, each value made
  /// safe for a file name ([audioTagFileNameText]), a missing field empty,
  /// spaces and `-`, `_`, `.` trimmed at both ends. Empty when no field of
  /// the pattern is set.
  String format(String? Function(AudioTagField field) getField) {
    var buffer = StringBuffer();
    var hasValue = false;
    for (var part in _parts) {
      var field = part.field;
      if (field == null) {
        if (!part.skip) {
          buffer.write(part.text);
        }
        continue;
      }
      var value = getField(field)?.trim() ?? '';
      if (value.isEmpty) {
        continue;
      }
      hasValue = true;
      buffer.write(audioTagFileNameText(_formatValue(field, value)));
    }
    if (!hasValue) {
      return '';
    }
    var name = buffer
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\s\-_.]+|[\s\-_.]+$'), '');
    if (name.length > audioTagFileNameMaxLength) {
      name = name.substring(0, audioTagFileNameMaxLength).trimRight();
    }
    return name;
  }

  static String _formatValue(AudioTagField field, String value) {
    switch (field) {
      case AudioTagField.track:
      case AudioTagField.disc:
        var parts = value.split('/');
        var number = int.tryParse(parts.first.trim());
        if (number == null) {
          return value;
        }
        if (field == AudioTagField.disc) {
          return '$number';
        }
        var total = parts.length > 1 ? int.tryParse(parts[1].trim()) : null;
        return '$number'.padLeft((total ?? 0) >= 100 ? 3 : 2, '0');
      case AudioTagField.year:
        return RegExp(r'\d{4}').firstMatch(value)?.group(0) ?? value;
      default:
        return value;
    }
  }

  RegExp _buildRegExp() {
    var buffer = StringBuffer('^');
    for (var part in _parts) {
      var field = part.field;
      if (field != null) {
        buffer.write(switch (field) {
          AudioTagField.year => r'(\d{4})',
          AudioTagField.track || AudioTagField.disc => r'(\d+)',
          _ => '(.+?)',
        });
      } else if (part.skip) {
        buffer.write('.*?');
      } else {
        // Spaces match any spaces, or none around other characters
        // (`03-Intro` matches `{track} - {title}`).
        var onlySpaces = part.text.trim().isEmpty;
        for (var match in RegExp(r'\s+|\S+').allMatches(part.text)) {
          var text = match.group(0)!;
          if (text.trim().isEmpty) {
            buffer.write(onlySpaces ? r'\s+' : r'\s*');
          } else {
            buffer.write(RegExp.escape(text));
          }
        }
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString(), caseSensitive: false);
  }

  static bool _isNumberField(AudioTagField field) =>
      field == AudioTagField.track ||
      field == AudioTagField.disc ||
      field == AudioTagField.year;

  static String _fieldKey(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '');

  static List<_Part> _parseParts(String pattern) {
    var parts = <_Part>[];
    var literal = StringBuffer();
    var index = 0;
    while (index < pattern.length) {
      var open = pattern.indexOf('{', index);
      if (open < 0) {
        literal.write(pattern.substring(index));
        break;
      }
      literal.write(pattern.substring(index, open));
      var close = pattern.indexOf('}', open);
      if (close < 0) {
        throw FormatException('Unclosed brace', pattern, open);
      }
      if (literal.isNotEmpty) {
        parts.add(_Part.text(literal.toString()));
        literal.clear();
      }
      var name = pattern.substring(open + 1, close).trim();
      if (name == '*') {
        parts.add(_Part.skip());
      } else {
        var key = _fieldKey(name);
        var field = AudioTagField.values
            .where((field) => _fieldKey(field.name) == key)
            .firstOrNull;
        if (field == null) {
          throw FormatException('Unknown field {$name}', pattern, open);
        }
        parts.add(_Part.field(field));
      }
      index = close + 1;
    }
    if (literal.isNotEmpty) {
      parts.add(_Part.text(literal.toString()));
    }
    return parts;
  }

  @override
  String toString() => pattern;
}

class _Part {
  final AudioTagField? field;
  final String text;
  final bool skip;

  _Part.text(this.text) : field = null, skip = false;

  _Part.field(AudioTagField this.field) : text = '', skip = false;

  _Part.skip() : field = null, text = '', skip = true;
}

/// [text] made safe for a file name on Linux, macOS and Windows: `/`, `\`
/// and `|` become `-`, `:` becomes ` - `, `"` becomes `'`, `<`, `>`, `?`,
/// `*` and control characters are removed, spaces collapsed and trimmed.
String audioTagFileNameText(String text) {
  var buffer = StringBuffer();
  for (var rune in text.runes) {
    if (rune < 0x20 || rune == 0x7f) {
      buffer.write(' ');
      continue;
    }
    switch (rune) {
      case 0x2f || 0x5c || 0x7c: // / \ |
        buffer.write('-');
      case 0x3a: // :
        buffer.write(' - ');
      case 0x22: // "
        buffer.write("'");
      case 0x3c || 0x3e || 0x3f || 0x2a: // < > ? *
        break;
      default:
        buffer.writeCharCode(rune);
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}
