import 'package:flutter_test/flutter_test.dart';
import 'package:nabd_media/models.dart';

void main() {
  test('detectPlatformLabel identifies major social platforms', () {
    expect(detectPlatformLabel('https://www.youtube.com/watch?v=abc'), 'YouTube');
    expect(detectPlatformLabel('https://vm.tiktok.com/ZM123/'), 'TikTok');
    expect(detectPlatformLabel('https://www.instagram.com/reel/xyz/'), 'Instagram');
    expect(detectPlatformLabel('https://x.com/user/status/42'), 'X (Twitter)');
    expect(detectPlatformLabel('https://soundcloud.com/a/b'), 'SoundCloud');
  });

  test('formatBytes and formatDuration produce readable strings', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1536), '1.50 KB');
    expect(formatDuration(125), '2:05');
    expect(formatDuration(3661), '1:01:01');
  });
}
