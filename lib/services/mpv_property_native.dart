import 'package:media_kit/media_kit.dart';

/// Set a libmpv option on [player]. Fire-and-forget.
void setMpvProperty(Player player, String name, String value) {
  final platform = player.platform;
  if (platform is NativePlayer) platform.setProperty(name, value);
}
