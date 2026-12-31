import 'package:material_ui/material_ui.dart';

import 'vector_icon.dart';
import 'vector_palette.dart';

/// Navigation, inset work panels and floating controls share one set of
/// surfaces. Derive tints from the workspace theme, including high contrast.
extension WorkspaceUI on BuildContext {
  Duration get feedbackDuration => MediaQuery.disableAnimationsOf(this)
      ? Duration.zero
      : const Duration(milliseconds: 80);

  Color surfaceTint(
    Color tint, {
    double amount = .09,
    VectorColor base = VectorColor.bg2,
  }) =>
      Color.alphaBlend(tint.withValues(alpha: amount), appearance.color(base));

  BoxDecoration workPanel({
    Color? tone,
    bool selected = false,
    double radius = 12,
    VectorColor base = VectorColor.bg2,
  }) {
    final c = appearance.color;
    final ink = tone ?? c(VectorColor.accent);
    return BoxDecoration(
      color: selected || tone != null
          ? surfaceTint(ink, amount: selected ? .12 : .05, base: base)
          : c(base),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: selected
            ? surfaceTint(
                ink,
                amount: appearance.contrast ? .95 : .60,
                base: base,
              )
            : c(VectorColor.stroke2),
      ),
    );
  }
}

/// One title treatment for full pages and nested sections. Exposes a real
/// heading and leaves the text accessible when an action bar is crowded.
class WorkspaceTitle extends StatelessWidget {
  const WorkspaceTitle(
    this.title,
    this.icon, {
    super.key,
    this.small = false,
    this.tone,
  });
  final String title;
  final IconData icon;
  final bool small;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final ink = tone ?? c(VectorColor.accent);
    final compact = context.appearance.compact;
    return Semantics(
      header: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: small
                ? 26
                : compact
                ? 30
                : 36,
            height: small
                ? 26
                : compact
                ? 30
                : 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.surfaceTint(ink, amount: .13),
              borderRadius: BorderRadius.circular(small ? 7 : 10),
            ),
            child: ExcludeSemantics(
              child: VectorIcon(
                icon,
                size: small
                    ? 15
                    : compact
                    ? 18
                    : 21,
                color: ink,
              ),
            ),
          ),
          SizedBox(width: small ? 8 : 11),
          Flexible(
            child: Text(
              context.ui(title),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: small
                    ? 16
                    : compact
                    ? 22
                    : 25,
                height: 1.2,
                letterSpacing: small ? -.12 : -.5,
                fontWeight: FontWeight.w700,
                color: c(VectorColor.text1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact status marker. The name and quantity remain separate from color.
class WorkCount extends StatelessWidget {
  const WorkCount(this.count, {super.key, this.tone});
  final int count;
  final Color? tone;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final ink = tone ?? c(VectorColor.text2);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.surfaceTint(ink, amount: .10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          '$count',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class WorkspaceEmpty extends StatelessWidget {
  const WorkspaceEmpty(
    this.icon,
    this.title, {
    super.key,
    this.hint,
    this.action,
  });
  final IconData icon;
  final String title;
  final String? hint;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: context.workPanel(
                    tone: c(VectorColor.accent),
                    radius: 16,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: VectorIcon(
                      icon,
                      size: 27,
                      color: c(VectorColor.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 18,
                    color: c(VectorColor.text1),
                  ),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    hint!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      height: 1.5,
                      fontSize: 13.5,
                      color: c(VectorColor.text3),
                    ),
                  ),
                ],
                if (action != null) ...[const SizedBox(height: 16), action!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
