import 'dart:typed_data';

/// Canvas size and palette. Mirrored in functions/src/place.ts; crossLanguageParity.test.ts checks they match.
const int placeWidth = 90;
const int placeHeight = 195;
const int placeBandRows = 13;
const int placeChunkCount = placeHeight ~/ placeBandRows;
const int placeChunkPixels = placeWidth * placeBandRows;
const int placePixelCount = placeWidth * placeHeight;

/// 24 colours, stored as the letters `a` to `x`. Index 0 is the blank canvas.
const List<int> placePalette = <int>[
  0xFFFFFFFF,
  0xFFD4D7DD,
  0xFF8A8F98,
  0xFF3F434A,
  0xFF111214,
  0xFF6B3E2E,
  0xFFB9773E,
  0xFFFFD8B1,
  0xFFE5243B,
  0xFFFF6B6B,
  0xFFFF8A00,
  0xFFFFC93C,
  0xFFFFF3A3,
  0xFF9BE15D,
  0xFF2DB34A,
  0xFF0B6E4F,
  0xFF2EC4B6,
  0xFF7FDBFF,
  0xFF1E88E5,
  0xFF243B8F,
  0xFF7B61FF,
  0xFFB04BD6,
  0xFFFF6FB5,
  0xFFFFB3D9,
];

const int _a = 0x61;

/// Palette index of one stored letter; anything else is blank.
int placeLetterIndex(int codeUnit) {
  final int index = codeUnit - _a;
  return index >= 0 && index < placePalette.length ? index : 0;
}

/// Palette indices of one chunk: `base` with the overlay `d` (offset -> letter) applied.
Uint8List decodePlaceChunk(Object? base, Object? overlay) {
  final Uint8List out = Uint8List(placeChunkPixels);
  if (base is String) {
    for (int i = 0; i < placeChunkPixels && i < base.length; i++) {
      out[i] = placeLetterIndex(base.codeUnitAt(i));
    }
  }
  if (overlay is Map) {
    overlay.forEach((Object? key, Object? value) {
      final int? offset = int.tryParse('$key');
      if (offset != null && offset >= 0 && offset < placeChunkPixels && value is String && value.length == 1) {
        out[offset] = placeLetterIndex(value.codeUnitAt(0));
      }
    });
  }
  return out;
}

/// Palette indices of a whole canvas from its 17,550 stored letters.
Uint8List decodePlacePixels(String letters) {
  final Uint8List out = Uint8List(placePixelCount);
  for (int i = 0; i < placePixelCount && i < letters.length; i++) {
    out[i] = placeLetterIndex(letters.codeUnitAt(i));
  }
  return out;
}

enum PlaceStatus {
  open,
  frozen,

  /// An admin took the week down. It is never open and never shown.
  removed,
}

/// `placeCanvases/{weekKey}`. The final fields are set when the week ends.
class PlaceCanvas {
  const PlaceCanvas({
    required this.weekKey,
    required this.status,
    required this.startsAt,
    required this.endsAt,
    this.finalPixels,
    this.wallUrl = '',
    this.thumbUrl = '',
    this.contributors = 0,
    this.placements = 0,
  });

  final String weekKey;
  final PlaceStatus status;
  final DateTime startsAt;
  final DateTime endsAt;
  final String? finalPixels;
  final String wallUrl;
  final String thumbUrl;
  final int contributors;
  final int placements;

  bool isOpenAt(DateTime now) => status == PlaceStatus.open && !now.isBefore(startsAt) && now.isBefore(endsAt);

  static PlaceCanvas? fromMap(Map<String, dynamic> data, String id) {
    final Object? starts = data['startsAt'];
    final Object? ends = data['endsAt'];
    if (starts is! num || ends is! num) return null;
    final Object? status = data['status'];
    final PlaceStatus? parsed = switch (status) {
      'open' => PlaceStatus.open,
      'frozen' => PlaceStatus.frozen,
      'removed' => PlaceStatus.removed,
      _ => null,
    };
    if (parsed == null) return null;
    final Object? pixels = data['final'];
    int count(Object? v) => v is num ? v.toInt() : 0;
    String text(Object? v) => v is String ? v : '';
    return PlaceCanvas(
      weekKey: id,
      status: parsed,
      startsAt: DateTime.fromMillisecondsSinceEpoch(starts.toInt()),
      endsAt: DateTime.fromMillisecondsSinceEpoch(ends.toInt()),
      finalPixels: pixels is String && pixels.length == placePixelCount ? pixels : null,
      wallUrl: text(data['wallUrl']),
      thumbUrl: text(data['thumbUrl']),
      contributors: count(data['contributors']),
      placements: count(data['placements']),
    );
  }
}

/// Why a pixel was not placed. [unconfirmed] is a call that did not reach an answer.
enum PlaceRefusal {
  disabled,
  guest,
  tooNew,
  banned,
  closed,
  cooldown,

  /// The server refused for a reason the app does not name (bad input, server error it answered).
  failed,

  /// The call got no answer (timeout, offline, server unreachable). The pixel may or may not have landed.
  unconfirmed;

  static PlaceRefusal fromWire(Object? reason) => switch (reason) {
    'place_disabled' => disabled,
    'place_guest' => guest,
    'place_too_new' => tooNew,
    'place_banned' => banned,
    'place_closed' => closed,
    'place_cooldown' => cooldown,
    _ => failed,
  };
}

/// One placement answer: the next time this user may place, or a refusal.
sealed class PlaceResult {
  const PlaceResult();
}

final class PlacePlaced extends PlaceResult {
  const PlacePlaced(this.nextAt, this.cooldown);

  final DateTime nextAt;
  final Duration cooldown;
}

final class PlaceRefused extends PlaceResult {
  const PlaceRefused(this.refusal, {this.nextAt});

  final PlaceRefusal refusal;
  final DateTime? nextAt;
}
