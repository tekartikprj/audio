import 'dart:typed_data';

import 'package:fs_shim/fs_memory.dart';
import 'package:path/path.dart' as p;
import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:test/test.dart';

/// Writes an MP3 frame, the bitrate and the sound read; fails for `bad.wav`,
/// a part written.
class FakeEncoder implements AudioEncoder {
  final FileSystem fs;

  FakeEncoder(this.fs);

  @override
  Future<void> encodeMp3(
    String source,
    String output, {
    required int bitrate,
  }) async {
    var sound = await fs.file(source).readAsBytes();
    await fs
        .file(output)
        .writeAsBytes(
          Uint8List.fromList([0xff, 0xfb, 0x90, 0x64, bitrate ~/ 2, ...sound]),
        );
    if (fs.path.basename(source) == 'bad.wav') {
      throw const AudioConvertException('Not a sound');
    }
  }
}

void main() {
  late FileSystem fs;
  late AudioConverter converter;

  Future<void> write(String path, [List<int> bytes = const [1, 2]]) async {
    await fs.directory(fs.path.dirname(path)).create(recursive: true);
    await fs.file(path).writeAsBytes(Uint8List.fromList(bytes));
  }

  Future<void> writeMp3(String path, Map<AudioTagField, String> fields) {
    var tag = Id3Tag();
    fields.forEach(tag.setField);
    return write(path, [
      if (fields.isNotEmpty) ...tag.encode(padding: 0),
      ...[0xff, 0xfb, 0x90, 0x64, 7],
    ]);
  }

  setUp(() {
    fs = newFileSystemMemory();
    converter = AudioConverter(fs: fs, encoder: FakeEncoder(fs));
  });

  Future<List<String>> names(String folder) async => [
    await for (var entity in fs.directory(folder).list())
      fs.path.basename(entity.path),
  ]..sort();

  test('audioConvertDefaultFolder', () {
    String of(String folder) => audioConvertDefaultFolder(
      folder,
      const AudioConvertOptions(),
      context: p.posix,
    );
    expect(of('/m/Album - WAV'), '/m/Album - MP3 192');
    expect(of('/m/Album - FLAC 24 bits'), '/m/Album - MP3 192');
    expect(of('/m/flac'), '/m/MP3 192');
    expect(of('/m/Album_wav'), '/m/Album_MP3 192');
    expect(of('/m/Album'), '/m/Album/MP3 192');
    expect(of('/m/Flacon'), '/m/Flacon/MP3 192');
    expect(of('/m/WAV files'), '/m/WAV files/MP3 192');
  });

  test('WAV files tagged as the MP3 files of another folder', () async {
    await write('/album WAV/01 - One.wav');
    await write('/album WAV/02 - Deux.wav');
    await write('/album WAV/03 - Three.wav');
    await writeMp3('/album MP3/01 - One.mp3', {
      AudioTagField.title: 'One',
      AudioTagField.track: '1/3',
    });
    await writeMp3('/album MP3/02 - Two.mp3', {AudioTagField.title: 'Two'});
    await writeMp3('/album MP3/03 - Three.mp3', {});
    var tagSources = await audioTagSourcesOf(fs, '/album MP3');
    // Without tags: nothing to copy.
    expect(tagSources, hasLength(2));
    var plan = await audioConvertPlan(
      fs,
      [
        '/album WAV/01 - One.wav',
        '/album WAV/02 - Deux.wav',
        '/album WAV/03 - Three.wav',
      ],
      outputFolder: '/album MP3 128',
      tagSources: tagSources,
    );
    expect(plan.map((item) => item.problem), [null, null, null]);
    expect(plan.map((item) => item.matchKind), [
      AudioTagMatchKind.name,
      AudioTagMatchKind.track,
      null,
    ]);
    var started = <int>[];
    var results = await converter.convertAll(
      plan,
      options: const AudioConvertOptions(bitrate: 128),
      onStart: (item, done) => started.add(done),
    );
    expect(results.map((result) => result.error), [null, null, null]);
    expect(started, [0, 1, 2]);
    expect(await names('/album MP3 128'), [
      '01 - One.mp3',
      '02 - Deux.mp3',
      '03 - Three.mp3',
    ]);
    var file = fs.file('/album MP3 128/01 - One.mp3');
    var tags = await audioFileReadTags(file);
    expect(tags.getField(AudioTagField.title), 'One');
    expect(tags.getField(AudioTagField.track), '1/3');
    var bytes = await file.readAsBytes();
    expect(bytes.sublist(bytes.length - 3), [64, 1, 2]);
    expect(
      (await audioFileReadTags(
        fs.file('/album MP3 128/03 - Three.mp3'),
      )).hasTags,
      isFalse,
    );
  });

  test('its own tags without a tag folder', () async {
    await writeMp3('/a/one.mp3', {AudioTagField.title: 'One'});
    var plan = await audioConvertPlan(fs, [
      '/a/one.mp3',
    ], outputFolder: '/a/MP3 192');
    await converter.convert(plan.single);
    var tags = await audioFileReadTags(fs.file('/a/MP3 192/one.mp3'));
    expect(tags.getField(AudioTagField.title), 'One');
  });

  test('files never replaced unless asked, never the one converted', () async {
    await write('/a/one.wav');
    await write('/a/one.flac');
    await write('/a/two.wav');
    await writeMp3('/a/three.mp3', {});
    await write('/a/Two.mp3', [0]);
    var sources = ['/a/one.wav', '/a/one.flac', '/a/two.wav', '/a/three.mp3'];
    Future<List<String?>> problems({bool overwrite = false}) async => [
      for (var item in await audioConvertPlan(
        fs,
        sources,
        outputFolder: '/a',
        overwrite: overwrite,
      ))
        item.problem,
    ];
    expect(await problems(), [
      null,
      'Same name as another file',
      // A memory file system tells the case apart.
      null,
      'Would replace a file converted',
    ]);
    await write('/a/two.mp3', [0]);
    expect((await problems())[2], 'Already there');
    expect((await problems(overwrite: true))[2], isNull);
    var plan = await audioConvertPlan(
      fs,
      sources,
      outputFolder: '/a',
      overwrite: true,
    );
    // Only the files without problem are tried.
    expect(await converter.convertAll(plan), hasLength(2));
    expect(await fs.file('/a/two.mp3').readAsBytes(), hasLength(7));
    expect(await fs.file('/a/three.mp3').readAsBytes(), hasLength(5));
  });

  test('a file there since the plan is kept', () async {
    await write('/a/one.wav');
    var plan = await audioConvertPlan(fs, ['/a/one.wav'], outputFolder: '/b');
    await write('/b/one.mp3', [0]);
    var result = (await converter.convertAll(plan)).single;
    expect('${result.error}', 'Already there');
    expect(await fs.file('/b/one.mp3').readAsBytes(), [0]);
    expect(await names('/b'), ['one.mp3']);
  });

  test('a failure leaves nothing, the next files go on; stop', () async {
    await write('/a/bad.wav');
    await write('/a/one.wav');
    var plan = await audioConvertPlan(fs, [
      '/a/bad.wav',
      '/a/one.wav',
    ], outputFolder: '/b');
    var results = await converter.convertAll(plan);
    expect('${results.first.error}', 'Not a sound');
    expect(results.last.error, isNull);
    expect(await names('/b'), ['one.mp3']);

    plan = await audioConvertPlan(fs, [
      '/a/bad.wav',
      '/a/one.wav',
    ], outputFolder: '/c');
    var done = 0;
    results = await converter.convertAll(
      plan,
      onStart: (_, _) => done++,
      isCancelled: () => done == 1,
    );
    expect(results, hasLength(1));
  });

  test('audioTagCopyPlan: a file never matches itself', () async {
    await writeMp3('/a/01 - One.mp3', {AudioTagField.title: 'One'});
    await writeMp3('/a/01 - One.flac', {});
    var sources = await audioTagSourcesOf(fs, '/a');
    var plan = audioTagCopyPlan(['/a/01 - One.mp3'], sources);
    expect(plan.single.tagSource, isNull);
    plan = audioTagCopyPlan(['/a/01 - One.flac'], sources);
    expect(plan.single.tagSource!.path, '/a/01 - One.mp3');
  });
}
