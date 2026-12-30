import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';

import 'bindings.dart';

typedef _BufFreeC = Void Function(Pointer<Uint8>, Size);
typedef _BufFree = void Function(Pointer<Uint8>, int);
typedef _BytesC = Pointer<Uint8> Function(Pointer<Uint8>, Size, Pointer<Size>);
typedef _Bytes = Pointer<Uint8> Function(Pointer<Uint8>, int, Pointer<Size>);
typedef _FileC = Pointer<Uint8> Function(Pointer<Utf8>, Pointer<Size>);
typedef _File = Pointer<Uint8> Function(Pointer<Utf8>, Pointer<Size>);
typedef _ProbeBytesC = Pointer<Uint8> Function(
  Pointer<Uint8>,
  Size,
  Pointer<Utf8>,
  Pointer<Size>,
);
typedef _ProbeBytes = Pointer<Uint8> Function(
  Pointer<Uint8>,
  int,
  Pointer<Utf8>,
  Pointer<Size>,
);
typedef _SpectrumC = Pointer<Uint8> Function(
  Pointer<Utf8>,
  Uint32,
  Pointer<Size>,
);
typedef _Spectrum = Pointer<Uint8> Function(Pointer<Utf8>, int, Pointer<Size>);

/// Audio container as reported by the probe; mirrors the Rust `Container`.
enum ProbedContainer { mp3, flac, m4a, ogg, wav, aac, unknown }

/// Tags and duration of one audio file. Empty strings mean "not tagged".
class ProbedAudio {
  const ProbedAudio({
    this.container = ProbedContainer.unknown,
    this.duration = Duration.zero,
    this.trackNumber,
    this.title = '',
    this.artist = '',
    this.album = '',
    this.cover,
    this.replayGainDb,
  });

  final ProbedContainer container;
  final Duration duration;
  final int? trackNumber;
  final String title;
  final String artist;
  final String album;

  /// Encoded picture bytes (JPEG / PNG / ...), if the file embeds one.
  final Uint8List? cover;

  /// `REPLAYGAIN_TRACK_GAIN` in dB, `null` when the file is not tagged.
  final double? replayGainDb;
}

/// Colours of one cover as ARGB ints; `0` means the slot is empty.
class CoverSwatches {
  const CoverSwatches({
    required this.dominant,
    required this.vibrant,
    required this.lightVibrant,
    required this.darkVibrant,
    required this.muted,
    required this.lightMuted,
    required this.darkMuted,
    required this.all,
  });

  final int dominant;
  final int vibrant;
  final int lightVibrant;
  final int darkVibrant;
  final int muted;
  final int lightMuted;
  final int darkMuted;

  /// Every usable swatch, most populous first.
  final List<int> all;
}

/// Persistent lazy worker isolate so repeated probes/analyses reuse one loaded
/// native library instead of spawning a fresh isolate per file.
class _ToolWorker {
  _ToolWorker._(this._sendPort);

  final SendPort _sendPort;

  static Future<_ToolWorker> spawn(String? libraryPathOverride) async {
    final ready = ReceivePort();
    await Isolate.spawn(
      _entry,
      (ready.sendPort, libraryPathOverride),
      debugName: 'amusic-tools-worker',
    );
    final sendPort = await ready.first as SendPort;
    ready.close();
    return _ToolWorker._(sendPort);
  }

  static void _entry((SendPort, String?) init) {
    final (mainPort, libPath) = init;
    if (libPath != null) AmusicNative.overrideLibrary(libPath);
    final tools = AmusicTools.instance;
    final inbox = ReceivePort();
    mainPort.send(inbox.sendPort);

    inbox.listen((message) {
      final (SendPort reply, String op, Object? arg1, Object? arg2) =
          message as (SendPort, String, Object?, Object?);
      try {
        final Object? result = switch (op) {
          'probeFile' => tools.probeFile(arg1! as String),
          'spectrumFile' => tools.spectrumFile(
            arg1! as String,
            bands: arg2! as int,
          ),
          _ => throw UnsupportedError('Unknown tool op: $op'),
        };
        reply.send((true, result));
      } on Object catch (error, stack) {
        reply.send((false, '$error\n$stack'));
      }
    });
  }

