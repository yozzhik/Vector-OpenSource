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
    Icons.tab: '<rect x="3" y="6" width="18" height="14" rx="2"/><path d="M4 10h8l2-4"/>',
    Icons.history: '<path d="M3 5v5h5M4 9a9 9 0 1 1 0 7M12 7v5l3 2"/>',
    Icons.lock_outline: '<rect x="4" y="10" width="16" height="11" rx="2"/><path d="M7 10V7a5 5 0 1 1 10 0v3M12 14v3"/>',
    Icons.format_list_bulleted:
        '<path d="M3 6h1m4 0h13M3 12h1m4 0h13M3 18h1m4 0h13"/>',
    Icons.toc_rounded: '<path d="M3 6h13m4 0h1M3 12h13m4 0h1M3 18h13m4 0h1"/>',
    Icons.arrow_upward: '<path d="M12 20V4m-7 7 7-7 7 7"/>',
    Icons.arrow_downward: '<path d="M12 4v16m-7-7 7 7 7-7"/>',
    Icons.attach_file: '<path d="M20 11 11 20a6 6 0 0 1-8-8l9-9a4 4 0 0 1 6 6l-9 9a2 2 0 0 1-3-3l8-8"/>',
    Icons.archive_outlined: '<rect x="3" y="4" width="18" height="4" rx="1"/><path d="M5 8v12h14V8M10 12h4"/>',
    Icons.unarchive_outlined: '<path d="M5 9v11h14V9M9 6l3-3 3 3M12 3v11"/>',
    Icons.menu_book_outlined:
        '<path d="M3 5q5-2 9 1 4-3 9-1v14q-5-2-9 1-4-3-9-1zM12 6v14"/>',
    Icons.undo: '<path d="M9 5l-6 6 6 6M3 11h11a6 6 0 0 1 6 6v2"/>',
    Icons.playlist_add_check: '<path d="M3 6h14M3 12h10M3 18h7m3-2 3 3 5-6"/>',
    Icons.error_outline:
        '<circle cx="12" cy="12" r="9"/><path d="M12 7v6m0 4h.01"/>',
    Icons.lightbulb_outline:
        '<path d="M9 18c0-4-4-4-4-9a7 7 0 0 1 14 0c0 5-4 5-4 9zM10 21h4"/>',
    Icons.play_arrow_outlined: '<path d="M6 4v16l13-8z"/>',
    Icons.expand_less: '<path d="m6 15 6-6 6 6"/>',
    Icons.event_busy_outlined: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M7 3v4M17 3v4M3 10h18m-11 3 4 5m0-5-4 5"/>',
    Icons.fullscreen: '<path d="M3 9V3h6m6 0h6v6M3 15v6h6m6 0h6v-6"/>',
    Icons.fullscreen_exit: '<path d="M9 3v6H3m12-6v6h6M9 21v-6H3m12 6v-6h6"/>',
    Icons.file_download_outlined:
        '<path d="M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5"/>',
    Icons.open_in_new: '<path d="M14 3h7v7m0-7L10 14M9 5H3v16h16v-6"/>',
    Icons.check_box_outlined: '<rect x="3" y="3" width="18" height="18" rx="3"/><path d="m7 12 3 3 7-7"/>',
    Icons.check_box_outline_blank:
        '<rect x="3" y="3" width="18" height="18" rx="3"/>',
    Icons.last_page: '<path d="m5 5 7 7-7 7M18 5v14"/>',
    Icons.copy_outlined: '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M4 16H3V3h13v1"/>',
    Icons.drive_file_move_outline:
        '<path d="M3 19V5h7l2 3h9v11zM8 13h8m-3-3 3 3-3 3"/>',
    Icons.palette_outlined: '<path d="M12 3a9 9 0 1 0 0 18c5 0-1-6 4-6h1c7 0 5-12-5-12zM7 10h.2M12 7h.2M17 10h.2M7 15h.2"/>',
    Icons.visibility_off_outlined: '<path d="M3 3l18 18M10 5q7-1 12 7l-3 4M6 6l-4 6q6 10 15 6M9 9a4 4 0 0 0 6 6"/>',
    Icons.drag_indicator: '<path d="M9 5v.2M15 5v.2M9 12v.2M15 12v.2M9 19v.2M15 19v.2" stroke-width="3"/>',
    Icons.repeat_rounded:
        '<path d="M3 11V6h17m-4-4 4 4-4 4M21 13v5H4m4-4-4 4 4 4"/>',
    Icons.public: '<path d="M2 12h20M12 2C5 9 6 16 12 22c6-6 7-13 0-20ZM22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0Z"/>',
    Icons.fit_screen_outlined:
        '<path d="M3 9V4h5m8 0h5v5M3 15v5h5m8 0h5v-5M8 9h8v6H8z"/>',
    Icons.refresh: '<path d="M20 11a8 8 0 1 0-2 6M20 5v6h-6"/>',
    Icons.format_quote:
        '<path d="M4 5h6v7l-4 6H3l3-6H4ZM15 5h6v7l-4 6h-3l3-6h-2Z"/>',
    Icons.person_search_outlined: '<path d="M13 8a4 4 0 1 1-8 0 4 4 0 1 1 8 0M2 20v-1a5 5 0 0 1 5-5h3M20 15a3 3 0 1 1-6 0 3 3 0 1 1 6 0Zm-1 2.5 3 3"/>',
    Icons.my_location_outlined: '<path d="M12 2v3m0 14v3M2 12h3m14 0h3m-2 0a8 8 0 1 1-16 0 8 8 0 1 1 16 0Zm-5 0a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z"/>',
    Icons.hourglass_empty:
        '<path d="M5 3h14M5 21h14M7 3v4l10 10v4M17 3v4L7 17v4"/>',
    Icons.system_update_alt_outlined:
        '<path d="M12 3v12m-5-5 5 5 5-5M3 14v6h18v-6"/>',
    Icons.warning_amber: '<path d="M10.4 4a1.8 1.8 0 0 1 3.2 0l8 14a1.8 1.8 0 0 1-1.6 2.6H4A1.8 1.8 0 0 1 2.4 18ZM12 9v4m0 3v.1"/>',
    Icons.help_outline_rounded: '<path d="M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0ZM9 9a3 3 0 1 1 5 2l-2 2v.6m0 3v.1"/>',
    Icons.edit_note_outlined:
        '<path d="M3 5h16M3 10h10M3 15h5m4 5 1-4 6-6 3 3-6 6Z"/>',
    Icons.hub_outlined: '<path d="M15 5a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM8 18a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM22 18a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM10 8l-4 7m8-7 4 7M8 18h8"/>',
    Icons.checklist_rounded:
        '<path d="M3 7l2 2 4-5M3 16l2 2 4-5m3-6h9m-9 9h9"/>',
    Icons.check_box: '<path d="M4 4h16v16H4ZM8 12l3 3 5-6"/>',
    Icons.link_off: '<path d="M3 3l18 18M10 6l1-1a5 5 0 0 1 8 8l-1 1M6 10l-1 1a5 5 0 0 0 8 8l1-1"/>',
    Icons.merge_type: '<path d="M4 20l8-8V3m-5 5 5-5 5 5M14 14l6 6"/>',
    Icons.content_cut: '<path d="M9 6a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM9 18a3 3 0 1 1-6 0 3 3 0 1 1 6 0ZM8 8l12 12M8 16 20 4"/>',
    Icons.inbox_outlined:
        '<path d="M3 13l4-9h10l4 9v7H3ZM3 13h5l2 3h4l2-3h5"/>',
    Icons.keyboard_outlined: '<path d="M2 5h20v14H2ZM6 9h.2M10 9h.2M14 9h.2M18 9h.2M6 12h.2M10 12h.2M14 12h.2M18 12h.2M8 15h8"/>',
    Icons.text_fields: '<path d="M3 6h12M9 6v13m5-9h7m-3.5 0v9"/>',
    Icons.search_off_outlined:
        '<path d="M3 3l18 18M9 4a7 7 0 0 1 8 8M4 9a7 7 0 0 0 8 8"/>',
    Icons.filter_alt_outlined: '<path d="M3 4h18l-7 9v6l-4 2v-8Z"/>',
    Icons.signal_cellular_alt: '<path d="M5 19v-4m7 4V9m7 10V4"/>',
    Icons.info_outline: '<path d="M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0ZM12 8v.1M11 12h1v5h1"/>',
    Icons.alt_route: '<path d="M6 21v-5c0-6 12-4 12-10V3m-4 4 4-4 4 4M6 3v3l2 3M2 7l4-4 4 4"/>',
    Icons.remove: '<path d="M5 12h14"/>',
  };
  @override
  Widget build(BuildContext context) {
    final path =
        _paths[switch (icon) {
          Icons.today_outlined ||
          Icons.event_outlined ||
          Icons.date_range_outlined => Icons.calendar_month_outlined,
          Icons.done => Icons.check,
          Icons.keyboard_arrow_up => Icons.expand_less,
          Icons.keyboard_arrow_down => Icons.expand_more,
          Icons.restore || Icons.restore_rounded => Icons.history,
          Icons.download_outlined => Icons.file_download_outlined,
          Icons.upload_outlined => Icons.upload,
          Icons.push_pin => Icons.push_pin_outlined,
          Icons.north_east => Icons.arrow_outward,
          Icons.schedule_outlined => Icons.timelapse_outlined,
          Icons.grid_view_rounded => Icons.dashboard_outlined,
          Icons.arrow_right => Icons.chevron_right,
          Icons.arrow_drop_down => Icons.expand_more,
          Icons.replay || Icons.restart_alt => Icons.refresh,
          Icons.drive_file_move_outlined => Icons.drive_file_move_outline,
          Icons.schedule => Icons.timelapse_outlined,
          Icons.circle_outlined => Icons.radio_button_unchecked,
          Icons.downloading_outlined => Icons.file_download_outlined,
          _ => icon,
        }];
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
