import 'dart:ui';

enum VectorTheme { dark, mid, light, aura }

enum VectorColor {
  bg0,
  bg1,
  bg2,
  bg3,
  bg4,
  bg5,
  stroke1,
  stroke2,
  stroke3,
  stroke4,
  text1,
  text2,
  text3,
  text4,
  accent,
  accentHover,
  accentSoft,
  accentLine,
  onAccent,
  danger,
  dangerSoft,
  warn,
  success,
  hover,
  active,
  headBg,
  cardBg,
  cardStroke,
}

/// Base surfaces from tokens.css with the light text overrides from polish.css.
const _palettes = <VectorTheme, List<Color>>{
  VectorTheme.dark: [
    Color(0xff0d0e0e), // bg-0
    Color(0xff131414), // bg-1
    Color(0xff191a1a), // bg-2
    Color(0xff202121), // bg-3
    Color(0xff282929), // bg-4
    Color(0xff313232), // bg-5
    Color(0xff222323), // stroke-1
    Color(0xff2e3030), // stroke-2
    Color(0xff3c3e3e), // stroke-3
    Color(0xff4f5151), // stroke-4
    Color(0xffeceeeb), // text-1
    Color(0xffc9cdc8), // text-2
    Color(0xffa3a8a3), // text-3
    Color(0xff868b86), // text-4
    Color(0xfff2a66c), // accent
    Color(0xfff7bc8f), // accent-h
    Color.fromRGBO(242, 166, 108, 0.14), // accent-soft
    Color.fromRGBO(242, 166, 108, 0.5), // accent-line
    Color(0xff1f160f), // on-accent
    Color(0xfff28b82), // danger
    Color.fromRGBO(242, 139, 130, 0.13), // danger-soft
    Color(0xffe6c37a), // warn
    Color(0xff9ccfb6), // success
    Color.fromRGBO(255, 255, 255, 0.045), // hover
    Color.fromRGBO(255, 255, 255, 0.085), // active
    Color(0xff1c1e1f), // head-bg
    Color(0xff1b1d1e), // card-bg
    Color(0xff292b2c), // card-stroke
  ],
  VectorTheme.mid: [
    Color(0xff363b3f), // bg-0
    Color(0xff3e4347), // bg-1
    Color(0xff464c50), // bg-2
    Color(0xff50565b), // bg-3
    Color(0xff5b6267), // bg-4
    Color(0xff666e74), // bg-5
    Color(0xff4a5055), // stroke-1
    Color(0xff565d63), // stroke-2
    Color(0xff646c72), // stroke-3
    Color(0xff7c858c), // stroke-4
    Color(0xfff4f5f3), // text-1
    Color(0xffe1e4e1), // text-2
    Color(0xffc7ccc8), // text-3
    Color(0xffabb1ad), // text-4
    Color(0xfff2a66c), // accent
    Color(0xfff7bc8f), // accent-h
    Color.fromRGBO(242, 166, 108, 0.17), // accent-soft
    Color.fromRGBO(242, 166, 108, 0.5), // accent-line
    Color(0xff1f160f), // on-accent
    Color(0xffff9d94), // danger
    Color.fromRGBO(255, 157, 148, 0.16), // danger-soft
    Color(0xffeed08d), // warn
    Color(0xffa9dcc2), // success
    Color.fromRGBO(255, 255, 255, 0.07), // hover
    Color.fromRGBO(255, 255, 255, 0.12), // active
    Color(0xff474d52), // head-bg
    Color(0xff4c5358), // card-bg
    Color(0xff5c646a), // card-stroke
  ],
  VectorTheme.light: [
    Color(0xfff4f2ee), // bg-0
    Color(0xfffaf9f6), // bg-1
    Color(0xffffffff), // bg-2
    Color(0xfff1efe9), // bg-3
    Color(0xffe8e5dd), // bg-4
    Color(0xffddd9cf), // bg-5
    Color(0xffe3e0d8), // stroke-1
    Color(0xffd5d1c6), // stroke-2
    Color(0xffc2bdaf), // stroke-3
    Color(0xffa49e8e), // stroke-4
    Color(0xff26221c), // text-1
    Color(0xff46413a), // text-2
    Color(0xff565148), // text-3
    Color(0xff6d675d), // text-4
    Color(0xffc9762e), // accent
    Color(0xffb96820), // accent-h
    Color.fromRGBO(201, 118, 46, 0.14), // accent-soft
    Color.fromRGBO(201, 118, 46, 0.5), // accent-line
    Color(0xfffff7ef), // on-accent
    Color(0xffc44e42), // danger
    Color.fromRGBO(196, 78, 66, 0.12), // danger-soft
    Color(0xffa07a24), // warn
    Color(0xff3e7d5c), // success
    Color.fromRGBO(38, 34, 28, 0.05), // hover
    Color.fromRGBO(38, 34, 28, 0.1), // active
    Color(0xfff6f4f0), // head-bg
    Color(0xffffffff), // card-bg
    Color(0xffdfdbd2), // card-stroke
  ],
  VectorTheme.aura: [
    Color(0xff0f1017), // bg-0
    Color(0xff141523), // bg-1
    Color(0xff191a2b), // bg-2
    Color(0xff1f2133), // bg-3
    Color(0xff282a40), // bg-4
    Color(0xff333650), // bg-5
    Color(0xff232438), // stroke-1
    Color(0xff303252), // stroke-2
    Color(0xff41446e), // stroke-3
    Color(0xff575b8c), // stroke-4
    Color(0xffeef0ff), // text-1
    Color(0xffccd0ec), // text-2
    Color(0xffa6abd2), // text-3
    Color(0xff878db6), // text-4
    Color(0xfff2a66c), // accent
    Color(0xfff7bc8f), // accent-h
    Color.fromRGBO(242, 166, 108, 0.14), // accent-soft
    Color.fromRGBO(242, 166, 108, 0.5), // accent-line
    Color(0xff221507), // on-accent
    Color(0xfff28b82), // danger
    Color.fromRGBO(242, 139, 130, 0.13), // danger-soft
    Color(0xffe6c37a), // warn
    Color(0xff9ccfb6), // success
    Color.fromRGBO(164, 174, 255, 0.06), // hover
    Color.fromRGBO(164, 174, 255, 0.1), // active
    Color.fromRGBO(30, 32, 52, 0.72), // head-bg
    Color.fromRGBO(30, 32, 52, 0.55), // card-bg
    Color(0xff3a3d66), // card-stroke
  ],
};

extension VectorThemeColors on VectorTheme {
  Color color(VectorColor role) => _palettes[this]![role.index];
}

/// Portotip1 navigation surfaces. Content screens keep their own theme.
abstract final class VectorChrome {
  static const sidebar = Color(0xff1a1816);
  static Color color(VectorColor role) => switch (role) {
    VectorColor.bg1 => const Color(0xff181614),
    VectorColor.stroke1 => const Color(0xff282522),
    VectorColor.text1 => const Color(0xffe8dfd2),
    VectorColor.text2 => const Color(0xffccc3b7),
    VectorColor.text3 => const Color(0xffaaa196),
    VectorColor.accentSoft => const Color.fromRGBO(242, 166, 108, .08),
    _ => VectorTheme.dark.color(role),
  };
}