  Future<T> invoke<T>(String op, Object? arg1, [Object? arg2]) async {
    final reply = ReceivePort();
    _sendPort.send((reply.sendPort, op, arg1, arg2));
    final (ok, payload) = await reply.first as (bool, Object?);
    reply.close();
    if (!ok) throw StateError(payload.toString());
    return payload as T;
  }
}

/// Bounded round-robin pool of persistent worker isolates.
class _WorkerPool {
  static final int _maxWorkers = math.min(
    math.max(Platform.numberOfProcessors, 2),
    4,
  );
  static final List<Future<_ToolWorker>> _workers = [];
  static String? _poolLibPath;
  static int _cursor = 0;

  static Future<_ToolWorker> _nextWorker() {
    final path = AmusicNative.libraryPathOverride;
    if (_poolLibPath != path) {
      _workers.clear();
      _poolLibPath = path;
      _cursor = 0;
    }
    if (_workers.length < _maxWorkers) {
      final w = _ToolWorker.spawn(path);
      _workers.add(w);
      return w;
    }
    final w = _workers[_cursor % _workers.length];
    _cursor++;
    return w;
  }

  static Future<T> run<T>(String op, Object? arg1, [Object? arg2]) async {
    final worker = await _nextWorker();
    return worker.invoke<T>(op, arg1, arg2);
  }
}

/// The engine's stateless helpers: cover palettes, tag probing and spectrum.
/// Plain calls are synchronous; the `*Async` ones run on a persistent worker
/// isolate pool so scanning or analysis never blocks frames or pays per-call
/// isolate startup cost.
class AmusicTools {
  AmusicTools._(DynamicLibrary lib)
    : _free = lib.lookupFunction<_BufFreeC, _BufFree>('amusic_buffer_free'),
      _paletteRgba = lib.lookupFunction<_BytesC, _Bytes>(
        'amusic_cover_palette_rgba',
      ),
      _probeFile = lib.lookupFunction<_FileC, _File>('amusic_probe_file'),
      _probeBytes = lib.lookupFunction<_ProbeBytesC, _ProbeBytes>(
        'amusic_probe_bytes',
      ),
      _spectrum = lib.lookupFunction<_SpectrumC, _Spectrum>(
        'amusic_spectrum_file',
      );

  final _BufFree _free;
  final _Bytes _paletteRgba;
  final _File _probeFile;
  final _ProbeBytes _probeBytes;
  final _Spectrum _spectrum;

  static AmusicTools? _shared;

  /// The instance of the current isolate.
  static AmusicTools get instance => _shared ??= AmusicTools._(
    AmusicNative.libraryPathOverride != null
        ? DynamicLibrary.open(AmusicNative.libraryPathOverride!)
        : AmusicNative.openDefault(),
  );

  /// Runs [task] with the helpers inside a short lived isolate.
  static Future<T> run<T>(T Function(AmusicTools tools) task) {
    final path = AmusicNative.libraryPathOverride;
    return Isolate.run(() {
      if (path != null) AmusicNative.overrideLibrary(path);
      return task(instance);
    });
  }

  Uint8List? _take(Pointer<Uint8> ptr, Pointer<Size> len) {
    if (ptr == nullptr) return null;
    final bytes = Uint8List.fromList(ptr.asTypedList(len.value));
    _free(ptr, len.value);
    return bytes;
  }

  // --------------------------------------------------------------- cover

  /// Palette of raw 8-bit RGBA pixels (`rgba.length` must be a multiple of 4).
  /// Runs in <0.2 ms on a 112x112 thumbnail thanks to Rust's flat histogram.
  CoverSwatches? coverPaletteRgba(Uint8List rgba) {
    if (rgba.length < 4) return null;
    return using((arena) {
      final data = arena<Uint8>(rgba.length)
        ..asTypedList(rgba.length).setAll(0, rgba);
      final len = arena<Size>();
      final out = _take(_paletteRgba(data, rgba.length, len), len);
      if (out == null) return null;
      final view = ByteData.sublistView(out);
      int at(int i) => view.getUint32(i * 4, Endian.little);
      final count = at(7);
      return CoverSwatches(
        dominant: at(0),
        vibrant: at(1),
        lightVibrant: at(2),
        darkVibrant: at(3),
        muted: at(4),
        lightMuted: at(5),
        darkMuted: at(6),
        all: [for (var i = 0; i < count; i++) at(8 + i)],
      );
    });
  }

