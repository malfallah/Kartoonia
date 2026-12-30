import 'package:flutter/widgets.dart';
import 'player_screen.dart';

/// The app always plays the title itself; trailers are browser-demo only.
Widget playerFor(PlayerArgs args) => PlayerScreen(args: args);
