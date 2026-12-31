import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Stroke paths carried over from the original Vector icon set.
class VectorIcon extends StatelessWidget {
  const VectorIcon(this.icon, {super.key, this.size, this.color});
  final IconData icon;
  final double? size;
  final Color? color;
  static final _paths = <IconData, String>{
    Icons.auto_awesome_outlined: '<path d="m10 3 2.4 7.6L20 13l-7.6 2.4L10 23l-2.4-7.6L1 13l6.6-2.4L10 3ZM19 1v6m-3-3h6"/>',
    Icons.book_outlined: '<path d="M5 19V5a2 2 0 0 1 2-2h12v18H7a2 2 0 0 1 0-4h12"/><path d="M10 3v8l2.5-2L15 11V3"/>',
    Icons.arrow_outward: '<path d="M5 19 19 5M6 5h13v13"/>',
    Icons.link: '<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7"/>',
    Icons.star_border: '<path d="m12 2 3.1 6.4 7 1-5.1 5 1.2 7-6.2-3.3-6.2 3.3 1.2-7-5.1-5 7-1Z"/>',
    Icons.search: '<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>',
    Icons.add: '<path d="M5 12h14"/><path d="M12 5v14"/>',
    Icons.check: '<path d="M20 6 9 17l-5-5"/>',
    Icons.close: '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>',
    Icons.expand_more: '<path d="m6 9 6 6 6-6"/>',
    Icons.chevron_right: '<path d="m9 18 6-6-6-6"/>',
    Icons.arrow_back: '<path d="M19 12H5m7-7-7 7 7 7"/>',
    Icons.arrow_forward: '<path d="M5 12h14m-7-7 7 7-7 7"/>',
    Icons.chevron_left: '<path d="m15 18-6-6 6-6"/>',
    Icons.more_horiz: '<circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/><circle cx="5" cy="12" r="1"/>',
    Icons.calendar_month_outlined: '<path d="M8 2v4"/><path d="M16 2v4"/><rect width="18" height="18" x="3" y="4" rx="2"/><path d="M3 10h18"/>',
    Icons.home_outlined: '<path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><polyline points="9 22 9 12 15 12 15 22"/>',
    Icons.track_changes: '<circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/>',
    Icons.check_circle_outline:
        '<circle cx="12" cy="12" r="10"/><path d="m9 12 2 2 4-4"/>',
    Icons.dashboard_outlined: '<rect width="7" height="9" x="3" y="3" rx="1"/><rect width="7" height="5" x="14" y="3" rx="1"/><rect width="7" height="9" x="14" y="12" rx="1"/><rect width="7" height="5" x="3" y="16" rx="1"/>',
    Icons.view_kanban_outlined:
        '<path d="M6 5v11"/><path d="M12 5v6"/><path d="M18 5v14"/>',
    Icons.list: '<path d="M3 12h.01"/><path d="M3 18h.01"/><path d="M3 6h.01"/><path d="M8 12h13"/><path d="M8 18h13"/><path d="M8 6h13"/>',
    Icons.description_outlined: '<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/><path d="M10 9H8"/><path d="M16 13H8"/><path d="M16 17H8"/>',
    Icons.person_add_alt_outlined: '<path d="M2 21a8 8 0 0 1 13.292-6"/><circle cx="10" cy="8" r="6"/><path d="M19 16v6"/><path d="M22 19h-6"/>',
    Icons.people_outline: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>',
    Icons.delete_outline: '<path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/><line x1="10" x2="10" y1="11" y2="17"/><line x1="14" x2="14" y1="11" y2="17"/>',
    Icons.send_outlined: '<line x1="22" x2="11" y1="2" y2="13"/><polygon points="22 2 15 22 11 13 2 9 22 2"/>',
    Icons.push_pin_outlined: '<path d="M12 17v5"/><path d="M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z"/>',
    Icons.edit_outlined:
        '<path d="M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z"/>',
    Icons.chat_bubble_outline: '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
    Icons.layers_outlined: '<path d="M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83Z"/><path d="m22 17.65-9.17 4.16a2 2 0 0 1-1.66 0L2 17.65"/><path d="m22 12.65-9.17 4.16a2 2 0 0 1-1.66 0L2 12.65"/>',
    Icons.flag_outlined: '<path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z"/><line x1="4" x2="4" y1="22" y2="15"/>',
    Icons.settings_outlined: '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
    Icons.upload: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="17 8 12 3 7 8"/><line x1="12" x2="12" y1="3" y2="15"/>',
    Icons.radio_button_unchecked: '<circle cx="12" cy="12" r="9"/>',
    Icons.vertical_split:
        '<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M9 3v18"/>',
    Icons.folder_outlined:
        '<path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v10H3z"/>',
    Icons.insert_drive_file_outlined:
        '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v5h4"/>',
    Icons.note_add_outlined: '<path d="M6 3h8l4 4v14H6z"/><path d="M14 3v5h4"/><path d="M12 11v6"/><path d="M9 14h6"/>',
    Icons.create_new_folder_outlined: '<path d="M3 7a2 2 0 0 1 2-2h5l2 2h7a2 2 0 0 1 2 2v10H3z"/><path d="M12 10v6"/><path d="M9 13h6"/>',
    Icons.subdirectory_arrow_left: '<polyline points="9 10 4 15 9 20"/><path d="M20 4v7a4 4 0 0 1-4 4H4"/>',
    Icons.calendar_today_outlined: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4m10-4v4M3 10h18"/>',
    Icons.view_sidebar_outlined:
        '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M15 4v16"/>',
    Icons.tune: '<path d="M3 7h5m5 0h8M3 17h9m5 0h4"/><circle cx="10.5" cy="7" r="2.5"/><circle cx="14.5" cy="17" r="2.5"/>',
    Icons.person_outline:
        '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 7 0 0 1 16 0"/>',
    Icons.add_task: '<path d="M21 11a9 9 0 1 1-7-8M8 12l3 3 10-11"/>',
    Icons.visibility_outlined: '<path d="M2 12Q12 -3 22 12Q12 27 2 12Z"/><circle cx="12" cy="12" r="3"/>',
    Icons.save_outlined:
        '<path d="M4 3h12l5 5v13H3V3zm3 1v6h9V4M7 21v-7h10v7"/>',
    Icons.account_tree_outlined: '<rect x="3" y="8" width="6" height="7" rx="1"/><rect x="15" y="3" width="6" height="6" rx="1"/><rect x="15" y="15" width="6" height="6" rx="1"/><path d="M9 12h3M15 6h-3v12h3"/>',
    Icons.delete_forever_outlined: '<path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/>',
    Icons.sort: '<path d="M5 4v15m-3-3 3 3 3-3M11 6h11M11 12h8m-8 6h5"/>',
    Icons.play_circle_outline:
        '<circle cx="12" cy="12" r="9.5"/><path d="m10 8 6 4-6 4Z"/>',
    Icons.timelapse_outlined:
        '<circle cx="12" cy="12" r="9.5"/><path d="M12 6v6l4 2"/>',
    Icons.task_alt:
        '<circle cx="12" cy="12" r="9.5"/><path d="m7 12 3 3 7-7"/>',
    Icons.view_headline_rounded: '<path d="M3 5h18M3 12h18M3 19h18"/>',
    Icons.view_agenda_outlined: '<rect x="3" y="4" width="18" height="6" rx="1.5"/><rect x="3" y="14" width="18" height="6" rx="1.5"/>',
    Icons.filter_list: '<path d="M3 5h18M6 12h12m-9 7h6"/>',
    Icons.shield_outlined: '<path d="m12 2 8 3v6c0 5-3 8-8 11-5-3-8-6-8-11V5z"/><path d="m8 12 3 3 5-6"/>',
    Icons.bookmark_add_outlined: '<path d="M6 21V5c0-1 .9-2 2-2h8c1 0 2 1 2 2v16l-6-4-6 4Z"/><path d="M9 10h6m-3-3v6"/>',
    Icons.menu_open: '<path d="M3 6h18M3 12h10M3 18h18M21 9l-3 3 3 3"/>',
    Icons.notifications_none: '<path d="M18 10a6 6 0 1 0-12 0c0 5-2 6-2 7h16c0-1-2-2-2-7zm-8 10q2 3 4 0"/>',
  };
  @override
  Widget build(BuildContext context) {
    final path = _paths[icon];
    if (path == null) return Icon(icon, size: size, color: color);
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 16;
    final tint = color ?? theme.color ?? Colors.white;
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">$path</svg>',
      width: side,
      height: side,
      colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
    );
  }
}