  /// Decodes an encoded picture (JPEG/PNG/WebP/...) at 112 px using Flutter's
  /// native platform image codec, then quantises the RGBA pixels in Rust.
  static Future<CoverSwatches?> coverPaletteAsync(Uint8List encoded) async {
    if (encoded.isEmpty) return null;
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(encoded, targetWidth: 112);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) return null;
      return instance.coverPaletteRgba(byteData.buffer.asUint8List());
    } on Object {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  // --------------------------------------------------------------- probe

  /// Tags of the file at [path]; unreadable files give empty metadata.
  ProbedAudio probeFile(String path) => using((arena) {
    final len = arena<Size>();
    return _decodeProbe(
      _take(_probeFile(path.toNativeUtf8(allocator: arena), len), len),
    );
  });

  /// Tags of an in-memory file; [extension] (no dot) hints the format.
  ProbedAudio probeBytes(Uint8List data, {String extension = ''}) =>
      using((arena) {
        final buf = arena<Uint8>(data.length == 0 ? 1 : data.length)
          ..asTypedList(data.length).setAll(0, data);
        final len = arena<Size>();
        return _decodeProbe(
          _take(
            _probeBytes(
              buf,
              data.length,
              extension.toNativeUtf8(allocator: arena),
              len,
            ),
            len,
          ),
        );
      });

  static Future<ProbedAudio> probeFileAsync(String path) =>
      _WorkerPool.run<ProbedAudio>('probeFile', path);

  static ProbedAudio _decodeProbe(Uint8List? raw) {
    if (raw == null) return const ProbedAudio();
    final view = ByteData.sublistView(raw);
    var at = 0;
    final container = ProbedContainer
        .values[raw[at].clamp(0, ProbedContainer.values.length - 1)];
    at += 1;
    final micros = view.getInt64(at, Endian.little);
    at += 8;
    final track = view.getInt32(at, Endian.little);
    at += 4;
    final gain = view.getFloat32(at, Endian.little);
    at += 4;
    String readString() {
      final n = view.getUint32(at, Endian.little);
      at += 4;
      final s = utf8.decode(raw.sublist(at, at + n), allowMalformed: true);
      at += n;
      return s;
    }

    final title = readString();
    final artist = readString();
    final album = readString();
    final coverLength = view.getUint32(at, Endian.little);
    at += 4;
    return ProbedAudio(
      container: container,
      duration: Duration(microseconds: micros),
      trackNumber: track > 0 ? track : null,
      title: title,
      artist: artist,
      album: album,
      cover: coverLength == 0
          ? null
          : Uint8List.fromList(raw.sublist(at, at + coverLength)),
      // Rust sends NaN for "not tagged".
      replayGainDb: gain.isNaN ? null : gain.toDouble(),
    );
  }

  // ------------------------------------------------------------ spectrum

  /// Timeline spectrum envelope for a local path or supported URL.
  /// Values are normalised bytes so the UI can paint them without decoding
  /// audio data or doing DSP on the Flutter isolate.
  Uint8List? spectrumFile(String path, {int bands = 96}) => using((arena) {
    final len = arena<Size>();
    final out = _take(
      _spectrum(
        path.toNativeUtf8(allocator: arena),
        bands.clamp(1, 255).toInt(),
        len,
      ),
      len,
    );
    return out;
  });

  /// Runs [spectrumFile] on the persistent worker isolate pool.
  static Future<Uint8List?> spectrumFileAsync(String path, {int bands = 96}) =>
      _WorkerPool.run<Uint8List?>('spectrumFile', path, bands);
}
