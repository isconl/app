// BI26121222 (Sconl, 12 Dec 2026): frames in their own view, and a filter for the gallery.
import 'package:flutter_test/flutter_test.dart';
import 'package:isconl/data/hold_media.dart';

HoldMediaItem it(String path, {int w = 0, int h = 0, String? when, List<String> tags = const [], String kind = 'image'}) =>
    HoldMediaItem(path: path, name: path.split('/').last, kind: kind, width: w, height: h, modified: when == null ? null : DateTime.parse(when), tags: tags);

void main() {
  final items = [
    it('Camera/IMG_2024.jpg', w: 3000, h: 4000, when: '2024-12-05'),
    it('Camera/IMG_2025.jpg', w: 4000, h: 3000, when: '2025-06-02', tags: ['painting', 'portrait']),
    it('Videos/frames/frame_0012.jpg'),
    it('Screens/clip-f00042.png'),
    it('Art/x.jpg', tags: ['frame']),
    it('Videos/a.mp4', kind: 'video'),
  ];

  test('frames are found by folder, name and tag, never videos', () {
    expect(items.where(isGalleryFrame).map((i) => i.path), ['Videos/frames/frame_0012.jpg', 'Screens/clip-f00042.png', 'Art/x.jpg']);
  });

  test('the photos view leaves frames out; the frames view shows only them', () {
    expect(const GalleryFilter().apply(items).length, 3);
    expect(const GalleryFilter(frames: true).apply(items).length, 3);
  });

  test('year, folder, shape, tag and text narrow it', () {
    expect(const GalleryFilter(year: 2025).apply(items).single.path, 'Camera/IMG_2025.jpg');
    expect(const GalleryFilter(folder: 'Camera').apply(items).length, 2);
    expect(const GalleryFilter(orientation: 'portrait').apply(items).single.path, 'Camera/IMG_2024.jpg');
    expect(const GalleryFilter(tag: 'painting').apply(items).length, 1);
    expect(const GalleryFilter(query: 'paint').apply(items).length, 1);
    expect(const GalleryFilter(year: 2025).copy(clear: true).narrowed, isFalse);
  });

  test('tags parse from a list or a comma string', () {
    expect(HoldMediaItem.from({'path': 'a.jpg', 'tags': ['Sky', ' sea ']}).tags, ['sky', 'sea']);
    expect(HoldMediaItem.from({'path': 'a.jpg', 'tags': 'a, b'}).tags, ['a', 'b']);
  });
}
